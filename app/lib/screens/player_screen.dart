import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

import '../api/api.dart';
import '../app_state.dart';
import '../main.dart';
import '../native.dart';
import '../theme.dart';
import '../widgets/play_flow.dart';

/// One subtitle cue.
class Cue {
  final Duration start;
  final Duration end;
  final String text;
  const Cue(this.start, this.end, this.text);
}

/// Full-screen Netflix-style player.
///
/// Back works through the on-screen arrow, the Android back button and Esc.
class PlayerScreen extends StatefulWidget {
  final HdRezkaApi api;
  final int? translatorId;
  final int? season;
  final int? episode;
  final List<(int, int)> playlist;
  final int resumeMs;
  final RezkaStream? initialStream;
  final String? initialQuality;

  const PlayerScreen({
    super.key,
    required this.api,
    this.translatorId,
    this.season,
    this.episode,
    this.playlist = const [],
    this.resumeMs = 0,
    this.initialStream,
    this.initialQuality,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  int? season;
  int? episode;

  RezkaStream? stream;
  String? quality;
  String? subtitleCode;
  List<Cue> cues = const [];
  Object? error;
  bool loading = true;
  double speed = 1.0;

  VideoPlayerController? _video;
  Timer? _saveTimer;
  Timer? _hideTimer;
  bool _controls = true;
  bool _advancing = false;
  bool _closing = false;
  final _focus = FocusNode();

  HdRezkaApi get api => widget.api;
  bool get isSeries => season != null && episode != null;

  @override
  void initState() {
    super.initState();
    season = widget.season;
    episode = widget.episode;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _keepOn(true);
    if (widget.initialStream != null) {
      stream = widget.initialStream;
      quality = widget.initialQuality ?? app.pickQuality(stream!.qualities);
      _open(Duration(milliseconds: widget.resumeMs));
    } else {
      _loadStream(resumeMs: widget.resumeMs);
    }
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _hideTimer?.cancel();
    _saveProgress();
    _video?.removeListener(_onTick);
    _video?.dispose();
    _focus.dispose();
    _keepOn(false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  void _keepOn(bool on) {
    Native.keepScreenOn(on).catchError((_) {});
  }

  // ------------------------------------------------------------------- state

  void _saveProgress() {
    final pos = _video?.value.position.inMilliseconds ?? 0;
    app.saveProgress(
      api.url,
      WatchProgress(
        translatorId: stream?.translatorId ?? widget.translatorId,
        season: season,
        episode: episode,
        positionMs: pos,
      ),
    );
  }

  Future<void> _loadStream({int resumeMs = 0}) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final s = await api.getStream(
        season: season,
        episode: episode,
        translation: widget.translatorId,
      );
      stream = s;
      quality = (quality != null && s.videos.containsKey(quality))
          ? quality
          : app.pickQuality(s.qualities);
      if (subtitleCode != null && !s.subtitles.subtitles.containsKey(subtitleCode)) {
        subtitleCode = null;
        cues = const [];
      }
      await _open(Duration(milliseconds: resumeMs));
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e;
          loading = false;
        });
      }
    }
  }

  /// (Re)opens the current stream/quality at [startAt].
  Future<void> _open(Duration startAt) async {
    setState(() {
      loading = true;
      error = null;
    });
    final old = _video;
    _video = null;
    old?.removeListener(_onTick);
    await old?.dispose();
    try {
      final link = stream!.videos[quality]!.first;
      final video = VideoPlayerController.networkUrl(
        Uri.parse(link),
        httpHeaders: {'User-Agent': app.userAgent},
      );
      await video.initialize();
      if (!mounted || _closing) {
        await video.dispose();
        return;
      }
      if (startAt > Duration.zero && startAt < video.value.duration) {
        await video.seekTo(startAt);
      }
      await video.setPlaybackSpeed(speed);
      video.addListener(_onTick);
      await video.play();
      if (subtitleCode != null && cues.isEmpty) await _loadCues(subtitleCode!);
      setState(() {
        _video = video;
        loading = false;
      });
      _bumpControls();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e;
          loading = false;
        });
      }
    }
  }

  void _onTick() {
    final v = _video?.value;
    if (v == null || !v.isInitialized) return;
    if (!_advancing &&
        v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 500) &&
        !v.isPlaying &&
        _nextIndex != null) {
      _advancing = true;
      _go(_nextIndex!).whenComplete(() => _advancing = false);
    }
    if (mounted) setState(() {});
  }

  Future<void> _loadCues(String code) async {
    final link = stream!.subtitles(code);
    if (link == null) return;
    try {
      final r = await http.get(Uri.parse(link), headers: {'User-Agent': app.userAgent});
      cues = parseVtt(RezkaClient.decodeBody(r));
    } catch (_) {
      cues = const [];
    }
  }

  // ----------------------------------------------------------------- actions

  void _close() {
    if (_closing) return;
    _closing = true;
    _video?.pause();
    Navigator.of(context).maybePop();
  }

  void _togglePlay() {
    final v = _video;
    if (v == null) return;
    v.value.isPlaying ? v.pause() : v.play();
    _bumpControls();
  }

  void _seekBy(int seconds) {
    final v = _video;
    if (v == null) return;
    var to = v.value.position + Duration(seconds: seconds);
    if (to < Duration.zero) to = Duration.zero;
    if (to > v.value.duration) to = v.value.duration;
    v.seekTo(to);
    _bumpControls();
  }

  void _bumpControls() {
    _hideTimer?.cancel();
    if (!_controls) setState(() => _controls = true);
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && (_video?.value.isPlaying ?? false)) setState(() => _controls = false);
    });
  }

  int? get _index => isSeries ? widget.playlist.indexOf((season!, episode!)) : null;
  int? get _nextIndex {
    final i = _index;
    if (i == null || i < 0 || i + 1 >= widget.playlist.length) return null;
    return i + 1;
  }

  int? get _prevIndex => (_index ?? -1) > 0 ? _index! - 1 : null;

  Future<void> _go(int index) async {
    _saveProgress();
    final (s, e) = widget.playlist[index];
    setState(() {
      season = s;
      episode = e;
    });
    await _loadStream();
    _saveProgress();
  }

  Future<void> _settingsSheet() async {
    final s = stream;
    if (s == null) return;
    _hideTimer?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: StatefulBuilder(builder: (ctx, setSheet) {
            Widget section(String title, List<Widget> chips) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 8),
                      child: Text(title,
                          style: const TextStyle(color: Palette.muted, fontSize: 13)),
                    ),
                    Wrap(spacing: 8, runSpacing: 8, children: chips),
                  ],
                );
            ChoiceChip chip(String label, bool selected, VoidCallback onTap) => ChoiceChip(
                  label: Text(label,
                      style: TextStyle(color: selected ? Colors.black : Colors.white)),
                  selected: selected,
                  onSelected: (_) => onTap(),
                );
            final qualities = [...s.qualities]
              ..sort((a, b) => qualityRank(b).compareTo(qualityRank(a)));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                section('Resolution', [
                  for (final q in qualities)
                    chip(q, q == quality, () {
                      Navigator.pop(ctx);
                      if (q == quality) return;
                      final pos = _video?.value.position ?? Duration.zero;
                      quality = q;
                      app.setPreferredQuality(q);
                      _open(pos);
                    }),
                ]),
                if (!s.subtitles.isEmpty)
                  section('Subtitles', [
                    chip('Off', subtitleCode == null, () {
                      Navigator.pop(ctx);
                      setState(() {
                        subtitleCode = null;
                        cues = const [];
                      });
                    }),
                    for (final sub in s.subtitles.subtitles.values)
                      chip(sub.title, subtitleCode == sub.code, () async {
                        Navigator.pop(ctx);
                        subtitleCode = sub.code;
                        await _loadCues(sub.code);
                        if (mounted) setState(() {});
                      }),
                  ]),
                section('Speed', [
                  for (final sp in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
                    chip('${sp}x', sp == speed, () {
                      Navigator.pop(ctx);
                      setState(() => speed = sp);
                      _video?.setPlaybackSpeed(sp);
                    }),
                ]),
                const SizedBox(height: 16),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('External player'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _video?.pause();
                      Native.openVideo(s.videos[quality]!.first, title: _title)
                          .catchError((_) {});
                    },
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy link'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: s.videos[quality]!.first));
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Video link copied')));
                    },
                  ),
                ]),
              ],
            );
          }),
        ),
      ),
    );
    _bumpControls();
  }

  String get _title => isSeries ? '${api.name}  ·  S$season E$episode' : api.name;

  // ---------------------------------------------------------------------- UI

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.goBack) {
      _close();
    } else if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.mediaPlayPause) {
      _togglePlay();
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _seekBy(-10);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _seekBy(10);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final v = _video;
    final ready = v != null && v.value.isInitialized;
    final pos = ready ? v.value.position : Duration.zero;
    final cue = cues.where((c) => pos >= c.start && pos <= c.end).firstOrNull;

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _closing = true;
          _video?.pause();
        }
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: MouseRegion(
            onHover: (_) => _bumpControls(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (_controls) {
                  setState(() => _controls = false);
                } else {
                  _bumpControls();
                }
              },
              onDoubleTapDown: (d) {
                final w = MediaQuery.of(context).size.width;
                _seekBy(d.localPosition.dx < w / 2 ? -10 : 10);
              },
              onDoubleTap: () {},
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (ready)
                    Center(
                      child: AspectRatio(
                        aspectRatio: v.value.aspectRatio,
                        child: VideoPlayer(v),
                      ),
                    ),
                  if (cue != null)
                    Positioned(
                      left: 24,
                      right: 24,
                      bottom: _controls ? 110 : 40,
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          color: Colors.black54,
                          child: Text(cue.text,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 20, height: 1.3)),
                        ),
                      ),
                    ),
                  if (loading || (ready && v.value.isBuffering))
                    const Center(child: CircularProgressIndicator()),
                  if (error != null) _errorBox(),
                  AnimatedOpacity(
                    opacity: _controls || !ready ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: IgnorePointer(
                      ignoring: !(_controls || !ready),
                      child: _controlsOverlay(ready ? v : null),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _errorBox() => Center(
        child: Container(
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(20),
          color: Colors.black87,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, size: 40, color: Palette.red),
            const SizedBox(height: 10),
            Text('$error', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Wrap(spacing: 12, children: [
              FilledButton(
                onPressed: () => stream == null
                    ? _loadStream()
                    : _open(_video?.value.position ?? Duration.zero),
                child: const Text('Retry'),
              ),
              OutlinedButton(onPressed: _close, child: const Text('Back')),
            ]),
          ]),
        ),
      );

  Widget _controlsOverlay(VideoPlayerController? v) {
    final playing = v?.value.isPlaying ?? false;
    final pos = v?.value.position ?? Duration.zero;
    final dur = v?.value.duration ?? Duration.zero;
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black87, Colors.transparent, Colors.transparent, Colors.black87],
          stops: [0.0, 0.25, 0.7, 1.0],
        ),
      ),
      child: SafeArea(
        child: Column(
          children: [
            // Top bar: back + title
            Row(children: [
              IconButton(
                tooltip: 'Back',
                iconSize: 30,
                icon: const Icon(Icons.arrow_back),
                onPressed: _close,
              ),
              Expanded(
                child: Text(_title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              ),
              if (quality != null)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(quality!, style: const TextStyle(color: Palette.muted)),
                ),
              IconButton(
                tooltip: 'Resolution, subtitles, speed',
                icon: const Icon(Icons.settings),
                onPressed: stream == null ? null : _settingsSheet,
              ),
            ]),
            const Spacer(),
            // Center: -10 / play / +10
            if (v != null)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    iconSize: 44,
                    icon: const Icon(Icons.replay_10),
                    onPressed: () => _seekBy(-10),
                  ),
                  const SizedBox(width: 36),
                  IconButton(
                    iconSize: 68,
                    icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                    onPressed: _togglePlay,
                  ),
                  const SizedBox(width: 36),
                  IconButton(
                    iconSize: 44,
                    icon: const Icon(Icons.forward_10),
                    onPressed: () => _seekBy(10),
                  ),
                ],
              ),
            const Spacer(),
            // Bottom: seek bar + episode buttons
            if (v != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(children: [
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: Palette.red,
                        inactiveTrackColor: Colors.white24,
                        thumbColor: Palette.red,
                        trackHeight: 3,
                        overlayShape: SliderComponentShape.noOverlay,
                      ),
                      child: Slider(
                        value: pos.inMilliseconds
                            .clamp(0, dur.inMilliseconds == 0 ? 1 : dur.inMilliseconds)
                            .toDouble(),
                        max: (dur.inMilliseconds == 0 ? 1 : dur.inMilliseconds).toDouble(),
                        onChangeStart: (_) => _hideTimer?.cancel(),
                        onChanged: (x) => v.seekTo(Duration(milliseconds: x.round())),
                        onChangeEnd: (_) => _bumpControls(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text('${_fmt(pos)} / ${_fmt(dur)}',
                      style: const TextStyle(fontSize: 13, color: Palette.muted)),
                ]),
              ),
            if (isSeries)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                child: Row(children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    icon: const Icon(Icons.skip_previous),
                    label: const Text('Previous'),
                    onPressed: _prevIndex == null || loading ? null : () => _go(_prevIndex!),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    icon: const Icon(Icons.skip_next),
                    label: const Text('Next episode'),
                    onPressed: _nextIndex == null || loading ? null : () => _go(_nextIndex!),
                  ),
                ]),
              )
            else
              const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  static String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }
}

/// Minimal WebVTT parser.
List<Cue> parseVtt(String vtt) {
  final out = <Cue>[];
  final blocks = vtt.replaceAll('\r', '').split(RegExp(r'\n\s*\n'));
  final timeRe = RegExp(r'((?:\d+:)?\d+:\d+[.,]\d+)\s*-->\s*((?:\d+:)?\d+:\d+[.,]\d+)');
  Duration parse(String t) {
    final parts = t.replaceAll(',', '.').split(':');
    final secs = double.parse(parts.last);
    final mins = int.parse(parts[parts.length - 2]);
    final hours = parts.length > 2 ? int.parse(parts[0]) : 0;
    return Duration(hours: hours, minutes: mins, milliseconds: (secs * 1000).round());
  }

  for (final b in blocks) {
    final lines = b.split('\n');
    final ti = lines.indexWhere((l) => timeRe.hasMatch(l));
    if (ti < 0) continue;
    final m = timeRe.firstMatch(lines[ti])!;
    final text = lines.sublist(ti + 1).join('\n').replaceAll(RegExp(r'<[^>]*>'), '').trim();
    if (text.isEmpty) continue;
    out.add(Cue(parse(m.group(1)!), parse(m.group(2)!), text));
  }
  return out;
}

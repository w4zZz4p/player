import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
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

/// Full-screen player.
///
/// Every way out (window back arrow / Android back, the on-screen arrow, Esc)
/// goes through [_close], which removes and disposes the video before the page
/// is popped, so no stale video surface is left covering the previous screen.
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
  bool fill = false; // zoom to fill vs fit

  // Sleep timer: minutes left, or -1 = stop at end of this video.
  Timer? _sleepTimer;
  DateTime? _sleepAt;
  bool _sleepAtEnd = false;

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
    _sleepTimer?.cancel();
    if (_video != null) {
      _saveProgress();
      _video!.removeListener(_onTick);
      _video!.dispose();
      _video = null;
    }
    _focus.dispose();
    _keepOn(false);
    super.dispose();
  }

  void _keepOn(bool on) => Native.keepScreenOn(on).catchError((_) {});

  // ------------------------------------------------------------------- close

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    _saveProgress();
    _hideTimer?.cancel();
    final v = _video;
    // 1) stop and take the video off screen
    setState(() => _video = null);
    v?.removeListener(_onTick);
    await v?.pause().catchError((_) {});
    // 2) let a frame without the video render, then release the player
    await SchedulerBinding.instance.endOfFrame;
    await v?.dispose().catchError((_) {});
    await SchedulerBinding.instance.endOfFrame;
    // 3) leave
    if (mounted) Navigator.of(context).pop();
  }

  // ------------------------------------------------------------------- state

  void _saveProgress() {
    final v = _video;
    if (v == null || !v.value.isInitialized) return;
    app.saveProgress(
      api.url,
      WatchProgress(
        translatorId: stream?.translatorId ?? widget.translatorId,
        season: season,
        episode: episode,
        positionMs: v.value.position.inMilliseconds,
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
      if (_closing) return;
      stream = s;
      quality = (quality != null && s.videos.containsKey(quality))
          ? quality
          : app.pickQuality(s.qualities);
      if (subtitleCode != null && !s.subtitles.subtitles.containsKey(subtitleCode)) {
        subtitleCode = null;
      }
      cues = const [];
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
    if (_closing) return;
    setState(() {
      loading = true;
      error = null;
    });
    final old = _video;
    if (old != null) {
      setState(() => _video = null);
      old.removeListener(_onTick);
      await SchedulerBinding.instance.endOfFrame;
      await old.dispose();
    }
    try {
      final link = stream!.videos[quality]!.first;
      final video = VideoPlayerController.networkUrl(
        Uri.parse(link),
        httpHeaders: {'User-Agent': app.userAgent},
        viewType: app.platformViewVideo ? VideoViewType.platformView : VideoViewType.textureView,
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
      if (!mounted || _closing) {
        await video.dispose();
        return;
      }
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
    final v = _video;
    if (v == null || !v.value.isInitialized || _closing) return;
    final ended = v.value.duration > Duration.zero &&
        v.value.position >= v.value.duration - const Duration(milliseconds: 500) &&
        !v.value.isPlaying;
    if (ended && _sleepAtEnd) {
      _cancelSleep();
    } else if (ended && !_advancing && _nextIndex != null) {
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
    if (!_controls && mounted) setState(() => _controls = true);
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

  void _setQuality(String q) {
    if (q == quality) return;
    final pos = _video?.value.position ?? Duration.zero;
    quality = q;
    app.setPreferredQuality(q);
    _open(pos);
  }

  Future<void> _setSubtitles(String? code) async {
    subtitleCode = code;
    cues = const [];
    if (code != null) await _loadCues(code);
    if (mounted) setState(() {});
  }

  void _setSpeed(double s) {
    setState(() => speed = s);
    _video?.setPlaybackSpeed(s);
  }

  void _setSleep(int minutes) {
    _cancelSleep();
    setState(() {
      if (minutes < 0) {
        _sleepAtEnd = true;
      } else {
        _sleepAt = DateTime.now().add(Duration(minutes: minutes));
        _sleepTimer = Timer(Duration(minutes: minutes), () {
          _video?.pause();
          _cancelSleep();
        });
      }
    });
  }

  void _cancelSleep() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepAt = null;
    _sleepAtEnd = false;
    if (mounted) setState(() {});
  }

  String? get _sleepLabel {
    if (_sleepAtEnd) return 'End';
    if (_sleepAt == null) return null;
    final left = _sleepAt!.difference(DateTime.now()).inMinutes + 1;
    return '${left}m';
  }

  String get _title => isSeries ? '${api.name}  ·  S$season E$episode' : api.name;
  String? get _link => stream?.videos[quality]?.first;

  // ---------------------------------------------------------------------- UI

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape ||
        k == LogicalKeyboardKey.goBack ||
        k == LogicalKeyboardKey.browserBack) {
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
    final showControls = _controls || !ready;

    return PopScope(
      // We pop ourselves after releasing the video.
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Scaffold(
          backgroundColor: Colors.black,
          // Any pointer activity (move, hover, press) brings the controls back;
          // they auto-hide after a few seconds of playback.
          body: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _bumpControls(),
            onPointerMove: (_) => _bumpControls(),
            onPointerHover: (_) => _bumpControls(),
            onPointerSignal: (_) => _bumpControls(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTapDown: (d) {
                final w = MediaQuery.of(context).size.width;
                if (d.localPosition.dx < w / 3) {
                  _seekBy(-10);
                } else if (d.localPosition.dx > w * 2 / 3) {
                  _seekBy(10);
                } else {
                  _togglePlay();
                }
              },
              onDoubleTap: () {},
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (ready)
                    fill
                        ? FittedBox(
                            fit: BoxFit.cover,
                            clipBehavior: Clip.hardEdge,
                            child: SizedBox(
                              width: v.value.size.width,
                              height: v.value.size.height,
                              child: VideoPlayer(v),
                            ),
                          )
                        : Center(
                            child: AspectRatio(
                              aspectRatio: v.value.aspectRatio,
                              child: VideoPlayer(v),
                            ),
                          ),
                  if (cue != null)
                    Positioned(
                      left: 40,
                      right: 40,
                      bottom: showControls ? 110 : 36,
                      child: Center(
                        child: Text(
                          cue.text,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            height: 1.3,
                            fontWeight: FontWeight.w500,
                            shadows: [
                              Shadow(blurRadius: 4, color: Colors.black),
                              Shadow(blurRadius: 8, color: Colors.black),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (loading || (ready && v.value.isBuffering))
                    const Center(
                      child: SizedBox(
                        width: 56,
                        height: 56,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      ),
                    ),
                  if (error != null) _errorBox(),
                  AnimatedOpacity(
                    opacity: showControls ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: IgnorePointer(
                      ignoring: !showControls,
                      child: _overlay(ready ? v : null),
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
          decoration: BoxDecoration(
            color: Colors.black87,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, size: 40, color: Palette.red),
            const SizedBox(height: 10),
            Text('$error', textAlign: TextAlign.center),
            const SizedBox(height: 12),
            Wrap(spacing: 12, children: [
              FilledButton(
                onPressed: () =>
                    stream == null ? _loadStream() : _open(_video?.value.position ?? Duration.zero),
                child: const Text('Retry'),
              ),
              OutlinedButton(onPressed: _close, child: const Text('Back')),
            ]),
          ]),
        ),
      );

  Widget _overlay(VideoPlayerController? v) {
    final playing = v?.value.isPlaying ?? false;
    final pos = v?.value.position ?? Duration.zero;
    final dur = v?.value.duration ?? Duration.zero;
    final s = stream;

    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xCC000000), Colors.transparent, Colors.transparent, Color(0xCC000000)],
          stops: [0.0, 0.22, 0.75, 1.0],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
          child: Column(
            children: [
              // ------------------------------------------------ top bar
              Row(
                children: [
                  _RoundButton(icon: Icons.arrow_back_ios_new, tooltip: 'Back', onTap: _close),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      _title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    flex: 0,
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      children: [
                        _MenuPill<double>(
                          icon: Icons.speed,
                          label: '${speed}x',
                          tooltip: 'Speed',
                          selected: speed,
                          items: [for (final x in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]) (x, '${x}x')],
                          onSelected: _setSpeed,
                          onOpen: () => _hideTimer?.cancel(),
                        ),
                        if (s != null)
                          _MenuPill<String>(
                            icon: Icons.hd_outlined,
                            label: quality ?? '',
                            tooltip: 'Resolution',
                            selected: quality,
                            items: [
                              for (final q in [...s.qualities]
                                ..sort((a, b) => qualityRank(b).compareTo(qualityRank(a))))
                                (q, q),
                            ],
                            onSelected: _setQuality,
                            onOpen: () => _hideTimer?.cancel(),
                          ),
                        if (s != null && !s.subtitles.isEmpty)
                          _MenuPill<String>(
                            icon: Icons.subtitles_outlined,
                            label: subtitleCode == null
                                ? 'Off'
                                : (s.subtitles.subtitles[subtitleCode]?.title ?? subtitleCode!),
                            tooltip: 'Subtitles',
                            selected: subtitleCode ?? '',
                            items: [
                              ('', 'Off'),
                              for (final sub in s.subtitles.subtitles.values) (sub.code, sub.title),
                            ],
                            onSelected: (c) => _setSubtitles(c.isEmpty ? null : c),
                            onOpen: () => _hideTimer?.cancel(),
                          ),
                        _MenuPill<int>(
                          icon: Icons.timer_outlined,
                          label: _sleepLabel,
                          tooltip: 'Sleep timer',
                          selected: _sleepAtEnd ? -1 : (_sleepAt == null ? 0 : null),
                          items: [
                            (0, 'Off'),
                            (15, '15 minutes'),
                            (30, '30 minutes'),
                            (45, '45 minutes'),
                            (60, '1 hour'),
                            (-1, isSeries ? 'End of episode' : 'End of film'),
                          ],
                          onSelected: (m) => m == 0 ? _cancelSleep() : _setSleep(m),
                          onOpen: () => _hideTimer?.cancel(),
                        ),
                        _MenuPill<String>(
                          icon: Icons.open_in_new,
                          tooltip: 'Open elsewhere',
                          items: const [('ext', 'Open in external player'), ('copy', 'Copy video link')],
                          onOpen: () => _hideTimer?.cancel(),
                          onSelected: (a) {
                            final link = _link;
                            if (link == null) return;
                            if (a == 'ext') {
                              _video?.pause();
                              Native.openVideo(link, title: _title).catchError((_) {});
                            } else {
                              Clipboard.setData(ClipboardData(text: link));
                              ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('Video link copied')));
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Spacer(),
              // ------------------------------------------------ center
              if (v != null)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _RoundButton(icon: Icons.replay_10, size: 56, iconSize: 30, onTap: () => _seekBy(-10)),
                    const SizedBox(width: 40),
                    _RoundButton(
                      icon: playing ? Icons.pause : Icons.play_arrow,
                      size: 96,
                      iconSize: 56,
                      border: 3,
                      onTap: _togglePlay,
                    ),
                    const SizedBox(width: 40),
                    _RoundButton(icon: Icons.forward_10, size: 56, iconSize: 30, onTap: () => _seekBy(10)),
                  ],
                ),
              const Spacer(),
              // ------------------------------------------------ bottom bar
              if (v != null)
                Row(
                  children: [
                    Text(_fmt(pos), style: const TextStyle(fontSize: 16, letterSpacing: 1)),
                    const SizedBox(width: 16),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          activeTrackColor: Palette.red,
                          inactiveTrackColor: Colors.white24,
                          thumbColor: Palette.red,
                          trackHeight: 4,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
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
                    const SizedBox(width: 16),
                    Text(_fmt(dur), style: const TextStyle(fontSize: 16, letterSpacing: 1)),
                    const SizedBox(width: 16),
                    if (isSeries) ...[
                      _RoundButton(
                        icon: Icons.skip_previous,
                        tooltip: 'Previous episode',
                        onTap: _prevIndex == null || loading ? null : () => _go(_prevIndex!),
                      ),
                      const SizedBox(width: 12),
                      _RoundButton(
                        icon: Icons.skip_next,
                        tooltip: 'Next episode',
                        onTap: _nextIndex == null || loading ? null : () => _go(_nextIndex!),
                      ),
                      const SizedBox(width: 12),
                    ],
                    _RoundButton(
                      icon: fill ? Icons.fit_screen : Icons.aspect_ratio,
                      tooltip: fill ? 'Fit to screen' : 'Fill screen',
                      onTap: () => setState(() => fill = !fill),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  static String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '${h.toString().padLeft(2, '0')}:$m:$s' : '$m:$s';
  }
}

/// Outlined circular icon button.
class _RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  final double iconSize;
  final double border;
  const _RoundButton({
    required this.icon,
    this.onTap,
    this.tooltip,
    this.size = 48,
    this.iconSize = 22,
    this.border = 1.5,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final btn = Material(
      color: Colors.black26,
      shape: CircleBorder(
        side: BorderSide(color: enabled ? Colors.white70 : Colors.white24, width: border),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, size: iconSize, color: enabled ? Colors.white : Colors.white38),
        ),
      ),
    );
    return tooltip == null ? btn : Tooltip(message: tooltip!, child: btn);
  }
}

/// Outlined pill (icon + label) that opens a popup menu; circular when no label.
class _MenuPill<T> extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String tooltip;
  final T? selected;
  final List<(T, String)> items;
  final ValueChanged<T> onSelected;
  final VoidCallback? onOpen;
  const _MenuPill({
    required this.icon,
    required this.tooltip,
    required this.items,
    required this.onSelected,
    this.label,
    this.selected,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final hasLabel = label != null && label!.isNotEmpty;
    return PopupMenuButton<T>(
      tooltip: tooltip,
      color: const Color(0xF0202020),
      position: PopupMenuPosition.under,
      onOpened: onOpen,
      onSelected: onSelected,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      itemBuilder: (_) => [
        for (final (value, text) in items)
          PopupMenuItem<T>(
            value: value,
            child: Row(children: [
              SizedBox(
                width: 28,
                child: value == selected
                    ? const Icon(Icons.check, size: 18, color: Palette.red)
                    : null,
              ),
              Text(text),
            ]),
          ),
      ],
      child: Container(
        height: 48,
        constraints: const BoxConstraints(minWidth: 48),
        padding: EdgeInsets.symmetric(horizontal: hasLabel ? 18 : 0),
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.white70, width: 1.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22),
            if (hasLabel) ...[
              const SizedBox(width: 10),
              Text(label!, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            ],
          ],
        ),
      ),
    );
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

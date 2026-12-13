import 'dart:async';

import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

import '../api/api.dart';
import '../app_state.dart';
import '../main.dart';
import '../native.dart';

class PlayerScreen extends StatefulWidget {
  final HdRezkaApi api;
  final int? translatorId;
  final int? season;
  final int? episode;
  final List<(int, int)> playlist;
  final int resumeMs;

  const PlayerScreen({
    super.key,
    required this.api,
    this.translatorId,
    this.season,
    this.episode,
    this.playlist = const [],
    this.resumeMs = 0,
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
  Object? error;
  bool loading = true;

  VideoPlayerController? _video;
  ChewieController? _chewie;
  Timer? _saveTimer;

  HdRezkaApi get api => widget.api;
  bool get isSeries => season != null && episode != null;

  @override
  void initState() {
    super.initState();
    season = widget.season;
    episode = widget.episode;
    _loadStream(resumeMs: widget.resumeMs);
    _saveTimer = Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _saveProgress();
    _disposePlayer();
    super.dispose();
  }

  void _disposePlayer() {
    _chewie?.dispose();
    _video?.dispose();
    _chewie = null;
    _video = null;
  }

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
    _disposePlayer();
    try {
      final s = await api.getStream(
        season: season,
        episode: episode,
        translation: widget.translatorId,
      );
      stream = s;
      quality = app.pickQuality(s.qualities);
      if (subtitleCode != null && !s.subtitles.subtitles.containsKey(subtitleCode)) {
        subtitleCode = null;
      }
      await _startPlayer(Duration(milliseconds: resumeMs));
    } catch (e) {
      error = e;
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _startPlayer(Duration startAt) async {
    final link = stream!.videos[quality]!.first;
    final video = VideoPlayerController.networkUrl(
      Uri.parse(link),
      httpHeaders: {'User-Agent': app.userAgent},
    );
    await video.initialize();
    final subs = subtitleCode == null ? null : await _loadSubtitles(subtitleCode!);
    if (!mounted) {
      video.dispose();
      return;
    }
    _video = video;
    video.addListener(_onTick);
    _chewie = ChewieController(
      videoPlayerController: video,
      autoPlay: true,
      startAt: startAt > Duration.zero ? startAt : null,
      allowPlaybackSpeedChanging: true,
      subtitle: subs,
      subtitleBuilder: (context, text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        color: Colors.black54,
        child: Text(
          '$text',
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 18),
        ),
      ),
      deviceOrientationsAfterFullScreen: const [DeviceOrientation.portraitUp],
      errorBuilder: (context, msg) =>
          Center(child: Text(msg, style: const TextStyle(color: Colors.white))),
    );
  }

  bool _advancing = false;
  void _onTick() {
    final v = _video?.value;
    if (v == null || !v.isInitialized || _advancing) return;
    if (v.duration > Duration.zero &&
        v.position >= v.duration - const Duration(milliseconds: 500) &&
        !v.isPlaying &&
        _nextIndex != null) {
      _advancing = true;
      _go(_nextIndex!).whenComplete(() => _advancing = false);
    }
  }

  Future<Subtitles?> _loadSubtitles(String code) async {
    final link = stream!.subtitles(code);
    if (link == null) return null;
    try {
      final r = await http.get(Uri.parse(link), headers: {'User-Agent': app.userAgent});
      return Subtitles(parseVtt(RezkaClient.decodeBody(r)));
    } catch (_) {
      return null;
    }
  }

  Future<void> _switchQuality(String q) async {
    final pos = _video?.value.position ?? Duration.zero;
    setState(() {
      quality = q;
      loading = true;
    });
    app.setPreferredQuality(q);
    _disposePlayer();
    try {
      await _startPlayer(pos);
    } catch (e) {
      error = e;
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _switchSubtitles(String? code) async {
    final pos = _video?.value.position ?? Duration.zero;
    setState(() {
      subtitleCode = code;
      loading = true;
    });
    _disposePlayer();
    try {
      await _startPlayer(pos);
    } catch (e) {
      error = e;
    }
    if (mounted) setState(() => loading = false);
  }

  int? get _index => isSeries ? widget.playlist.indexOf((season!, episode!)) : null;
  int? get _prevIndex => (_index ?? -1) > 0 ? _index! - 1 : null;
  int? get _nextIndex {
    final i = _index;
    if (i == null || i < 0 || i + 1 >= widget.playlist.length) return null;
    return i + 1;
  }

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

  String get _currentLink => stream!.videos[quality]!.first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = isSeries ? '${api.name} · S$season E$episode' : api.name;
    return Scaffold(
      appBar: AppBar(title: Text(title, overflow: TextOverflow.ellipsis)),
      body: ListView(
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              color: Colors.black,
              child: error != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Text('$error',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white)),
                          TextButton(onPressed: _loadStream, child: const Text('Retry')),
                        ]),
                      ),
                    )
                  : (loading || _chewie == null)
                      ? const Center(child: CircularProgressIndicator())
                      : Chewie(controller: _chewie!),
            ),
          ),
          if (stream != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isSeries)
                    Row(
                      children: [
                        IconButton.filledTonal(
                          icon: const Icon(Icons.skip_previous),
                          onPressed: _prevIndex == null || loading ? null : () => _go(_prevIndex!),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('Season $season, episode $episode',
                              textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filledTonal(
                          icon: const Icon(Icons.skip_next),
                          onPressed: _nextIndex == null || loading ? null : () => _go(_nextIndex!),
                        ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  Text('Quality', style: theme.textTheme.titleSmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final q in stream!.qualities)
                        ChoiceChip(
                          label: Text(q),
                          selected: q == quality,
                          onSelected: loading ? null : (_) => _switchQuality(q),
                        ),
                    ],
                  ),
                  if (!stream!.subtitles.isEmpty) ...[
                    const SizedBox(height: 12),
                    Text('Subtitles', style: theme.textTheme.titleSmall),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Off'),
                          selected: subtitleCode == null,
                          onSelected: loading ? null : (_) => _switchSubtitles(null),
                        ),
                        for (final s in stream!.subtitles.subtitles.values)
                          ChoiceChip(
                            label: Text(s.title),
                            selected: subtitleCode == s.code,
                            onSelected: loading ? null : (_) => _switchSubtitles(s.code),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('External player'),
                        onPressed: () {
                          _video?.pause();
                          Native.openVideo(_currentLink, title: title);
                        },
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.copy),
                        label: const Text('Copy link'),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: _currentLink));
                          ScaffoldMessenger.of(context)
                              .showSnackBar(const SnackBar(content: Text('Video link copied')));
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Minimal WebVTT parser for chewie subtitles.
List<Subtitle> parseVtt(String vtt) {
  final out = <Subtitle>[];
  final blocks = vtt.replaceAll('\r', '').split(RegExp(r'\n\s*\n'));
  final timeRe = RegExp(r'((?:\d+:)?\d+:\d+[.,]\d+)\s*-->\s*((?:\d+:)?\d+:\d+[.,]\d+)');
  Duration parse(String t) {
    final parts = t.replaceAll(',', '.').split(':');
    final secs = double.parse(parts.last);
    final mins = int.parse(parts[parts.length - 2]);
    final hours = parts.length > 2 ? int.parse(parts[0]) : 0;
    return Duration(
      hours: hours,
      minutes: mins,
      milliseconds: (secs * 1000).round(),
    );
  }

  var index = 0;
  for (final b in blocks) {
    final lines = b.split('\n');
    final ti = lines.indexWhere((l) => timeRe.hasMatch(l));
    if (ti < 0) continue;
    final m = timeRe.firstMatch(lines[ti])!;
    final text = lines
        .sublist(ti + 1)
        .join('\n')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .trim();
    if (text.isEmpty) continue;
    out.add(Subtitle(index: index++, start: parse(m.group(1)!), end: parse(m.group(2)!), text: text));
  }
  return out;
}

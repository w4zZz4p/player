import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../main.dart';
import '../native.dart';
import '../native_player.dart';
import '../theme.dart';
import 'common.dart';
import 'tv_focus.dart';

/// Tap "Play" → load the stream → choose a resolution → open the player.
Future<void> startPlayback(
  BuildContext context, {
  required HdRezkaApi api,
  int? translatorId,
  int? season,
  int? episode,
  List<(int, int)> playlist = const [],
  int resumeMs = 0,
}) async {
  final choice = await showModalBottomSheet<(RezkaStream, String)>(
    context: context,
    isScrollControlled: true,
    constraints: const BoxConstraints(maxWidth: 520),
    builder: (_) => QualitySheet(
      api: api,
      translatorId: translatorId,
      season: season,
      episode: episode,
    ),
  );
  if (choice == null || !context.mounted) return;
  await NativePlayer.start(
    api: api,
    stream: choice.$1,
    quality: choice.$2,
    translatorId: translatorId,
    season: season,
    episode: episode,
    playlist: playlist,
    resumeMs: resumeMs,
  );
}

int qualityRank(String q) => int.tryParse(RegExp(r'\d+').firstMatch(q)?.group(0) ?? '') ?? 0;

String qualityBadge(String q) {
  final r = qualityRank(q);
  if (r >= 2160) return '4K';
  if (r >= 1080) return 'FHD';
  if (r >= 720) return 'HD';
  return 'SD';
}

class QualitySheet extends StatefulWidget {
  final HdRezkaApi api;
  final int? translatorId;
  final int? season;
  final int? episode;
  const QualitySheet({
    super.key,
    required this.api,
    this.translatorId,
    this.season,
    this.episode,
  });

  @override
  State<QualitySheet> createState() => _QualitySheetState();
}

class _QualitySheetState extends State<QualitySheet> {
  late Future<RezkaStream> _future = _load();

  Future<RezkaStream> _load() => widget.api.getStream(
        season: widget.season,
        episode: widget.episode,
        translation: widget.translatorId,
      );

  @override
  Widget build(BuildContext context) {
    final api = widget.api;
    final tr = widget.translatorId == null ? null : api.translators[widget.translatorId]?.name;
    final subtitle = [
      if (widget.season != null) 'Season ${widget.season} · Episode ${widget.episode}',
      tr,
    ].whereType<String>().join('  ·  ');

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(api.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            if (subtitle.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(subtitle, style: const TextStyle(color: Palette.muted)),
              ),
            const SizedBox(height: 16),
            const Text('Choose resolution',
                style: TextStyle(fontSize: 13, color: Palette.muted, letterSpacing: 0.5)),
            const SizedBox(height: 8),
            FutureBuilder<RezkaStream>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snap.hasError) {
                  return ErrorView(
                    error: snap.error!,
                    onRetry: () => setState(() => _future = _load()),
                  );
                }
                final stream = snap.data!;
                final recommended = app.pickQuality(stream.qualities);
                final list = [...stream.qualities]
                  ..sort((a, b) => qualityRank(b).compareTo(qualityRank(a)));
                return Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final q in list)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: FocusRing(
                            radius: 6,
                            child: Material(
                            color: q == recommended ? Palette.surfaceHigh : Palette.bg,
                            borderRadius: BorderRadius.circular(6),
                            child: InkWell(
                              autofocus: q == recommended,
                              borderRadius: BorderRadius.circular(6),
                              onTap: () {
                                app.setPreferredQuality(q);
                                Navigator.of(context).pop((stream, q));
                              },
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                                child: Row(children: [
                                  Container(
                                    width: 44,
                                    padding: const EdgeInsets.symmetric(vertical: 3),
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Palette.muted),
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                    child: Text(qualityBadge(q),
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                            fontSize: 11, fontWeight: FontWeight.bold)),
                                  ),
                                  const SizedBox(width: 16),
                                  Expanded(
                                    child: Text(q,
                                        style: const TextStyle(
                                            fontSize: 16, fontWeight: FontWeight.w600)),
                                  ),
                                  if (q == recommended)
                                    Text(app.preferredQuality == null ? 'Best' : 'Last used',
                                        style: TextStyle(color: Palette.muted, fontSize: 12)),
                                  const SizedBox(width: 8),
                                  const Icon(Icons.play_arrow),
                                ]),
                              ),
                            ),
                          ),
                          ),
                        ),
                      _ExternalActions(
                        url: stream.videos[recommended]?.first,
                        quality: recommended,
                        title: [api.name, if (subtitle.isNotEmpty) subtitle].join(' · '),
                      ),
                      if (!stream.subtitles.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Subtitles available: ${stream.subtitles.subtitles.values.map((s) => s.title).join(', ')}',
                            style: const TextStyle(color: Palette.muted, fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Hand the stream to another app instead of the built-in player.
class _ExternalActions extends StatelessWidget {
  final String? url;
  final String quality;
  final String title;
  const _ExternalActions({required this.url, required this.quality, required this.title});

  @override
  Widget build(BuildContext context) {
    final link = url;
    if (link == null) return const SizedBox.shrink();
    final messenger = ScaffoldMessenger.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        FocusRing(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.open_in_new, size: 18),
            label: Text('External player · $quality'),
            onPressed: () async {
              Navigator.of(context).pop();
              try {
                await Native.openVideo(link, title: title);
              } catch (_) {
                messenger.showSnackBar(const SnackBar(content: Text('No video player app found')));
              }
            },
          ),
        ),
        FocusRing(
          child: OutlinedButton.icon(
            icon: const Icon(Icons.link, size: 18),
            label: const Text('Copy link'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: link));
              Navigator.of(context).pop();
              messenger.showSnackBar(const SnackBar(content: Text('Video link copied')));
            },
          ),
        ),
      ]),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../main.dart';
import '../widgets/common.dart';
import 'player_screen.dart';

class DetailsScreen extends StatefulWidget {
  final SearchItem item;
  const DetailsScreen({super.key, required this.item});

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> {
  HdRezkaApi? api;
  Object? error;

  int? translatorId;
  Future<SeriesTranslatorInfo?>? seriesFuture;
  int? season;
  bool descExpanded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      api = null;
      error = null;
    });
    try {
      final a = await app.session.get(widget.item.url);
      final p = app.progressFor(a.url);
      final tr = (p?.translatorId != null && a.translators.containsKey(p!.translatorId))
          ? p.translatorId
          : a.defaultTranslatorId;
      setState(() {
        api = a;
        season = p?.season;
        _selectTranslator(tr);
      });
      app.addHistory(SearchItem(
        title: a.name,
        url: widget.item.url,
        image: a.thumbnail ?? widget.item.image,
        category: a.category,
        info: [a.releaseYear?.toString(), a.rating.isEmpty ? null : '★ ${a.rating.value}']
            .whereType<String>()
            .join(' · '),
      ));
    } catch (e) {
      setState(() => error = e);
    }
  }

  void _selectTranslator(int? id) {
    translatorId = id;
    if (api!.type.isSeries && id != null) {
      seriesFuture = api!.seriesInfoFor(id);
    }
  }

  List<int> get _sortedTranslators => api!.sortTranslators(api!.translators.keys);

  // ------------------------------------------------------------------ actions

  void _play({int? s, int? e, List<(int, int)> playlist = const []}) {
    if (translatorId == null && api!.translators.isNotEmpty) return;
    final p = app.progressFor(api!.url);
    final resume = (p != null && p.season == s && p.episode == e && p.translatorId == translatorId)
        ? p.positionMs
        : 0;
    Navigator.of(context)
        .push(MaterialPageRoute(
          builder: (_) => PlayerScreen(
            api: api!,
            translatorId: translatorId,
            season: s,
            episode: e,
            playlist: playlist,
            resumeMs: resume,
          ),
        ))
        .then((_) => mounted ? setState(() {}) : null);
  }

  Future<void> _exportSeason(int s) async {
    final progress = ValueNotifier<(int, int)>((0, 0));
    final buf = StringBuffer('#EXTM3U\n');
    var cancelled = false;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text('Collecting season $s links'),
        content: ValueListenableBuilder<(int, int)>(
          valueListenable: progress,
          builder: (_, v, __) => Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: v.$2 == 0 ? null : v.$1 / v.$2),
            const SizedBox(height: 8),
            Text('${v.$1} / ${v.$2}'),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () {
              cancelled = true;
              Navigator.pop(ctx);
            },
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
    try {
      await for (final (ep, stream) in api!.getSeasonStreams(
        s,
        translation: translatorId,
        progress: (c, a) => progress.value = (c, a),
      )) {
        if (cancelled) return;
        if (stream == null) continue;
        final q = app.pickQuality(stream.qualities);
        buf
          ..writeln('#EXTINF:-1,${api!.name} S${s}E$ep')
          ..writeln(stream.videos[q]!.first);
      }
      if (cancelled || !mounted) return;
      Navigator.pop(context);
      await Clipboard.setData(ClipboardData(text: buf.toString()));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('M3U playlist copied to clipboard')));
      }
    } catch (e) {
      if (!cancelled && mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  // ---------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(api?.name ?? widget.item.title, overflow: TextOverflow.ellipsis),
        actions: [
          if (api != null)
            IconButton(
              tooltip: 'Copy page link',
              icon: const Icon(Icons.link),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: api!.url));
                ScaffoldMessenger.of(context)
                    .showSnackBar(const SnackBar(content: Text('Link copied')));
              },
            ),
        ],
      ),
      body: error != null
          ? ErrorView(
              error: error!,
              onRetry: _load,
              verifyUrl: app.session.client.rebase(widget.item.url),
            )
          : api == null
              ? const Center(child: CircularProgressIndicator())
              : _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final a = api!;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 120,
              height: 180,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Poster(url: a.thumbnailHQ ?? a.thumbnail),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.name, style: theme.textTheme.titleLarge),
                  if (a.origName != null)
                    Text(a.origName!,
                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    if (a.releaseYear != null) _chip('${a.releaseYear}'),
                    _chip(a.category.label),
                    _chip(a.type.isSeries ? 'TV series' : a.type.isMovie ? 'Movie' : a.type.name),
                    if (!a.rating.isEmpty)
                      _chip('★ ${a.rating.value}  (${a.rating.votes ?? 0})'),
                  ]),
                  const SizedBox(height: 12),
                  if (a.type.isMovie)
                    FilledButton.icon(
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('Play'),
                      onPressed: a.translators.isEmpty ? null : () => _play(),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (a.description.isNotEmpty)
          GestureDetector(
            onTap: () => setState(() => descExpanded = !descExpanded),
            child: Text(
              a.description,
              maxLines: descExpanded ? null : 4,
              overflow: descExpanded ? null : TextOverflow.ellipsis,
            ),
          ),
        if (a.translators.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Translation', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final id in _sortedTranslators)
                ChoiceChip(
                  label: Text(a.translators[id]!.name +
                      (a.translators[id]!.premium ? ' ★' : '')),
                  selected: translatorId == id,
                  onSelected: (_) => setState(() {
                    season = null;
                    _selectTranslator(id);
                  }),
                ),
            ],
          ),
        ] else
          const Padding(
            padding: EdgeInsets.only(top: 20),
            child: Text('No translations / video available for this title.'),
          ),
        if (a.type.isSeries && seriesFuture != null) _seriesSection(context),
        if (a.otherParts.length > 1) ...[
          const SizedBox(height: 20),
          Text('Other parts', style: theme.textTheme.titleMedium),
          for (final p in a.otherParts)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: Icon(p.current ? Icons.play_circle : Icons.movie_outlined),
              title: Text(p.title,
                  style: p.current ? const TextStyle(fontWeight: FontWeight.bold) : null),
              onTap: p.current || p.url.isEmpty
                  ? null
                  : () => openDetails(context, SearchItem(title: p.title, url: p.url)),
            ),
        ],
        if (a.infoTable.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text('Info', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final e in a.infoTable)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 110,
                    child: Text(e.key, style: TextStyle(color: theme.hintColor)),
                  ),
                  Expanded(child: Text(e.value)),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _chip(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.secondaryContainer,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(text, style: const TextStyle(fontSize: 12)),
      );

  Widget _seriesSection(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<SeriesTranslatorInfo?>(
      future: seriesFuture,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.hasError) {
          return ErrorView(
            error: snap.error!,
            onRetry: () => setState(() => _selectTranslator(translatorId)),
          );
        }
        final info = snap.data;
        if (info == null || info.seasons.isEmpty) {
          return const Padding(
            padding: EdgeInsets.only(top: 20),
            child: Text('No episodes for this translation.'),
          );
        }
        final seasons = info.seasons.keys.toList()..sort();
        final current = (season != null && info.seasons.containsKey(season)) ? season! : seasons.first;
        final eps = (info.episodes[current] ?? {}).keys.toList()..sort();
        final playlist = <(int, int)>[
          for (final s in seasons)
            for (final e in ((info.episodes[s] ?? {}).keys.toList()..sort())) (s, e),
        ];
        final prog = app.progressFor(api!.url);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 20),
            Row(
              children: [
                Text('Seasons', style: theme.textTheme.titleMedium),
                const Spacer(),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'm3u',
                      child: Text('Copy season $current as M3U playlist'),
                    ),
                  ],
                  onSelected: (_) => _exportSeason(current),
                ),
              ],
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final s in seasons)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(info.seasons[s]!),
                        selected: s == current,
                        onSelected: (_) => setState(() => season = s),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (prog?.episode != null && prog?.translatorId == translatorId)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FilledButton.tonalIcon(
                  icon: const Icon(Icons.play_arrow),
                  label: Text('Continue S${prog!.season} E${prog.episode}'),
                  onPressed: () => _play(s: prog.season, e: prog.episode, playlist: playlist),
                ),
              ),
            for (final e in eps)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  prog?.season == current && prog?.episode == e && prog?.translatorId == translatorId
                      ? Icons.play_circle_fill
                      : Icons.play_circle_outline,
                ),
                title: Text(info.episodes[current]![e]!),
                onTap: () => _play(s: current, e: e, playlist: playlist),
              ),
          ],
        );
      },
    );
  }
}

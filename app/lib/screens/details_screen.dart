import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/play_flow.dart';
import '../widgets/tv_focus.dart';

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
  SeriesTranslatorInfo? seriesInfo;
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
      if (!mounted) return;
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
      if (mounted) setState(() => error = e);
    }
  }

  void _selectTranslator(int? id) {
    translatorId = id;
    seriesInfo = null;
    if (api!.type.isSeries && id != null) {
      seriesFuture = api!.seriesInfoFor(id)
        ..then((info) {
          if (mounted && translatorId == id) setState(() => seriesInfo = info);
        }).catchError((_) {});
    }
  }

  List<int> get _sortedTranslators => api!.sortTranslators(api!.translators.keys);

  List<(int, int)> get _playlist {
    final info = seriesInfo;
    if (info == null) return const [];
    final seasons = info.seasons.keys.toList()..sort();
    return [
      for (final s in seasons)
        for (final e in ((info.episodes[s] ?? {}).keys.toList()..sort())) (s, e),
    ];
  }

  // ------------------------------------------------------------------ actions

  Future<void> _play({int? s, int? e}) async {
    if (translatorId == null && api!.translators.isNotEmpty) return;
    final p = app.progressFor(api!.url);
    final resume = (p != null && p.season == s && p.episode == e && p.translatorId == translatorId)
        ? p.positionMs
        : 0;
    await startPlayback(
      context,
      api: api!,
      translatorId: translatorId,
      season: s,
      episode: e,
      playlist: _playlist,
      resumeMs: resume,
    );
    if (mounted) setState(() {});
  }

  Future<void> _pickTranslator() async {
    final id = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _OptionSheet<int>(
        title: 'Translation',
        selected: translatorId,
        options: [
          for (final id in _sortedTranslators)
            (id, api!.translators[id]!.name + (api!.translators[id]!.premium ? '  ★ premium' : '')),
        ],
      ),
    );
    if (id != null && id != translatorId) {
      setState(() {
        season = null;
        _selectTranslator(id);
      });
    }
  }

  Future<void> _pickSeason(SeriesTranslatorInfo info) async {
    final seasons = info.seasons.keys.toList()..sort();
    final s = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _OptionSheet<int>(
        title: 'Season',
        selected: season ?? seasons.first,
        options: [for (final s in seasons) (s, info.seasons[s]!)],
      ),
    );
    if (s != null) setState(() => season = s);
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
      _snack('M3U playlist copied to clipboard');
    } catch (e) {
      if (!cancelled && mounted) {
        Navigator.pop(context);
        _snack('$e');
      }
    }
  }

  void _snack(String s) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  // ---------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    if (error != null || api == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.item.title)),
        body: error != null
            ? ErrorView(
                error: error!,
                onRetry: _load,
                verifyUrl: app.session.client.rebase(widget.item.url),
              )
            : const Center(child: CircularProgressIndicator()),
      );
    }
    final a = api!;
    return Scaffold(
      body: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth > 700;
        return CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              stretch: true,
              backgroundColor: Palette.bg,
              expandedHeight: wide ? 300 : c.maxWidth * 1.1,
              actions: [
                IconButton(
                  tooltip: 'Copy page link',
                  icon: const Icon(Icons.link),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: a.url));
                    _snack('Link copied');
                  },
                ),
                if (a.type.isSeries && seriesInfo != null)
                  PopupMenuButton<String>(
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                          value: 'm3u', child: Text('Copy season as M3U playlist')),
                    ],
                    onSelected: (_) => _exportSeason(
                        season ?? (seriesInfo!.seasons.keys.toList()..sort()).first),
                  ),
              ],
              flexibleSpace: FlexibleSpaceBar(
                background: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (wide)
                      ImageFiltered(
                        imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                        child: Opacity(
                            opacity: 0.5, child: Poster(url: a.thumbnailHQ ?? a.thumbnail)),
                      )
                    else
                      Poster(url: a.thumbnailHQ ?? a.thumbnail, alignment: Alignment.topCenter),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.black54, Colors.transparent, Palette.bg],
                          stops: [0.0, 0.35, 1.0],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, wide ? 0 : 4, 16, 40),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Transform.translate(
                                offset: const Offset(0, -150),
                                child: SizedBox(
                                  width: 220,
                                  child: AspectRatio(
                                    aspectRatio: 2 / 3,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(6),
                                      child: Poster(url: a.thumbnailHQ ?? a.thumbnail),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 32),
                              Expanded(child: _info(a)),
                            ],
                          )
                        : _info(a),
                  ),
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  Widget _info(HdRezkaApi a) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(a.name, style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
        if (a.origName != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(a.origName!, style: const TextStyle(color: Palette.muted, fontSize: 15)),
          ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (!a.rating.isEmpty)
              Text('★ ${a.rating.value}',
                  style: const TextStyle(color: Palette.green, fontWeight: FontWeight.bold)),
            if (a.releaseYear != null)
              Text('${a.releaseYear}', style: const TextStyle(color: Palette.muted)),
            _tag(a.type.isSeries ? 'SERIES' : a.type.isMovie ? 'MOVIE' : a.type.name),
            Text(a.category.label, style: const TextStyle(color: Palette.muted)),
            if (!a.rating.isEmpty && a.rating.votes != null)
              Text('${a.rating.votes} votes',
                  style: const TextStyle(color: Palette.muted, fontSize: 12)),
          ],
        ),
        const SizedBox(height: 16),
        _playButton(a),
        const SizedBox(height: 16),
        if (a.description.isNotEmpty)
          FocusRing(
            child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => setState(() => descExpanded = !descExpanded),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Text(
                  a.description,
                  maxLines: descExpanded ? null : 4,
                  overflow: descExpanded ? null : TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, height: 1.45),
                ),
              ),
            ),
          ),
        if (a.infoTable.isNotEmpty) ...[
          const SizedBox(height: 14),
          for (final e in a.infoTable.take(descExpanded ? 50 : 4))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${e.key}: ', style: const TextStyle(color: Palette.muted)),
                  TextSpan(text: e.value),
                ]),
                maxLines: descExpanded ? null : 2,
                overflow: descExpanded ? null : TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
        ],
        if (a.translators.isNotEmpty) ...[
          const SizedBox(height: 18),
          _SelectorButton(
            label: 'Translation',
            value: a.translators[translatorId]?.name ?? '—',
            onTap: a.translators.length > 1 ? _pickTranslator : null,
          ),
        ] else
          const Padding(
            padding: EdgeInsets.only(top: 20),
            child: Text('No video available for this title.',
                style: TextStyle(color: Palette.muted)),
          ),
        if (a.type.isSeries && seriesFuture != null) _episodes(),
        if (a.otherParts.length > 1) ...[
          const SizedBox(height: 28),
          const Text('More from this franchise',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          for (final p in a.otherParts)
            FocusRing(
              child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: p.current || p.url.isEmpty
                  ? null
                  : () => openDetails(context, SearchItem(title: p.title, url: p.url)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                child: Row(children: [
                  Icon(p.current ? Icons.play_circle_fill : Icons.movie_outlined,
                      color: p.current ? Palette.red : Palette.muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(p.title,
                        style: TextStyle(
                            fontWeight: p.current ? FontWeight.bold : FontWeight.normal)),
                  ),
                ]),
              ),
            ),
            ),
        ],
      ],
    );
  }

  Widget _tag(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          border: Border.all(color: Palette.muted),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Text(text, style: const TextStyle(fontSize: 11, color: Palette.muted)),
      );

  Widget _playButton(HdRezkaApi a) {
    final p = app.progressFor(a.url);
    String label = 'Play';
    VoidCallback? onTap;
    if (a.translators.isEmpty) {
      onTap = null;
    } else if (a.type.isMovie) {
      label = (p != null && p.positionMs > 60000) ? 'Resume' : 'Play';
      onTap = () => _play();
    } else if (a.type.isSeries) {
      final list = _playlist;
      if (list.isEmpty) {
        onTap = null;
      } else if (p?.episode != null &&
          p?.translatorId == translatorId &&
          list.contains((p!.season!, p.episode!))) {
        label = 'Resume  S${p.season} E${p.episode}';
        onTap = () => _play(s: p.season, e: p.episode);
      } else {
        label = 'Play  S${list.first.$1} E${list.first.$2}';
        onTap = () => _play(s: list.first.$1, e: list.first.$2);
      }
    }
    return SizedBox(
      width: double.infinity,
      child: WhiteButton(
          icon: Icons.play_arrow, label: label, onPressed: onTap, autofocus: true),
    );
  }

  Widget _episodes() {
    return FutureBuilder<SeriesTranslatorInfo?>(
      future: seriesFuture,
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
            onRetry: () => setState(() => _selectTranslator(translatorId)),
          );
        }
        final info = snap.data;
        if (info == null || info.seasons.isEmpty) {
          return const Padding(
            padding: EdgeInsets.only(top: 20),
            child: Text('No episodes for this translation.',
                style: TextStyle(color: Palette.muted)),
          );
        }
        final seasons = info.seasons.keys.toList()..sort();
        final current =
            (season != null && info.seasons.containsKey(season)) ? season! : seasons.first;
        final eps = (info.episodes[current] ?? {}).keys.toList()..sort();
        final prog = app.progressFor(api!.url);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 28),
            Row(
              children: [
                const Text('Episodes',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const Spacer(),
                FocusRing(
                  child: Material(
                  color: Palette.surfaceHigh,
                  borderRadius: BorderRadius.circular(4),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: seasons.length > 1 ? () => _pickSeason(info) : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(info.seasons[current]!,
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        if (seasons.length > 1) const Icon(Icons.arrow_drop_down),
                      ]),
                    ),
                  ),
                ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final e in eps)
              _EpisodeTile(
                number: e,
                title: info.episodes[current]![e]!,
                watched: prog?.season == current &&
                    prog?.episode == e &&
                    prog?.translatorId == translatorId,
                onTap: () => _play(s: current, e: e),
              ),
          ],
        );
      },
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  final int number;
  final String title;
  final bool watched;
  final VoidCallback onTap;
  const _EpisodeTile({
    required this.number,
    required this.title,
    required this.watched,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return FocusRing(
      child: InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Palette.surfaceHigh)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Text('$number',
                  style: const TextStyle(
                      fontSize: 22, color: Palette.muted, fontWeight: FontWeight.w300)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  if (watched) ...[
                    const SizedBox(height: 6),
                    Container(height: 3, width: 80, color: Palette.red),
                  ],
                ],
              ),
            ),
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white70),
              ),
              padding: const EdgeInsets.all(4),
              child: const Icon(Icons.play_arrow, size: 20),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _SelectorButton extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;
  const _SelectorButton({required this.label, required this.value, this.onTap});

  @override
  Widget build(BuildContext context) {
    return FocusRing(
      child: Material(
      color: Palette.surface,
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(children: [
            const Icon(Icons.record_voice_over_outlined, size: 20, color: Palette.muted),
            const SizedBox(width: 10),
            Text('$label: ', style: const TextStyle(color: Palette.muted)),
            Expanded(
              child: Text(value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
            if (onTap != null) const Icon(Icons.arrow_drop_down),
          ]),
        ),
      ),
      ),
    );
  }
}

/// Bottom-sheet picker (translation / season).
class _OptionSheet<T> extends StatelessWidget {
  final String title;
  final T? selected;
  final List<(T, String)> options;
  const _OptionSheet({required this.title, required this.selected, required this.options});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(title,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final (v, label) in options)
                    FocusRing(
                      child: ListTile(
                      autofocus: v == selected,
                      title: Text(label,
                          style: TextStyle(
                            fontWeight: v == selected ? FontWeight.bold : FontWeight.normal,
                          )),
                      trailing:
                          v == selected ? const Icon(Icons.check, color: Palette.red) : null,
                      onTap: () => Navigator.of(context).pop(v),
                    ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

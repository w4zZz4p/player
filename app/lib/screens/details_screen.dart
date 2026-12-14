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
        final wide = c.maxWidth >= kWideLayout;
        final pad = wide ? 56.0 : 16.0;
        return ListView(
          padding: EdgeInsets.zero,
          children: [
            wide ? _wideHero(a, c.maxWidth) : _phoneHero(a, c.maxWidth),
            Padding(
              padding: EdgeInsets.fromLTRB(pad, wide ? 8 : 0, pad, 40),
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1400),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!wide) ...[
                        const SizedBox(height: 16),
                        _actions(a, wide),
                      ],
                      if (a.translators.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 20),
                          child: Text('No video available for this title.',
                              style: TextStyle(color: Palette.muted)),
                        ),
                      if (a.type.isSeries && seriesFuture != null) _episodes(wide),
                      if (!wide && a.description.isNotEmpty) ...[
                        const SizedBox(height: 22),
                        _description(a, wide),
                      ],
                      if (a.infoTable.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        _infoTable(a, wide),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      }),
    );
  }

  /// Phone: backdrop, poster overlapping it, the full title beside the poster.
  Widget _phoneHero(HdRezkaApi a, double width) {
    final image = a.thumbnailHQ ?? a.thumbnail;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 230,
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              Opacity(opacity: 0.6, child: Poster(url: image, alignment: const Alignment(0, -0.4), backdrop: true)),
              const _Scrim(),
              Positioned(
                left: 8,
                top: MediaQuery.paddingOf(context).top + 8,
                right: 8,
                child: Row(children: [
                  _RoundButton(
                      icon: Icons.arrow_back,
                      tooltip: 'Back',
                      onTap: () => Navigator.of(context).maybePop()),
                  const Spacer(),
                  ..._toolButtons(a),
                ]),
              ),
              Positioned(
                left: 16,
                bottom: -44,
                width: 96,
                height: 144,
                child: _PosterBox(url: image),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(128, 12, 16, 0),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.name,
                    style: const TextStyle(
                        fontSize: 22, height: 1.2, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                _meta(a, 13),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// TV / tablet: one backdrop band with poster, title, description and actions.
  Widget _wideHero(HdRezkaApi a, double width) {
    final image = a.thumbnailHQ ?? a.thumbnail;
    return Stack(
      children: [
        Positioned.fill(child: Opacity(opacity: 0.5, child: Poster(url: image, backdrop: true))),
        const Positioned.fill(child: _Scrim(sideways: true)),
        Padding(
          padding: const EdgeInsets.fromLTRB(56, 36, 56, 28),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 200, height: 300, child: _PosterBox(url: image)),
              const SizedBox(width: 36),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      TextButton.icon(
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.arrow_back, color: Palette.muted),
                        label: const Text('Back',
                            style: TextStyle(color: Palette.muted, fontSize: 17)),
                      ),
                      const Spacer(),
                      ..._toolButtons(a),
                    ]),
                    const SizedBox(height: 8),
                    Text(a.name,
                        style: const TextStyle(
                            fontSize: 44, height: 1.1, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 10),
                    _meta(a, 19),
                    if (a.description.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 820),
                        child: _description(a, true),
                      ),
                    ],
                    const SizedBox(height: 20),
                    _actions(a, true),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _toolButtons(HdRezkaApi a) => [
        _RoundButton(
          icon: Icons.link,
          tooltip: 'Copy page link',
          onTap: () {
            Clipboard.setData(ClipboardData(text: a.url));
            _snack('Link copied');
          },
        ),
        if (a.type.isSeries && seriesInfo != null) ...[
          const SizedBox(width: 8),
          _RoundButton(
            icon: Icons.playlist_add,
            tooltip: 'Copy season as M3U playlist',
            onTap: () =>
                _exportSeason(season ?? (seriesInfo!.seasons.keys.toList()..sort()).first),
          ),
        ],
      ];

  Widget _meta(HdRezkaApi a, double size) {
    final parts = [
      if (a.origName != null) a.origName!,
      if (a.releaseYear != null) '${a.releaseYear}',
      a.type.isSeries ? 'Series' : a.category.label,
    ];
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: parts.join(' · ')),
        if (!a.rating.isEmpty) ...[
          const TextSpan(text: ' · '),
          TextSpan(
              text: '★ ${a.rating.value}',
              style: const TextStyle(color: Palette.accent, fontWeight: FontWeight.w800)),
        ],
      ]),
      style: TextStyle(fontSize: size, color: Palette.muted, height: 1.35),
    );
  }

  Widget _description(HdRezkaApi a, bool wide) => FocusRing(
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => setState(() => descExpanded = !descExpanded),
          child: Text(
            a.description,
            maxLines: descExpanded ? null : (wide ? 3 : 4),
            overflow: descExpanded ? null : TextOverflow.ellipsis,
            style: TextStyle(fontSize: wide ? 18 : 14, height: 1.5, color: const Color(0xFFD5CCC2)),
          ),
        ),
      );

  Widget _infoTable(HdRezkaApi a, bool wide) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final e in a.infoTable)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: '${e.key}: ', style: const TextStyle(color: Palette.muted)),
                  TextSpan(text: e.value),
                ]),
                style: TextStyle(fontSize: wide ? 16 : 13, height: 1.4),
              ),
            ),
        ],
      );

  /// Resume / Play (the one amber button) and the translation pill.
  Widget _actions(HdRezkaApi a, bool wide) {
    final (label, onTap) = _playAction(a);
    final translation = a.translators.isEmpty
        ? null
        : OutlinedButton(
            onPressed: a.translators.length > 1 ? _pickTranslator : null,
            style: OutlinedButton.styleFrom(
              minimumSize: Size(48, wide ? 60 : 52),
              textStyle: TextStyle(fontFamily: kFont, fontSize: wide ? 19 : 14, fontWeight: FontWeight.w700),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 320 : 150),
                child: Text(a.translators[translatorId]?.name ?? 'Translation',
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              if (a.translators.length > 1) ...[
                const SizedBox(width: 4),
                const Icon(Icons.expand_more, size: 20),
              ],
            ]),
          );
    final play = FilledButton.icon(
      autofocus: true,
      onPressed: onTap,
      style: FilledButton.styleFrom(minimumSize: Size(48, wide ? 60 : 52)),
      icon: Icon(Icons.play_arrow, size: wide ? 28 : 24),
      label: Text(label, style: TextStyle(fontSize: wide ? 20 : 16)),
    );
    if (wide) {
      return Wrap(spacing: 14, runSpacing: 12, children: [play, if (translation != null) translation]);
    }
    return Row(children: [
      Expanded(child: play),
      if (translation != null) ...[const SizedBox(width: 8), translation],
    ]);
  }

  (String, VoidCallback?) _playAction(HdRezkaApi a) {
    final p = app.progressFor(a.url);
    if (a.translators.isEmpty) return ('Play', null);
    if (a.type.isMovie) {
      return ((p != null && p.positionMs > 60000) ? 'Resume' : 'Play', () => _play());
    }
    final list = _playlist;
    if (list.isEmpty) return ('Play', null);
    if (_current case final cur?) {
      return ('Resume S${cur.$1} E${cur.$2}', () => _play(s: cur.$1, e: cur.$2));
    }
    return ('Play S${list.first.$1} E${list.first.$2}', () => _play(s: list.first.$1, e: list.first.$2));
  }

  /// The episode the user is on (same translation), if any.
  (int, int)? get _current {
    final p = app.progressFor(api!.url);
    if (p?.episode == null || p?.translatorId != translatorId) return null;
    final cur = (p!.season!, p.episode!);
    return _playlist.contains(cur) ? cur : null;
  }

  Widget _episodes(bool wide) {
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
        final shown =
            (season != null && info.seasons.containsKey(season)) ? season! : seasons.first;
        final eps = (info.episodes[shown] ?? {}).keys.toList()..sort();
        final cur = _current;
        final curIndex = cur == null ? -1 : _playlist.indexOf(cur);
        final tile = wide ? 84.0 : 56.0;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: wide ? 24 : 26),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text('Episodes',
                      style: TextStyle(fontSize: wide ? 26 : 18, fontWeight: FontWeight.w800)),
                ),
                if (seasons.length > 1)
                  for (final s in seasons)
                    PillChip(
                      label: wide ? info.seasons[s]! : 'S$s',
                      large: wide,
                      selected: s == shown,
                      onTap: () => setState(() => season = s),
                    ),
              ],
            ),
            SizedBox(height: wide ? 18 : 14),
            Wrap(
              spacing: wide ? 14 : 8,
              runSpacing: wide ? 14 : 8,
              children: [
                for (final e in eps)
                  _EpisodeTile(
                    number: e,
                    title: info.episodes[shown]![e]!,
                    size: tile,
                    state: (shown, e) == cur
                        ? _Ep.current
                        : curIndex >= 0 && _playlist.indexOf((shown, e)) < curIndex
                            ? _Ep.watched
                            : _Ep.unwatched,
                    onTap: () => _play(s: shown, e: e),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _Scrim extends StatelessWidget {
  final bool sideways;
  const _Scrim({this.sideways = false});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: sideways
              ? const LinearGradient(
                  colors: [Palette.bg, Color(0xD914110F), Color(0x6614110F)],
                  stops: [0.0, 0.5, 1.0],
                )
              : const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x8014110F), Color(0x0014110F), Palette.bg],
                  stops: [0.0, 0.4, 1.0],
                ),
        ),
      );
}

class _PosterBox extends StatelessWidget {
  final String? url;
  const _PosterBox({this.url});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 24, offset: Offset(0, 8))],
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Poster(url: url)),
      );
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _RoundButton({required this.icon, required this.tooltip, required this.onTap});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        style: IconButton.styleFrom(
          backgroundColor: const Color(0xB314110F),
          fixedSize: const Size(44, 44),
        ).copyWith(side: focusSide(color: Palette.accent)),
        icon: Icon(icon, color: Palette.text),
      );
}

enum _Ep { watched, current, unwatched }

/// Numbered episode tile: dim when watched, amber for the current one.
class _EpisodeTile extends StatelessWidget {
  final int number;
  final String title;
  final double size;
  final _Ep state;
  final VoidCallback onTap;
  const _EpisodeTile({
    required this.number,
    required this.title,
    required this.size,
    required this.state,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (state) {
      _Ep.current => (Palette.accent, Palette.onAccent),
      _Ep.watched => (Palette.watched, Palette.dim),
      _Ep.unwatched => (Palette.surfaceHigh, Palette.text),
    };
    return Tooltip(
      message: title,
      child: FocusRing(
        radius: 12,
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size * 0.9,
              child: Stack(children: [
                Center(
                  child: Text('$number',
                      style: TextStyle(
                          fontSize: size * 0.32, fontWeight: FontWeight.w800, color: fg)),
                ),
                if (state != _Ep.unwatched)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 3,
                    child: ColoredBox(
                        color: state == _Ep.current ? Palette.onAccent : Palette.watchedBar),
                  ),
              ]),
            ),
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
                          v == selected ? const Icon(Icons.check, color: Palette.accent) : null,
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

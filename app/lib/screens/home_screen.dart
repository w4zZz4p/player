import 'dart:ui';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/update_dialog.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  static const sections = [
    ('New releases', '/new/'),
    ('Films', '/films/'),
    ('Series', '/series/'),
    ('Cartoons', '/cartoons/'),
    ('Anime', '/animation/'),
  ];

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();
  Map<String, Future<List<SearchItem>>> _rows = {};
  String _sessionKey = '';
  double _appBarOpacity = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final o = (_scroll.offset / 200).clamp(0.0, 1.0);
      if (o != _appBarOpacity) setState(() => _appBarOpacity = o);
    });
    app.addListener(_onApp);
    _load();
    if (app.autoUpdateCheck) {
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) checkForUpdateOnStart(context);
      });
    }
  }

  @override
  void dispose() {
    app.removeListener(_onApp);
    _scroll.dispose();
    super.dispose();
  }

  String get _key => '${app.origin}|${app.session.cookies.length}|${app.userAgent}';

  void _onApp() {
    if (_key != _sessionKey) {
      _load();
    } else {
      setState(() {}); // history changed
    }
  }

  void _load() {
    _sessionKey = _key;
    setState(() {
      _rows = {
        for (final s in HomeScreen.sections) s.$2: app.session.browse(s.$2, 1),
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final newRow = _rows['/new/'];
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(kToolbarHeight),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.75 + 0.25 * _appBarOpacity),
                Colors.black.withValues(alpha: _appBarOpacity),
              ],
            ),
          ),
          child: AppBar(
            backgroundColor: Colors.transparent,
            title: const Text(
              'REZKA',
              style: TextStyle(
                color: Palette.red,
                fontWeight: FontWeight.w900,
                fontSize: 26,
                letterSpacing: 2,
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Search',
                icon: const Icon(Icons.search, size: 28),
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const SearchScreen())),
              ),
              IconButton(
                tooltip: 'Open site in browser',
                icon: const Icon(Icons.public),
                onPressed: () => openVerification(context),
              ),
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.account_circle_outlined, size: 28),
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
              ),
            ],
          ),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          _load();
          await Future.wait(_rows.values.map((f) => f.catchError((_) => <SearchItem>[])));
        },
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            FutureBuilder<List<SearchItem>>(
              future: newRow,
              builder: (context, snap) {
                if (snap.hasError) {
                  return _BlockedHero(error: snap.error!, onRetry: _load);
                }
                final items = snap.data;
                if (items == null) return const _HeroSkeleton();
                if (items.isEmpty) return const SizedBox(height: kToolbarHeight + 24);
                return _Hero(item: items.first);
              },
            ),
            if (app.history.isNotEmpty)
              PosterRow(title: 'Continue watching', items: app.history),
            for (final s in HomeScreen.sections)
              FutureBuilder<List<SearchItem>>(
                future: _rows[s.$2],
                builder: (context, snap) {
                  if (snap.hasError) return const SizedBox.shrink();
                  final items = snap.data;
                  if (items == null) return PosterRowSkeleton(title: s.$1);
                  if (items.isEmpty) return const SizedBox.shrink();
                  final list = s.$2 == '/new/' && items.length > 1 ? items.sublist(1) : items;
                  return PosterRow(
                    title: s.$1,
                    items: list,
                    onSeeAll: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => CategoryScreen(title: s.$1, path: s.$2),
                    )),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Big featured title at the top. Loads the details page for the
/// high-quality poster and description (falls back to listing data).
class _Hero extends StatefulWidget {
  final SearchItem item;
  const _Hero({required this.item});

  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  HdRezkaApi? _api;

  @override
  void initState() {
    super.initState();
    app.session.get(widget.item.url).then((a) {
      if (mounted) setState(() => _api = a);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final image = _api?.thumbnailHQ ?? item.image;
    final title = _api?.name ?? item.title;
    final meta = [
      if (_api?.releaseYear != null) '${_api!.releaseYear}',
      if (_api != null && !_api!.rating.isEmpty) '★ ${_api!.rating.value}',
      _api?.category.label ?? item.category?.label,
      if (_api == null) item.info,
    ].whereType<String>().where((s) => s.isNotEmpty).join('  •  ');

    final buttons = Wrap(
      spacing: 12,
      runSpacing: 8,
      children: [
        WhiteButton(
          icon: Icons.play_arrow,
          label: 'Play',
          autofocus: true,
          onPressed: () => openDetails(context, item),
        ),
        GreyButton(
          icon: Icons.info_outline,
          label: 'More info',
          onPressed: () => openDetails(context, item),
        ),
      ],
    );

    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth > 640;
      if (!wide) {
        // Mobile: full-width poster with gradient + centered actions.
        return SizedBox(
          height: c.maxWidth * 1.35,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Poster(url: image, alignment: Alignment.topCenter),
              const _BottomFade(),
              Positioned(
                left: 16,
                right: 16,
                bottom: 16,
                child: Column(
                  children: [
                    Text(title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 6),
                    Text(meta, style: const TextStyle(color: Palette.muted)),
                    const SizedBox(height: 14),
                    buttons,
                  ],
                ),
              ),
            ],
          ),
        );
      }
      // Wide window / tablet: blurred backdrop, poster left, text right.
      final h = (c.maxWidth * 0.42).clamp(360.0, 520.0);
      return SizedBox(
        height: h,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ImageFiltered(
              imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Opacity(opacity: 0.55, child: Poster(url: image)),
            ),
            const _BottomFade(),
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.black87, Colors.transparent],
                  stops: [0.0, 0.8],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(40, kToolbarHeight + 16, 40, 28),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  AspectRatio(
                    aspectRatio: 2 / 3,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Poster(url: image),
                    ),
                  ),
                  const SizedBox(width: 32),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Text(title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 8),
                        Text(meta, style: const TextStyle(color: Palette.muted, fontSize: 15)),
                        if (_api != null && _api!.description.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Text(_api!.description,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15, height: 1.4)),
                        ],
                        const SizedBox(height: 20),
                        buttons,
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _BottomFade extends StatelessWidget {
  const _BottomFade();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.transparent, Palette.bg],
            stops: [0.0, 0.45, 1.0],
          ),
        ),
      );
}

class _HeroSkeleton extends StatelessWidget {
  const _HeroSkeleton();

  @override
  Widget build(BuildContext context) => const SizedBox(
        height: 380,
        child: Center(child: CircularProgressIndicator()),
      );
}

/// Shown instead of the hero when the mirror needs a browser check / login.
class _BlockedHero extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  const _BlockedHero({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, kToolbarHeight + 40, 16, 8),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Palette.surface,
          borderRadius: BorderRadius.circular(6),
        ),
        child: ErrorView(
          error: error,
          onRetry: onRetry,
          verifyUrl: '${app.origin}/new/',
        ),
      ),
    );
  }
}

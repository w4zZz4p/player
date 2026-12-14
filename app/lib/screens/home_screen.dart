import 'package:flutter/material.dart';

import '../api/api.dart';
import '../app_state.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/tv_focus.dart';
import '../widgets/update_dialog.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

/// Start page ("poster shelf"): category tabs, the title to continue, and a
/// grid of the chosen category. Phones get a search bar and chips; wide
/// screens (TV) put the tabs, search and settings in one top bar.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  static const sections = [
    ('New', '/new/'),
    ('Films', '/films/'),
    ('Series', '/series/'),
    ('Cartoons', '/cartoons/'),
    ('Anime', '/animation/'),
    ('History', ''),
  ];

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _section = 0;
  String _sessionKey = '';
  int _historyRev = 0;

  @override
  void initState() {
    super.initState();
    _sessionKey = _key;
    app.addListener(_onApp);
    if (app.autoUpdateCheck) {
      Future.delayed(const Duration(seconds: 3), () {
        if (mounted) checkForUpdateOnStart(context);
      });
    }
  }

  @override
  void dispose() {
    app.removeListener(_onApp);
    super.dispose();
  }

  String get _key => '${app.origin}|${app.session.cookies.length}|${app.userAgent}';

  void _onApp() => setState(() {
        _sessionKey = _key; // a new mirror / login reloads the grid (key below)
        _historyRev++;
      });

  void _openSearch() =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchScreen()));

  void _openSettings() =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= kWideLayout;
    final (label, path) = HomeScreen.sections[_section];
    final history = path.isEmpty;
    final pad = wide ? 48.0 : 16.0;
    final resume = app.history.where((h) => app.progressFor(h.url) != null).take(2).toList();

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: PagedGrid(
          key: ValueKey('$_sessionKey|$path|${history ? _historyRev : 0}'),
          loader: (page) async => history
              ? (page == 1 ? app.history : <SearchItem>[])
              : app.session.browse(path, page),
          verifyUrl: history ? null : '${app.origin}$path',
          header: [
            wide ? _tvBar(pad) : _phoneBar(pad),
            if (resume.isNotEmpty && !history)
              Padding(
                padding: EdgeInsets.fromLTRB(pad, wide ? 8 : 4, pad, 0),
                child: wide
                    ? Row(children: [
                        for (final (i, h) in resume.indexed) ...[
                          if (i > 0) const SizedBox(width: 20),
                          Expanded(child: _ContinueCard(item: h, wide: true)),
                        ],
                        if (resume.length == 1) const Spacer(),
                      ])
                    : _ContinueCard(item: resume.first, wide: false),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(pad, wide ? 28 : 22, pad, wide ? 16 : 12),
              child: Text(
                history ? 'History' : (_section == 0 ? 'New releases' : label),
                style: TextStyle(fontSize: wide ? 26 : 18, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _phoneBar(double pad) => Padding(
        padding: EdgeInsets.fromLTRB(pad, 12, pad, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              const Text('Rezka',
                  style: TextStyle(
                      fontSize: 24, fontWeight: FontWeight.w800, color: Palette.accent)),
              const Spacer(),
              _RoundIcon(icon: Icons.settings_outlined, tooltip: 'Settings', onTap: _openSettings),
            ]),
            const SizedBox(height: 12),
            FocusRing(
              radius: 24,
              child: Material(
                color: Palette.surface,
                shape: const StadiumBorder(),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: _openSearch,
                  child: const SizedBox(
                    height: 48,
                    child: Row(children: [
                      SizedBox(width: 16),
                      Icon(Icons.search, color: Palette.muted),
                      SizedBox(width: 10),
                      Text('Search films and series',
                          style: TextStyle(color: Palette.muted, fontSize: 15)),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(children: [
                for (final (i, s) in HomeScreen.sections.indexed) ...[
                  if (i > 0) const SizedBox(width: 6),
                  PillChip(
                    label: s.$1,
                    selected: i == _section,
                    onTap: () => setState(() => _section = i),
                  ),
                ],
              ]),
            ),
          ],
        ),
      );

  Widget _tvBar(double pad) => Padding(
        padding: EdgeInsets.fromLTRB(pad, 28, pad, 12),
        child: Row(children: [
          const Text('Rezka',
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: Palette.accent)),
          const SizedBox(width: 32),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Row(children: [
                for (final (i, s) in HomeScreen.sections.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  PillChip(
                    label: s.$1,
                    large: true,
                    selected: i == _section,
                    autofocus: i == 0,
                    onTap: () => setState(() => _section = i),
                  ),
                ],
              ]),
            ),
          ),
          const SizedBox(width: 16),
          _RoundIcon(icon: Icons.search, tooltip: 'Search', onTap: _openSearch, size: 56),
          const SizedBox(width: 12),
          _RoundIcon(
              icon: Icons.settings_outlined, tooltip: 'Settings', onTap: _openSettings, size: 56),
        ]),
      );
}

class _RoundIcon extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  const _RoundIcon({required this.icon, required this.tooltip, required this.onTap, this.size = 44});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        style: IconButton.styleFrom(
          backgroundColor: Palette.surface,
          fixedSize: Size(size, size),
        ).copyWith(side: focusSide(color: Palette.accent)),
        icon: Icon(icon, size: size * 0.5, color: Palette.text),
      );
}

/// "Continue" card: poster, title (full), where you stopped.
class _ContinueCard extends StatelessWidget {
  final SearchItem item;
  final bool wide;
  const _ContinueCard({required this.item, required this.wide});

  @override
  Widget build(BuildContext context) {
    final p = app.progressFor(item.url);
    return FocusRing(
      radius: 18,
      child: Material(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => openDetails(context, item),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              SizedBox(
                width: wide ? 60 : 64,
                height: wide ? 90 : 96,
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(8), child: Poster(url: item.image)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('CONTINUE',
                        style: TextStyle(
                            fontSize: wide ? 14 : 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
                            color: Palette.accent)),
                    const SizedBox(height: 4),
                    Text(item.title,
                        style: TextStyle(
                            fontSize: wide ? 22 : 17, fontWeight: FontWeight.w800, height: 1.2)),
                    if (_where(p) case final w?) ...[
                      const SizedBox(height: 4),
                      Text(w,
                          style: TextStyle(fontSize: wide ? 17 : 13, color: Palette.muted)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.play_circle_fill, size: wide ? 44 : 36, color: Palette.text),
            ]),
          ),
        ),
      ),
    );
  }

  static String? _where(WatchProgress? p) {
    if (p == null) return null;
    final at = _clock(p.positionMs);
    if (p.season != null && p.episode != null) {
      return 'Season ${p.season} · Episode ${p.episode}${at == null ? '' : ' · $at'}';
    }
    return at == null ? null : 'Stopped at $at';
  }

  static String? _clock(int ms) {
    if (ms < 60000) return null;
    final m = ms ~/ 60000;
    return m >= 60 ? '${m ~/ 60} h ${m % 60} min' : '$m min';
  }
}

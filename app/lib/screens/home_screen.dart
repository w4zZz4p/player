import 'package:flutter/material.dart';

import '../api/api.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/continue_carousel.dart';
import '../widgets/search_results.dart';
import '../widgets/tv_text_field.dart';
import '../widgets/update_dialog.dart';
import 'settings_screen.dart';

/// Start page ("poster shelf"): category tabs, the title to continue, and a
/// grid of the chosen category. On top: the search field with settings next
/// to it, the category chips below. Typing in the search field shows the
/// results in place of the grid.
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

  final _searchCtl = TextEditingController();
  final _searchFocus = FocusNode();
  // Keeps the bar (and its text field, with focus) alive when the body
  // switches between the grid and the search results.
  final _barKey = GlobalKey();
  String? _submitted;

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
    _searchCtl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  String get _key => '${app.origin}|${app.session.cookies.length}|${app.userAgent}';

  void _onApp() => setState(() {
        _sessionKey = _key; // a new mirror / login reloads the grid (key below)
        _historyRev++;
      });

  bool get _searching => _searchCtl.text.trim().isNotEmpty;

  void _closeSearch() {
    _searchCtl.clear();
    _searchFocus.unfocus();
    setState(() {
      _submitted = null;
    });
  }

  Widget _searchField({required bool large}) => TvTextField(
        controller: _searchCtl,
        focusNode: _searchFocus,
        // TV: type right in the field with the TV's own keyboard.
        inline: true,
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: large ? 20 : 15),
        decoration: InputDecoration(
          hintText: 'Search films and series',
          hintStyle: TextStyle(color: Palette.muted, fontSize: large ? 20 : 15),
          prefixIcon: const Icon(Icons.search, color: Palette.muted),
          suffixIcon: _searchCtl.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  icon: const Icon(Icons.close, color: Palette.muted),
                  onPressed: () {
                    _searchCtl.clear();
                    setState(() => _submitted = null);
                    _searchFocus.requestFocus();
                  },
                ),
          isDense: !large,
          contentPadding: EdgeInsets.symmetric(vertical: large ? 16 : 14),
          border: const OutlineInputBorder(
              borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(28))),
          focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: large ? Colors.white : Palette.accent, width: 2),
              borderRadius: const BorderRadius.all(Radius.circular(28))),
        ),
        onChanged: (_) => setState(() => _submitted = null),
        onSubmitted: (q) => setState(() => _submitted = q.trim().isEmpty ? null : q.trim()),
      );

  void _openSettings() =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= kWideLayout;
    final (label, path) = HomeScreen.sections[_section];
    final history = path.isEmpty;
    final pad = wide ? 48.0 : 16.0;
    final resume = app.history.where((h) => app.progressFor(h.url) != null).take(10).toList();
    final bar = KeyedSubtree(key: _barKey, child: _bar(wide, pad));

    return PopScope(
      // Back first closes the search, then leaves the app.
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closeSearch();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: _searching
              ? Column(children: [
                  bar,
                  Expanded(child: SearchResults(query: _searchCtl.text, submitted: _submitted)),
                ])
              : PagedGrid(
                  key: ValueKey('$_sessionKey|$path|${history ? _historyRev : 0}'),
                  loader: (page) async => history
                      ? (page == 1 ? app.history : <SearchItem>[])
                      : app.session.browse(path, page),
                  verifyUrl: history ? null : '${app.origin}$path',
                  header: [
                    bar,
                    if (resume.isNotEmpty && !history)
                      Padding(
                        padding: EdgeInsets.only(top: wide ? 8 : 4),
                        child: ContinueCarousel(items: resume, wide: wide, pad: pad),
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
      ),
    );
  }

  /// Search field (as wide as it gets) with settings on the right, the
  /// category chips below. Same on phones and TV, just larger on TV.
  Widget _bar(bool wide, double pad) => Padding(
        padding: EdgeInsets.fromLTRB(pad, wide ? 28 : 12, pad, wide ? 12 : 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(child: _searchField(large: wide)),
              SizedBox(width: wide ? 16 : 10),
              _RoundIcon(
                  icon: Icons.settings_outlined,
                  tooltip: 'Settings',
                  onTap: _openSettings,
                  size: wide ? 56 : 48),
            ]),
            if (!_searching) ...[
              SizedBox(height: wide ? 16 : 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                child: Row(children: [
                  for (final (i, s) in HomeScreen.sections.indexed) ...[
                    if (i > 0) SizedBox(width: wide ? 8 : 6),
                    PillChip(
                      label: s.$1,
                      large: wide,
                      selected: i == _section,
                      // TV: start on the chips, not in the field (that
                      // would pop up the keyboard).
                      autofocus: wide && i == 0,
                      onTap: () => setState(() => _section = i),
                    ),
                  ],
                ]),
              ),
            ],
          ],
        ),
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

import 'package:flutter/material.dart';

import '../main.dart';
import '../widgets/common.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static const sections = [
    ('New', '/new/'),
    ('Films', '/films/'),
    ('Series', '/series/'),
    ('Cartoons', '/cartoons/'),
    ('Anime', '/animation/'),
  ];

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: sections.length + 1,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Rezka'),
          actions: [
            IconButton(
              tooltip: 'Search',
              icon: const Icon(Icons.search),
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
              icon: const Icon(Icons.settings),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              const Tab(text: 'History'),
              for (final s in sections) Tab(text: s.$1),
            ],
          ),
        ),
        body: ListenableBuilder(
          listenable: app,
          builder: (context, _) {
            // Rebuild grids whenever the mirror / cookies change.
            final sessionKey = '${app.origin}|${app.session.cookies.length}|${app.userAgent}';
            return TabBarView(
              children: [
                const _HistoryTab(),
                for (final s in sections)
                  PagedGrid(
                    key: ValueKey('$sessionKey${s.$2}'),
                    loader: (page) => app.session.browse(s.$2, page),
                    verifyUrl: '${app.origin}${s.$2}',
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HistoryTab extends StatelessWidget {
  const _HistoryTab();

  @override
  Widget build(BuildContext context) {
    final h = app.history;
    if (h.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Nothing watched yet.\nUse search or browse the tabs.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 160,
        childAspectRatio: 0.52,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: h.length,
      itemBuilder: (_, i) => PosterCard(item: h[i]),
    );
  }
}

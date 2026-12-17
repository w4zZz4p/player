import 'package:flutter/material.dart';

import '../api/api.dart';
import '../app_state.dart';
import '../main.dart';
import '../theme.dart';
import 'common.dart';
import 'tv_focus.dart';

/// The titles to continue, newest first, in a row you swipe through. Phones
/// show one card at a time (snapping, the next one peeking in, dots below);
/// wide screens show two, and the remote's left/right scroll the row.
class ContinueCarousel extends StatefulWidget {
  final List<SearchItem> items;
  final bool wide;
  final double pad;
  const ContinueCarousel({super.key, required this.items, required this.wide, required this.pad});

  @override
  State<ContinueCarousel> createState() => _ContinueCarouselState();
}

class _ContinueCarouselState extends State<ContinueCarousel> {
  final _pages = PageController(viewportFraction: 0.92);
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final pad = widget.pad;
    if (widget.wide) {
      return SizedBox(
        height: 132,
        child: LayoutBuilder(builder: (context, c) {
          final cardWidth = (c.maxWidth - 2 * pad - 20) / 2;
          return ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: EdgeInsets.symmetric(horizontal: pad),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 20),
            itemBuilder: (_, i) => SizedBox(
              width: cardWidth,
              child: _ContinueCard(item: items[i], wide: true),
            ),
          );
        }),
      );
    }
    return Column(children: [
      SizedBox(
        height: 128,
        child: PageView.builder(
          controller: _pages,
          padEnds: false,
          itemCount: items.length,
          onPageChanged: (i) => setState(() => _page = i),
          // Each page: the card plus the gap before it, so the snapped card
          // lines up with the rest of the page and the next one peeks in.
          itemBuilder: (_, i) => Padding(
            padding: EdgeInsets.only(left: pad, right: i == items.length - 1 ? pad : 0),
            child: _ContinueCard(item: items[i], wide: false),
          ),
        ),
      ),
      if (items.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < items.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page ? 16 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == _page ? Palette.accent : Palette.surfaceHigh,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ),
    ]);
  }
}

/// "Continue" card: poster, title (up to two lines), where you stopped.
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
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('CONTINUE',
                        style: TextStyle(
                            fontSize: wide ? 14 : 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1,
                            color: Palette.accent)),
                    const SizedBox(height: 4),
                    // Flexible: with large system fonts the title gives way
                    // instead of overflowing the fixed-height card.
                    Flexible(
                      child: Text(item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: wide ? 22 : 17, fontWeight: FontWeight.w800, height: 1.2)),
                    ),
                    if (_where(p) case final w?) ...[
                      const SizedBox(height: 4),
                      Text(w,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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

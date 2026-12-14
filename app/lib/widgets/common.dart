import 'package:flutter/material.dart';

import '../api/api.dart';
import '../main.dart';
import '../screens/details_screen.dart';
import '../screens/webview_screen.dart';
import '../theme.dart';
import 'tv_focus.dart';

bool needsBrowser(Object? e) => e is CaptchaError || e is LoginRequiredError;

/// Error box; offers the in-app browser when the site wants a check / login.
class ErrorView extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  final String? verifyUrl;
  const ErrorView({super.key, required this.error, required this.onRetry, this.verifyUrl});

  @override
  Widget build(BuildContext context) {
    final browser = needsBrowser(error);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(browser ? Icons.shield_outlined : Icons.error_outline,
                size: 48, color: Palette.muted),
            const SizedBox(height: 12),
            Text(
              error is LoginRequiredError
                  ? 'This mirror requires you to sign in. Open it in the built-in browser and log in.'
                  : '$error',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Palette.muted),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (browser)
                  FilledButton.icon(
                    icon: const Icon(Icons.open_in_browser),
                    label: const Text('Open in browser'),
                    onPressed: () async {
                      if (await openVerification(context, verifyUrl)) onRetry();
                    },
                  ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                  onPressed: onRetry,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the in-app browser; returns true when a session was imported.
Future<bool> openVerification(BuildContext context, [String? url]) async {
  final res = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (_) => WebViewScreen(url: url ?? app.origin),
  ));
  return res ?? false;
}

void openDetails(BuildContext context, SearchItem item) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => DetailsScreen(item: item)));
}

class Poster extends StatelessWidget {
  final String? url;
  final BoxFit fit;
  final Alignment alignment;
  const Poster({super.key, this.url, this.fit = BoxFit.cover, this.alignment = Alignment.center});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: Palette.surface,
      child: const Center(child: Icon(Icons.movie_outlined, size: 36, color: Palette.muted)),
    );
    if (url == null || url!.isEmpty) return placeholder;
    return Image.network(
      url!,
      fit: fit,
      alignment: alignment,
      headers: {'User-Agent': app.userAgent},
      errorBuilder: (_, __, ___) => placeholder,
      frameBuilder: (_, child, frame, sync) => AnimatedOpacity(
        opacity: sync || frame != null ? 1 : 0,
        duration: const Duration(milliseconds: 250),
        child: child,
      ),
    );
  }
}

/// Poster tile (2:3), title underneath. Focusable with the TV remote:
/// grows and gets a white ring while focused (or hovered with a mouse).
class PosterCard extends StatefulWidget {
  final SearchItem item;
  final double? width;
  final bool showTitle;
  final bool autofocus;
  const PosterCard(
      {super.key, required this.item, this.width, this.showTitle = true, this.autofocus = false});

  @override
  State<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends State<PosterCard> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    return SizedBox(
      width: widget.width,
      child: InkWell(
        autofocus: widget.autofocus,
        focusColor: Colors.transparent,
        hoverColor: Colors.transparent,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        onHover: (h) => setState(() => _hover = h),
        onFocusChange: (f) => setState(() => _focus = f),
        onTap: () => openDetails(context, item),
        child: ValueListenableBuilder<bool>(
          valueListenable: keyNavigation,
          builder: (context, keys, _) {
            final focused = _focus && keys;
            final lifted = focused || _hover;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: AnimatedScale(
                    scale: lifted ? 1.06 : 1,
                    duration: const Duration(milliseconds: 150),
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        border: focused ? Border.all(color: Colors.white, width: 3) : null,
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Poster(url: item.image),
                            if (item.category != null)
                              Positioned(
                                left: 0,
                                top: 0,
                                child: Container(
                                  color: Palette.red,
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                  child: Text(item.category!.label.toUpperCase(),
                                      style: const TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          letterSpacing: 0.5)),
                                ),
                              ),
                            if (item.image == null)
                              Align(
                                alignment: Alignment.bottomCenter,
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Text(item.title,
                                      textAlign: TextAlign.center,
                                      maxLines: 3,
                                      style: const TextStyle(fontWeight: FontWeight.bold)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.showTitle) ...[
                  const SizedBox(height: 6),
                  Text(item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12,
                          color: Palette.text,
                          fontWeight: focused ? FontWeight.bold : FontWeight.normal)),
                  if (item.info != null && item.info!.isNotEmpty)
                    Text(item.info!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: Palette.muted)),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Netflix-style row: title + horizontally scrolling posters.
class PosterRow extends StatelessWidget {
  final String title;
  final List<SearchItem> items;
  final VoidCallback? onSeeAll;
  const PosterRow({super.key, required this.title, required this.items, this.onSeeAll});

  static const cardWidth = 122.0;
  static const rowHeight = 234.0;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 12, 10, 2),
          child: FocusRing(
            child: InkWell(
              onTap: onSeeAll,
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(title,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  if (onSeeAll != null) ...[
                    const SizedBox(width: 6),
                    const Icon(Icons.chevron_right, color: Palette.muted),
                  ],
                ]),
              ),
            ),
          ),
        ),
        SizedBox(
          height: rowHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) => PosterCard(item: items[i], width: cardWidth),
          ),
        ),
      ],
    );
  }
}

/// Placeholder row while loading.
class PosterRowSkeleton extends StatelessWidget {
  final String title;
  const PosterRowSkeleton({super.key, required this.title});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
          child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        ),
        SizedBox(
          height: PosterRow.rowHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: 8,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, __) => Container(
              width: PosterRow.cardWidth,
              margin: const EdgeInsets.only(top: 6, bottom: 40),
              decoration: BoxDecoration(
                color: Palette.surface,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

const posterGridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
  maxCrossAxisExtent: 150,
  childAspectRatio: 0.52,
  crossAxisSpacing: 10,
  mainAxisSpacing: 14,
);

/// Infinite-scroll grid over a paged loader.
class PagedGrid extends StatefulWidget {
  final Future<List<SearchItem>> Function(int page) loader;
  final String? verifyUrl;
  const PagedGrid({super.key, required this.loader, this.verifyUrl});

  @override
  State<PagedGrid> createState() => _PagedGridState();
}

class _PagedGridState extends State<PagedGrid> with AutomaticKeepAliveClientMixin {
  final items = <SearchItem>[];
  int page = 0;
  bool loading = false;
  bool done = false;
  Object? error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _more();
  }

  Future<void> _more() async {
    if (loading || done) return;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final next = await widget.loader(page + 1);
      page++;
      final seen = items.map((e) => e.url).toSet();
      final fresh = next.where((e) => !seen.contains(e.url)).toList();
      items.addAll(fresh);
      if (fresh.isEmpty) done = true;
    } catch (e) {
      error = e;
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _reset() async {
    setState(() {
      items.clear();
      page = 0;
      done = false;
    });
    await _more();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (items.isEmpty && error != null) {
      return ErrorView(error: error!, onRetry: _reset, verifyUrl: widget.verifyUrl);
    }
    if (items.isEmpty && loading) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty && done) {
      return const Center(child: Text('Nothing found', style: TextStyle(color: Palette.muted)));
    }
    return RefreshIndicator(
      onRefresh: _reset,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 600) _more();
          return false;
        },
        child: GridView.builder(
          padding: const EdgeInsets.all(16),
          gridDelegate: posterGridDelegate,
          itemCount: items.length + (done ? 0 : 1),
          itemBuilder: (context, i) {
            if (i >= items.length) {
              return Center(
                child: error != null
                    ? IconButton(icon: const Icon(Icons.refresh), onPressed: _more)
                    : const CircularProgressIndicator(),
              );
            }
            return PosterCard(item: items[i]);
          },
        ),
      ),
    );
  }
}

/// Full-page grid for "See all".
class CategoryScreen extends StatelessWidget {
  final String title;
  final String path;
  const CategoryScreen({super.key, required this.title, required this.path});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold))),
      body: PagedGrid(
        loader: (page) => app.session.browse(path, page),
        verifyUrl: '${app.origin}$path',
      ),
    );
  }
}

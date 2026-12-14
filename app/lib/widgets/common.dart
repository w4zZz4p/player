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
  /// A blurred-in background: no placeholder icon when there is no picture.
  final bool backdrop;
  const Poster({
    super.key,
    this.url,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.backdrop = false,
  });

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: Palette.surface,
      child: backdrop
          ? null
          : const Center(child: Icon(Icons.movie_outlined, size: 36, color: Palette.muted)),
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

/// Rounded pill used for tabs, category and season pickers. Light when selected.
class PillChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool large;
  final bool autofocus;
  const PillChip({
    super.key,
    required this.label,
    required this.selected,
    this.onTap,
    this.large = false,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    final h = large ? 52.0 : 40.0;
    return Material(
      color: selected ? Palette.text : Colors.transparent,
      shape: StadiumBorder(
          side: selected ? BorderSide.none : const BorderSide(color: Palette.line, width: 1.5)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        autofocus: autofocus,
        onTap: onTap,
        focusColor: Colors.white24,
        child: _FocusOutline(
          child: Container(
            height: h,
            padding: EdgeInsets.symmetric(horizontal: large ? 22 : 16),
            child: Center(
              widthFactor: 1,
              child: Text(label,
                style: TextStyle(
                    fontSize: large ? 19 : 14,
                    fontWeight: FontWeight.w700,
                    color: selected ? Palette.bg : Palette.text)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws a light ring while the enclosing InkWell has remote / keyboard focus.
class _FocusOutline extends StatelessWidget {
  final Widget child;
  const _FocusOutline({required this.child});

  @override
  Widget build(BuildContext context) {
    final focused = Focus.of(context).hasPrimaryFocus;
    return ValueListenableBuilder<bool>(
      valueListenable: keyNavigation,
      builder: (context, keys, _) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(
          shape: StadiumBorder(
              side: focused && keys
                  ? const BorderSide(color: Palette.accent, width: 3)
                  : BorderSide.none),
        ),
        child: child,
      ),
    );
  }
}

/// Poster (2:3) with the full title underneath: titles wrap, never "…".
/// With the remote it gets an amber ring and an amber title.
class PosterCard extends StatefulWidget {
  final SearchItem item;
  final bool autofocus;
  const PosterCard({super.key, required this.item, this.autofocus = false});

  @override
  State<PosterCard> createState() => _PosterCardState();
}

class _PosterCardState extends State<PosterCard> {
  bool _hover = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final wide = MediaQuery.sizeOf(context).width >= kWideLayout;
    return InkWell(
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
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedScale(
                scale: focused || _hover ? 1.04 : 1,
                duration: const Duration(milliseconds: 150),
                child: AspectRatio(
                  aspectRatio: 2 / 3,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: focused ? Border.all(color: Palette.accent, width: 4) : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Poster(url: item.image),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(item.title,
                  style: TextStyle(
                      fontSize: wide ? 17 : 14,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: focused ? Palette.accent : Palette.text)),
              if (_meta(item) case final meta?)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(meta,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: wide ? 14 : 12, color: Palette.muted)),
                ),
            ],
          );
        },
      ),
    );
  }

  static String? _meta(SearchItem i) {
    final parts = [
      if (i.info != null && i.info!.isNotEmpty) i.info! else if (i.year != null) i.year!,
      if (i.rating != null && !(i.info ?? '').contains('★')) '★ ${i.rating!.toStringAsFixed(1)}',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// Window width from which screens use the TV / tablet layout.
const kWideLayout = 840.0;

/// Grid geometry shared by the home page and search results.
({int columns, double gap, double pad}) gridMetrics(double width) {
  final wide = width >= kWideLayout;
  final pad = wide ? 48.0 : 16.0;
  final gap = wide ? 20.0 : 12.0;
  final cols = ((width - 2 * pad + gap) / ((wide ? 150 : 104) + gap)).floor();
  return (columns: cols.clamp(3, 9), gap: gap, pad: pad);
}

/// Infinite-scroll poster grid over a paged loader. Rows are laid out one by
/// one, so a row grows to fit its longest title. [header] scrolls with it.
class PagedGrid extends StatefulWidget {
  final Future<List<SearchItem>> Function(int page) loader;
  final String? verifyUrl;
  final List<Widget> header;
  final Future<void> Function()? onRefresh;
  const PagedGrid({
    super.key,
    required this.loader,
    this.verifyUrl,
    this.header = const [],
    this.onRefresh,
  });

  @override
  State<PagedGrid> createState() => _PagedGridState();
}

class _PagedGridState extends State<PagedGrid> {
  final items = <SearchItem>[];
  int page = 0;
  bool loading = false;
  bool done = false;
  Object? error;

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
    await Future.wait([_more(), if (widget.onRefresh != null) widget.onRefresh!()]);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final m = gridMetrics(c.maxWidth);
      final rows = (items.length + m.columns - 1) ~/ m.columns;
      Widget? status;
      if (items.isEmpty && error != null) {
        status = ErrorView(error: error!, onRetry: _reset, verifyUrl: widget.verifyUrl);
      } else if (items.isEmpty && loading) {
        status = const Padding(
            padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()));
      } else if (items.isEmpty && done) {
        status = const Padding(
          padding: EdgeInsets.all(48),
          child: Center(child: Text('Nothing here', style: TextStyle(color: Palette.muted))),
        );
      }
      final h = widget.header.length;
      return RefreshIndicator(
        onRefresh: _reset,
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (n.metrics.pixels > n.metrics.maxScrollExtent - 800) _more();
            return false;
          },
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: h + (status != null ? 1 : rows + (done ? 0 : 1)),
            itemBuilder: (context, i) {
              if (i < h) return widget.header[i];
              if (status != null) return status;
              final r = i - h;
              if (r >= rows) {
                // Footer: spinner while the next page loads, retry on error.
                if (!loading && error == null) WidgetsBinding.instance.addPostFrameCallback((_) => _more());
                return Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: error != null
                        ? OutlinedButton.icon(
                            icon: const Icon(Icons.refresh),
                            label: const Text('Retry'),
                            onPressed: _more)
                        : const CircularProgressIndicator(),
                  ),
                );
              }
              return Padding(
                padding: EdgeInsets.fromLTRB(m.pad, r == 0 ? 0 : m.gap + 4, m.pad, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var col = 0; col < m.columns; col++) ...[
                      if (col > 0) SizedBox(width: m.gap),
                      Expanded(
                        child: r * m.columns + col < items.length
                            ? PosterCard(item: items[r * m.columns + col])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      );
    });
  }
}

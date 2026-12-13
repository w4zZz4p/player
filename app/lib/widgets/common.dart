import 'package:flutter/material.dart';

import '../api/api.dart';
import '../main.dart';
import '../screens/details_screen.dart';
import '../screens/webview_screen.dart';

/// Error box; offers the in-app browser when the site wants a check / login.
class ErrorView extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  final String? verifyUrl;
  const ErrorView({super.key, required this.error, required this.onRetry, this.verifyUrl});

  @override
  Widget build(BuildContext context) {
    final needsBrowser = error is CaptchaError || error is LoginRequiredError;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(needsBrowser ? Icons.shield_outlined : Icons.error_outline, size: 48),
            const SizedBox(height: 12),
            Text(
              error is LoginRequiredError
                  ? 'This mirror requires you to sign in. Open it in the built-in browser and log in.'
                  : '$error',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              alignment: WrapAlignment.center,
              children: [
                if (needsBrowser)
                  FilledButton.icon(
                    icon: const Icon(Icons.open_in_browser),
                    label: const Text('Open in browser'),
                    onPressed: () async {
                      final ok = await openVerification(context, verifyUrl);
                      if (ok) onRetry();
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

class PosterCard extends StatelessWidget {
  final SearchItem item;
  const PosterCard({super.key, required this.item});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => openDetails(context, item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Poster(url: item.image),
                  if (item.category != null)
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(item.category!.label,
                            style: const TextStyle(fontSize: 11, color: Colors.white)),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(item.title,
              maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
          if (item.info != null)
            Text(item.info!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor)),
        ],
      ),
    );
  }
}

class Poster extends StatelessWidget {
  final String? url;
  const Poster({super.key, this.url});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Icon(Icons.movie_outlined, size: 40),
    );
    if (url == null || url!.isEmpty) return placeholder;
    return Image.network(
      url!,
      fit: BoxFit.cover,
      headers: {'User-Agent': app.userAgent},
      errorBuilder: (_, __, ___) => placeholder,
    );
  }
}

void openDetails(BuildContext context, SearchItem item) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => DetailsScreen(item: item)));
}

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
    if (items.isEmpty && done) return const Center(child: Text('Nothing found'));
    return RefreshIndicator(
      onRefresh: _reset,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 600) _more();
          return false;
        },
        child: GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 160,
            childAspectRatio: 0.52,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
          ),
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

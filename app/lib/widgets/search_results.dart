import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../main.dart';
import '../theme.dart';
import 'common.dart';
import 'tv_focus.dart';

/// Results for the home screen's search field. While typing, live
/// suggestions come from `fast_search`; once [submitted] is set it shows the
/// paged `advanced_search` grid, falling back to the suggestions when the
/// search page is protected.
class SearchResults extends StatefulWidget {
  final String query;
  final String? submitted;
  const SearchResults({super.key, required this.query, this.submitted});

  @override
  State<SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends State<SearchResults> {
  Timer? _debounce;
  List<SearchItem> _suggestions = [];
  bool _loading = false;
  Object? _error;
  int _req = 0;
  bool _lazyThumbs = false;

  @override
  void initState() {
    super.initState();
    _onQuery(widget.query);
  }

  @override
  void didUpdateWidget(SearchResults old) {
    super.didUpdateWidget(old);
    if (old.query.trim() != widget.query.trim()) _onQuery(widget.query);
    if (widget.submitted != null) _debounce?.cancel();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onQuery(String q) {
    _debounce?.cancel();
    if (q.trim().length < 2) {
      _req++;
      _suggestions = [];
      _error = null;
      _loading = false;
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _fast(q.trim()));
  }

  Future<void> _fast(String q) async {
    final id = ++_req;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await app.session.fastSearch(q);
      if (id == _req) {
        _suggestions = r;
        _lazyThumbs = false;
        _addPosters(q, id);
      }
    } catch (e) {
      if (id == _req) _error = e;
    }
    if (mounted && id == _req) setState(() => _loading = false);
  }

  /// Quick search has no pictures: take them (and years) from the full search
  /// page. If that page is blocked, each row loads its title's poster instead.
  Future<void> _addPosters(String q, int id) async {
    try {
      final full = await app.session.searchPage(q, 1);
      if (!mounted || id != _req) return;
      final byPath = {for (final f in full) Uri.parse(f.url).path: f};
      setState(() {
        _suggestions = [
          for (final s in _suggestions)
            switch (byPath[Uri.parse(s.url).path]) {
              final f? => s.copyWith(image: f.image, info: s.year == null ? f.info : null),
              null => s,
            },
        ];
        _lazyThumbs = _suggestions.any((s) => s.image == null);
      });
    } catch (_) {
      if (mounted && id == _req) setState(() => _lazyThumbs = true);
    }
  }

  /// Advanced search; if the HTML search page is blocked, keep the ajax
  /// suggestions so search still works without verification.
  Future<List<SearchItem>> _advanced(String q, int page) async {
    try {
      return await app.session.searchPage(q, page);
    } on RezkaException {
      if (page == 1) {
        final fast = await app.session.fastSearch(q);
        if (fast.isNotEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Full search needs a browser check – showing quick results.'),
              ),
            );
          }
          return fast;
        }
      }
      rethrow;
    }
  }

  /// "films" / "series" … from the url path.
  static String _kind(String url) {
    final segs = Uri.parse(url).pathSegments;
    return segs.isEmpty ? '' : segs.first;
  }

  @override
  Widget build(BuildContext context) {
    final submitted = widget.submitted;
    if (submitted != null) {
      return PagedGrid(
        key: ValueKey(submitted),
        loader: (page) => _advanced(submitted, page),
        verifyUrl:
            '${app.origin}/search/?do=search&subaction=search&q=${Uri.encodeQueryComponent(submitted)}',
      );
    }
    return Column(
      children: [
        SizedBox(height: 2, child: _loading ? const LinearProgressIndicator(minHeight: 2) : null),
        Expanded(
          child: _error != null
              ? ErrorView(error: _error!, onRetry: () => _fast(widget.query.trim()))
              : ListView.separated(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  itemCount: _suggestions.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: Palette.surface),
                  itemBuilder: (context, i) {
                    final s = _suggestions[i];
                    final sub = [if (s.year != null) s.year!, _kind(s.url)].join(' · ');
                    return FocusRing(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                        leading: SizedBox(
                          width: 40,
                          height: 58,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: s.image != null || !_lazyThumbs
                                ? Poster(url: s.image)
                                : FutureBuilder<String?>(
                                    future: app.session.thumbnailFor(s.url),
                                    builder: (_, snap) => Poster(url: snap.data),
                                  ),
                          ),
                        ),
                        title: Text(s.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(sub),
                        subtitleTextStyle: const TextStyle(color: Palette.muted, fontSize: 12),
                        trailing: s.rating != null
                            ? Text(
                                '★ ${s.rating!.toStringAsFixed(1)}',
                                style: const TextStyle(
                                  color: Palette.accent,
                                  fontWeight: FontWeight.bold,
                                ),
                              )
                            : null,
                        onTap: () => openDetails(context, s),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

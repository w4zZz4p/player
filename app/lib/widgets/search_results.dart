import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../main.dart';
import 'common.dart';

/// Results for the home screen's search field, as the same poster grid as the
/// category pages. The search runs once typing pauses, or at once on
/// [submitted]. When the full search page is protected, the quick (ajax)
/// suggestions are shown instead, with posters fetched from their pages.
class SearchResults extends StatefulWidget {
  final String query;
  final String? submitted;
  const SearchResults({super.key, required this.query, this.submitted});

  @override
  State<SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends State<SearchResults> {
  Timer? _debounce;
  String? _active;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(SearchResults old) {
    super.didUpdateWidget(old);
    if (old.query.trim() != widget.query.trim() || old.submitted != widget.submitted) _schedule();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _schedule() {
    _debounce?.cancel();
    final q = (widget.submitted ?? widget.query).trim();
    if (widget.submitted != null) {
      _active = q;
    } else if (q.length < 2) {
      _active = null;
    } else if (q != _active) {
      _debounce = Timer(const Duration(milliseconds: 400), () {
        if (mounted) setState(() => _active = q);
      });
    }
  }

  /// Advanced search; if the HTML search page is blocked, fall back to the
  /// ajax suggestions so search still works without verification.
  Future<List<SearchItem>> _load(String q, int page) async {
    try {
      return await app.session.searchPage(q, page);
    } on RezkaException {
      if (page != 1) rethrow;
      final fast = await app.session.fastSearch(q);
      if (fast.isEmpty) rethrow;
      // Quick results have no pictures: take each from its title's page.
      final thumbs = await Future.wait(fast.map((s) => app.session.thumbnailFor(s.url)));
      return [for (final (i, s) in fast.indexed) s.copyWith(image: thumbs[i])];
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _active;
    if (q == null) return const SizedBox.expand();
    return PagedGrid(
      key: ValueKey(q),
      loader: (page) => _load(q, page),
      verifyUrl:
          '${app.origin}/search/?do=search&subaction=search&q=${Uri.encodeQueryComponent(q)}',
      header: const [SizedBox(height: 8)],
    );
  }
}

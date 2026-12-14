import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/tv_focus.dart';

/// Live suggestions via `fast_search`; submit runs `advanced_search` (paged),
/// falling back to the suggestions when the search page is protected.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctl = TextEditingController();
  Timer? _debounce;
  List<SearchItem> _suggestions = [];
  bool _loading = false;
  Object? _error;
  String? _submitted;
  int _req = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    setState(() => _submitted = null);
    if (q.trim().length < 2) {
      setState(() => _suggestions = []);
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
      if (id == _req) _suggestions = r;
    } catch (e) {
      if (id == _req) _error = e;
    }
    if (mounted && id == _req) setState(() => _loading = false);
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
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Full search needs a browser check – showing quick results.'),
            ));
          }
          return fast;
        }
      }
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _ctl,
          autofocus: true,
          textInputAction: TextInputAction.search,
          style: const TextStyle(fontSize: 16),
          decoration: const InputDecoration(
            hintText: 'Search films, series, anime…',
            prefixIcon: Icon(Icons.search, color: Palette.muted),
            isDense: true,
            contentPadding: EdgeInsets.symmetric(vertical: 10),
            border: OutlineInputBorder(
                borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(4))),
            focusedBorder: OutlineInputBorder(
                borderSide: BorderSide(color: Colors.white, width: 2),
                borderRadius: BorderRadius.all(Radius.circular(4))),
          ),
          onChanged: _onChanged,
          onSubmitted: (q) {
            if (q.trim().isEmpty) return;
            _debounce?.cancel();
            setState(() => _submitted = q.trim());
          },
        ),
        actions: [
          if (_ctl.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear),
              onPressed: () {
                _ctl.clear();
                _onChanged('');
              },
            ),
        ],
        // Always present: adding/removing an AppBar bottom rebuilds the title,
        // which recreated the TextField (flicker, lost focus) on every search.
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: _loading
              ? const LinearProgressIndicator(minHeight: 2)
              : const SizedBox(height: 2),
        ),
      ),
      body: _submitted != null
          ? PagedGrid(
              key: ValueKey(_submitted),
              loader: (page) => _advanced(_submitted!, page),
              verifyUrl: '${app.origin}/search/?do=search&subaction=search&q=${Uri.encodeQueryComponent(_submitted!)}',
            )
          : _error != null
              ? ErrorView(error: _error!, onRetry: () => _fast(_ctl.text.trim()))
              : ListView.separated(
                  itemCount: _suggestions.length,
                  separatorBuilder: (_, __) => const Divider(height: 1, color: Palette.surface),
                  itemBuilder: (context, i) {
                    final s = _suggestions[i];
                    return FocusRing(
                      child: ListTile(
                      leading: const Icon(Icons.play_circle_outline, color: Palette.muted),
                      title: Text(s.title),
                      subtitle: Text(Uri.parse(s.url).path.split('/').skip(1).first),
                      subtitleTextStyle: const TextStyle(color: Palette.muted, fontSize: 12),
                      trailing: s.rating != null
                          ? Text('★ ${s.rating!.toStringAsFixed(1)}',
                              style: const TextStyle(
                                  color: Palette.green, fontWeight: FontWeight.bold))
                          : null,
                      onTap: () => openDetails(context, s),
                    ),
                    );
                  },
                ),
    );
  }
}

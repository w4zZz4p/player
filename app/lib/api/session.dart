import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'client.dart';
import 'models.dart';
import 'rezka_api.dart';

/// Port of `HdRezkaSearch` + `HdRezkaSession`, plus category browsing.
class HdRezkaSession {
  final RezkaClient client;
  List<int> translatorsPriority;
  List<int> translatorsNonPriority;

  HdRezkaSession({
    required String origin,
    Map<String, String>? headers,
    Map<String, String>? cookies,
    List<int>? translatorsPriority,
    List<int>? translatorsNonPriority,
  })  : client = RezkaClient(origin: origin, headers: headers, cookies: cookies),
        translatorsPriority = translatorsPriority ?? [...defaultTranslatorsPriority],
        translatorsNonPriority = translatorsNonPriority ?? [...defaultTranslatorsNonPriority];

  String get origin => client.origin;
  Map<String, String> get cookies => client.cookies;

  /// `make_cookies` helper.
  static Map<String, String> makeCookies(String userId, String passwordHash) =>
      {'dle_user_id': userId, 'dle_password': passwordHash};

  bool get isLoggedIn => client.cookies.containsKey('dle_user_id');

  /// POST /ajax/login/ – stores the returned cookies on success.
  Future<bool> login(String email, String password) async {
    final r = await client.post('$origin/ajax/login/', {
      'login_name': email,
      'login_password': password,
    });
    final data = RezkaClient.decodeBody(r);
    final json = _tryJson(data);
    if (json is Map && json['success'] == true) {
      client.cookies.addAll(RezkaClient.parseSetCookie(r.headers['set-cookie']));
      return true;
    }
    throw LoginFailed(json is Map ? '${json['message'] ?? 'Login failed'}' : 'Login failed');
  }

  void logout() {
    client.cookies
      ..clear()
      ..addAll(defaultCookies);
  }

  /// Loads a film/series page (rebased on the session origin).
  Future<HdRezkaApi> get(String url) => HdRezkaApi.load(
        client,
        client.rebase(url),
        translatorsPriority: translatorsPriority,
        translatorsNonPriority: translatorsNonPriority,
      );

  // ---------------------------------------------------------------- search --

  /// `fast_search`: quick suggestions (title, url, rating).
  Future<List<SearchItem>> fastSearch(String query) async {
    final r = await client.post('$origin/engine/ajax/search.php', {'q': query});
    return parseFastSearch(html_parser.parse(RezkaClient.decodeBody(r)));
  }

  /// Items of the `search.php` ajax answer.
  static List<SearchItem> parseFastSearch(Document doc) {
    final out = <SearchItem>[];
    for (final item in doc.querySelectorAll('.b-search__section_list li')) {
      final a = item.querySelector('a');
      final href = a?.attributes['href'];
      if (href == null) continue;
      final title = item.querySelector('span.enty')?.text.trim() ?? a!.text.trim();
      final ratingText = item.querySelector('span.rating')?.text.trim();
      // The rest of the link reads "(Original name, 2026)" or "(2026)".
      var rest = a!.text;
      for (final part in [title, ratingText ?? '']) {
        if (part.isNotEmpty) rest = rest.replaceFirst(part, '');
      }
      rest = rest.trim().replaceAll(RegExp(r'^\(|\)$'), '').trim();
      final years = RegExp(r'\b(19|20)\d{2}\b').allMatches(rest);
      out.add(SearchItem(
        title: title,
        url: href,
        rating: ratingText == null ? null : double.tryParse(ratingText),
        info: rest.isEmpty ? null : rest,
        year: years.isEmpty ? null : years.last.group(0),
      ));
    }
    return out;
  }

  final _thumbs = <String, Future<String?>>{};

  /// Poster of a title, read from its page (cached). Null when unavailable.
  Future<String?> thumbnailFor(String url) => _thumbs.putIfAbsent(url, () async {
        try {
          final r = await client.get(url);
          return client
              .parsePage(RezkaClient.decodeBody(r))
              .querySelector('.b-sidecover img')
              ?.attributes['src'];
        } catch (_) {
          return null;
        }
      });

  /// `advanced_search` page (1-based). Returns an empty list past the end.
  Future<List<SearchItem>> searchPage(String query, int page) async {
    final r = await client.get('$origin/search/', params: {
      'do': 'search',
      'subaction': 'search',
      'q': query,
      'page': '$page',
    });
    return parseListing(client.parsePage(RezkaClient.decodeBody(r)));
  }

  /// Browse a listing such as `/new/`, `/films/`, `/series/?filter=popular`.
  Future<List<SearchItem>> browse(String path, int page) async {
    final uri = Uri.parse('$origin$path');
    var p = uri.path.endsWith('/') ? uri.path : '${uri.path}/';
    if (page > 1) p = '${p}page/$page/';
    final r = await client.get(uri.replace(path: p).toString());
    return parseListing(client.parsePage(RezkaClient.decodeBody(r)));
  }

  /// `SearchResult.process_item` over a whole page.
  static List<SearchItem> parseListing(Document doc) {
    final out = <SearchItem>[];
    for (final item in doc.querySelectorAll('.b-content__inline_item')) {
      final link = item.querySelector('.b-content__inline_item-link a');
      final cover = item.querySelector('.b-content__inline_item-cover img');
      final href = link?.attributes['href'] ?? item.attributes['data-url'];
      if (href == null) continue;
      final cat = item.querySelector('.cat');
      RezkaCategory? category;
      if (cat != null) {
        final classes = cat.classes.where((c) => c != 'cat').toList();
        if (classes.isNotEmpty) {
          category = RezkaCategory.fromKey(
              classes.firstWhere((c) => ['films', 'series', 'cartoons', 'animation'].contains(c),
                  orElse: () => classes.first));
        }
      }
      final info = item.querySelector('.b-content__inline_item-link div')?.text.trim();
      out.add(SearchItem(
        title: link?.text.trim() ?? '',
        url: href,
        image: cover?.attributes['src'],
        category: category,
        info: info,
      ));
    }
    return out;
  }

  /// `HdRezkaSearch(query, find_all=True)` – iterate all pages.
  Stream<List<SearchItem>> advancedSearch(String query) async* {
    var page = 1;
    while (true) {
      final items = await searchPage(query, page++);
      if (items.isEmpty) return;
      yield items;
    }
  }

  static dynamic _tryJson(String s) {
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }
}

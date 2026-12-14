import 'dart:async';
import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import 'client.dart';
import 'models.dart';

/// Port of `HdRezkaApi` – one film / series page.
///
/// Create with [HdRezkaApi.load] (or `HdRezkaSession.get`). All page
/// attributes are parsed eagerly; network-bound data (series info, streams)
/// is fetched on demand and cached.
class HdRezkaApi {
  final RezkaClient client;
  final String url;
  final String _body;
  final Document soup;

  List<int> translatorsPriority;
  List<int> translatorsNonPriority;

  HdRezkaApi._(this.client, this.url, this._body, this.soup,
      this.translatorsPriority, this.translatorsNonPriority);

  static Future<HdRezkaApi> load(
    RezkaClient client,
    String url, {
    List<int>? translatorsPriority,
    List<int>? translatorsNonPriority,
  }) async {
    final cleanUrl = '${url.split('.html').first}.html';
    final r = await client.get(cleanUrl);
    final body = RezkaClient.decodeBody(r);
    final soup = client.parsePage(body);
    return HdRezkaApi._(
      client,
      cleanUrl,
      body,
      soup,
      translatorsPriority ?? defaultTranslatorsPriority,
      translatorsNonPriority ?? defaultTranslatorsNonPriority,
    );
  }

  String get origin => client.origin;

  @override
  String toString() => 'HdRezka("$name")';

  // ------------------------------------------------------------ attributes --

  late final int id = () {
    String? v(String sel, String attr) => soup.querySelector(sel)?.attributes[attr];
    final raw = v('#post_id', 'value') ??
        v('#send-video-issue', 'data-id') ??
        v('#user-favorites-holder', 'data-post_id') ??
        url.split('/').last.split('-').first;
    return int.parse(raw);
  }();

  late final List<String> names = (soup.querySelector('.b-post__title')?.text ?? '')
      .split('/')
      .map((s) => s.trim())
      .toList();

  String get name => names.first;

  late final List<String> origNames = () {
    final el = soup.querySelector('.b-post__origtitle');
    if (el == null) return <String>[];
    return el.text.split('/').map((s) => s.trim()).toList();
  }();

  String? get origName => origNames.isEmpty ? null : origNames.last;

  late final String description =
      soup.querySelector('.b-post__description_text')?.text.trim() ?? '';

  late final String? thumbnail =
      soup.querySelector('.b-sidecover img')?.attributes['src'];

  late final String? thumbnailHQ =
      soup.querySelector('.b-sidecover a')?.attributes['href'] ?? thumbnail;

  late final int? releaseYear = () {
    final el = soup.querySelector('.b-content__main .b-post__info a[href*="/year/"]');
    final m = RegExp(r'\d{4}').firstMatch(el?.attributes['href'] ?? '');
    return m == null ? null : int.parse(m.group(0)!);
  }();

  late final RezkaFormat type = () {
    final t = soup.querySelector('meta[property="og:type"]')?.attributes['content'] ?? '';
    if (t == 'video.tv_series') return RezkaFormat.tvSeries;
    if (t == 'video.movie') return RezkaFormat.movie;
    return RezkaFormat(t);
  }();

  late final RezkaCategory category = RezkaCategory.fromKey(
      Uri.parse(url).path.replaceFirst(RegExp(r'^/+'), '').split('/').first);

  late final RezkaRating rating = () {
    final w = soup.querySelector('.b-post__rating');
    if (w == null) return const RezkaRating.empty();
    final value = double.tryParse(w.querySelector('.num')?.text.trim() ?? '');
    final votes = int.tryParse(
        (w.querySelector('.votes')?.text ?? '').replaceAll(RegExp(r'[^0-9]'), ''));
    if (value == null) return const RezkaRating.empty();
    return RezkaRating(value, votes);
  }();

  /// Extra "info table" rows (Год, Страна, Жанр …) – not in the Python lib,
  /// handy for the UI.
  late final List<MapEntry<String, String>> infoTable = () {
    final out = <MapEntry<String, String>>[];
    for (final tr in soup.querySelectorAll('.b-post__info tr')) {
      final tds = tr.querySelectorAll('td');
      if (tds.length < 2) continue;
      final k = tds.first.text.trim().replaceAll(RegExp(r':$'), '');
      final v = tds.last.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (k.isNotEmpty && v.isNotEmpty) out.add(MapEntry(k, v));
    }
    return out;
  }();

  // ----------------------------------------------------------- translators --

  /// translator id -> Translator, in page order.
  late final Map<int, Translator> translators = () {
    final arr = <int, Translator>{};
    final list = soup.querySelector('#translators-list');
    if (list != null) {
      for (final child in list.children) {
        final id = int.tryParse(child.attributes['data-translator_id'] ?? '');
        if (id == null) continue;
        var name = child.text.trim();
        final premium = child.classes.contains('b-prem_translator');
        final lang = child.querySelector('img')?.attributes['title'];
        if (lang != null && !name.contains(lang)) name += ' ($lang)';
        arr[id] = Translator(id, name, premium);
      }
    }
    if (arr.isEmpty) {
      // auto-detect from the inline player init script
      final m = RegExp(r'sof\.tv\.initCDN(?:Series|Movies)Events\(\s*(\d+)\s*,\s*(\d+)')
          .firstMatch(_body);
      if (m != null) {
        final id = int.parse(m.group(2)!);
        String? name;
        for (final tr in soup.querySelectorAll('.b-post__info tr')) {
          if (tr.text.contains('переводе')) {
            name = tr.querySelectorAll('td').last.text.trim();
            break;
          }
        }
        arr[id] = Translator(id, name ?? 'Default', false);
      }
    }
    return arr;
  }();

  Map<String, Translator> get translatorsNames =>
      {for (final t in translators.values) t.name: t};

  /// Port of `sort_translators`: returns the ids ordered by priority.
  List<int> sortTranslators(Iterable<int> ids,
      {List<int>? priority, List<int>? nonPriority}) {
    final prior = <int, int>{};
    final p = priority ?? translatorsPriority;
    for (var i = 0; i < p.length; i++) {
      prior[p[i]] = i + 1;
    }
    final maxIndex = prior.length + 1;
    final np = nonPriority ?? translatorsNonPriority;
    for (var i = 0; i < np.length; i++) {
      prior.putIfAbsent(np[i], () => maxIndex + i + 1);
    }
    final list = ids.toList();
    // stable sort
    final indexed = list.asMap().entries.toList()
      ..sort((a, b) {
        final c = (prior[a.value] ?? maxIndex).compareTo(prior[b.value] ?? maxIndex);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    return indexed.map((e) => e.value).toList();
  }

  /// Best translator id according to priority lists.
  int? get defaultTranslatorId {
    if (translators.isEmpty) return null;
    return sortTranslators(translators.keys).first;
  }

  // ----------------------------------------------------------- other parts --

  late final List<OtherPart> otherParts = () {
    final out = <OtherPart>[];
    for (final i in soup.querySelectorAll('.b-post__partcontent .b-post__partcontent_item')) {
      final title = i.querySelector('.title')?.text.trim() ?? '';
      final current = i.classes.contains('current');
      final u = current ? url : (i.attributes['data-url'] ?? '');
      final year = i.querySelector('.year')?.text.trim();
      out.add(OtherPart(year == null || year.isEmpty ? title : '$title ($year)', u, current));
    }
    return out;
  }();

  // ------------------------------------------------------------- trash code --

  static List<String>? _trashCodes;

  /// Port of `clearTrash`: decodes the obfuscated stream string.
  static String clearTrash(String data) {
    _trashCodes ??= () {
      const trash = ['@', '#', '!', '^', r'$'];
      final out = <String>[];
      for (final n in [2, 3]) {
        void rec(String prefix, int left) {
          if (left == 0) {
            out.add(base64.encode(utf8.encode(prefix)));
            return;
          }
          for (final c in trash) {
            rec(prefix + c, left - 1);
          }
        }

        rec('', n);
      }
      return out;
    }();

    // Some mirrors already return the plain "[360p]https://…" list.
    if (data.startsWith('[')) return data;
    var s = data.replaceAll('#h', '').split('//_//').join();
    for (final code in _trashCodes!) {
      s = s.replaceAll(code, '');
    }
    try {
      return utf8.decode(_lenientB64(s));
    } catch (_) {
      return s;
    }
  }

  /// Behaves like Python's non-validating `base64.b64decode(s + "==")`.
  static List<int> _lenientB64(String s) {
    var clean = s.replaceAll(RegExp(r'[^A-Za-z0-9+/]'), '');
    final rem = clean.length % 4;
    if (rem == 1) clean = clean.substring(0, clean.length - 1);
    if (rem == 2) clean += '==';
    if (rem == 3) clean += '=';
    return base64.decode(clean);
  }

  // ---------------------------------------------------------------- series --

  /// Port of static `getEpisodes`.
  static (Map<int, String>, Map<int, Map<int, String>>) getEpisodes(
      String seasonsHtml, String episodesHtml) {
    final seasons = <int, String>{};
    for (final s in html_parser.parseFragment(seasonsHtml).querySelectorAll('.b-simple_season__item')) {
      final id = int.tryParse(s.attributes['data-tab_id'] ?? '');
      if (id != null) seasons[id] = s.text.trim();
    }
    final episodes = <int, Map<int, String>>{};
    for (final e in html_parser.parseFragment(episodesHtml).querySelectorAll('.b-simple_episode__item')) {
      final s = int.tryParse(e.attributes['data-season_id'] ?? '');
      final ep = int.tryParse(e.attributes['data-episode_id'] ?? '');
      if (s == null || ep == null) continue;
      episodes.putIfAbsent(s, () => {})[ep] = e.text.trim();
    }
    return (seasons, episodes);
  }

  final Map<int, Future<SeriesTranslatorInfo?>> _seriesCache = {};

  /// Seasons/episodes for one translator (single ajax call).
  Future<SeriesTranslatorInfo?> seriesInfoFor(int translatorId) {
    _requireSeries('seriesInfo');
    return _seriesCache.putIfAbsent(translatorId, () async {
      final res = await client.postJson('$origin/ajax/get_cdn_series/', {
        'id': '$id',
        'translator_id': '$translatorId',
        'action': 'get_episodes',
      });
      if (res is Map && res['success'] == true) {
        final (seasons, episodes) = getEpisodes(
            res['seasons'] is String ? res['seasons'] : '',
            res['episodes'] is String ? res['episodes'] : '');
        final tr = translators[translatorId] ?? Translator(translatorId, '$translatorId', false);
        return SeriesTranslatorInfo(tr, seasons, episodes);
      }
      return null;
    }).catchError((Object e) {
      _seriesCache.remove(translatorId);
      throw e;
    });
  }

  /// Port of `seriesInfo`: translator id -> seasons/episodes.
  Future<Map<int, SeriesTranslatorInfo>> get seriesInfo async {
    _requireSeries('seriesInfo');
    final ids = translators.keys.toList();
    final infos = await Future.wait(ids.map(seriesInfoFor));
    return {
      for (var i = 0; i < ids.length; i++)
        if (infos[i] != null) ids[i]: infos[i]!,
    };
  }

  /// Port of `episodesInfo`: all seasons → episodes → available translations.
  Future<List<SeasonInfo>> get episodesInfo async {
    _requireSeries('episodesInfo');
    final out = <SeasonInfo>[];
    for (final info in (await seriesInfo).values) {
      for (final se in info.seasons.entries) {
        final season = out.firstWhere((s) => s.season == se.key, orElse: () {
          final s = SeasonInfo(se.key, se.value);
          out.add(s);
          return s;
        });
        for (final ep in (info.episodes[se.key] ?? const <int, String>{}).entries) {
          final episode = season.episodes.firstWhere((e) => e.episode == ep.key, orElse: () {
            final e = EpisodeInfo(ep.key, ep.value);
            season.episodes.add(e);
            return e;
          });
          episode.translations.add(info.translator);
        }
      }
    }
    return out;
  }

  void _requireSeries(String what) {
    if (!type.isSeries) {
      throw StateError('The `$what` attribute is only available for TVSeries.');
    }
  }

  // ---------------------------------------------------------------- stream --

  static String _stripHtml(String s) => s.replaceAll(RegExp(r'<[^>]*>'), '');

  /// Parses the decoded `url` field into quality → links.
  static void parseStreamUrls(String decoded, RezkaStream stream) {
    for (final part in decoded.split(',')) {
      final open = part.indexOf('[');
      final close = part.indexOf(']', open + 1);
      if (open < 0 || close < 0) continue;
      final quality = _stripHtml(part.substring(open + 1, close)).trim();
      // The app leaves out "Ultra" variants (e.g. "1080p Ultra").
      if (quality.toLowerCase().contains('ultra')) continue;
      final links = part
          .substring(close + 1)
          .split(' or ')
          .map((s) => s.trim())
          .where((x) => x.endsWith('.mp4'));
      for (final l in links) {
        stream.append(quality, l);
      }
    }
  }

  Future<RezkaStream> _makeRequest(Map<String, String> data, int? season, int? episode) async {
    final r = await client.postJson('$origin/ajax/get_cdn_series/', data);
    if (r is Map && r['success'] == true && r['url'] is String && (r['url'] as String).isNotEmpty) {
      final stream = RezkaStream(
        season: season,
        episode: episode,
        name: name,
        translatorId: int.parse(data['translator_id']!),
        subtitles: RezkaStreamSubtitles(r['subtitle'], r['subtitle_lns']),
      );
      parseStreamUrls(clearTrash(r['url']), stream);
      if (stream.videos.isEmpty) throw const FetchFailed();
      return stream;
    }
    if (r is Map && r['message'] is String && (r['message'] as String).isNotEmpty) {
      throw RezkaException(r['message']);
    }
    throw const FetchFailed();
  }

  /// Resolves `translation` (id, numeric string or name) among [available].
  int _resolveTranslator(Object? translation, Map<int, Translator> available,
      List<int>? priority, List<int>? nonPriority) {
    if (translation != null && '$translation'.isNotEmpty) {
      final asInt = translation is int ? translation : int.tryParse('$translation');
      if (asInt != null) {
        if (available.containsKey(asInt)) return asInt;
        throw ArgumentError('Translation with code "$translation" is not defined');
      }
      for (final t in available.values) {
        if (t.name == translation) return t.id;
      }
      throw ArgumentError('Translation "$translation" is not defined');
    }
    if (available.isEmpty) throw const FetchFailed();
    return sortTranslators(available.keys, priority: priority, nonPriority: nonPriority).first;
  }

  /// Port of `getStream`. For series pass [season] and [episode].
  ///
  /// [translation] may be a translator id or name; when omitted the best one is
  /// chosen using the priority lists.
  Future<RezkaStream> getStream({
    int? season,
    int? episode,
    Object? translation,
    List<int>? priority,
    List<int>? nonPriority,
  }) async {
    if (type.isSeries) {
      if (season == null || episode == null) {
        throw ArgumentError('getStream() requires season and episode for series');
      }
      Map<int, Translator> available;
      final directId = translation is int ? translation : int.tryParse('${translation ?? ''}');
      if (directId != null) {
        // Fast path: only fetch episodes of the requested translator.
        final info = await seriesInfoFor(directId);
        if (info == null || !(info.episodes[season]?.containsKey(episode) ?? false)) {
          throw ArgumentError('Episode "$episode" in season "$season" is not found!');
        }
        available = {directId: info.translator};
      } else {
        final seasons = await episodesInfo;
        final s = seasons.where((x) => x.season == season).firstOrNull;
        if (s == null) throw ArgumentError('Season "$season" is not found!');
        final e = s.episodes.where((x) => x.episode == episode).firstOrNull;
        if (e == null) {
          throw ArgumentError('Episode "$episode" in season "$season" is not found!');
        }
        available = {for (final t in e.translations) t.id: t};
      }
      final trId = _resolveTranslator(translation, available, priority, nonPriority);
      return _makeRequest({
        'id': '$id',
        'translator_id': '$trId',
        'season': '$season',
        'episode': '$episode',
        'action': 'get_stream',
      }, season, episode);
    } else if (type.isMovie) {
      final trId = _resolveTranslator(translation, translators, priority, nonPriority);
      return _makeRequest({
        'id': '$id',
        'translator_id': '$trId',
        'action': 'get_movie',
      }, null, null);
    }
    throw StateError('Undefined content type');
  }

  /// Port of `getSeasonStreams`: yields (episode, stream or null on failure).
  Stream<(int, RezkaStream?)> getSeasonStreams(
    int season, {
    Object? translation,
    List<int>? priority,
    List<int>? nonPriority,
    bool ignore = false,
    void Function(int current, int all)? progress,
  }) async* {
    final seasons = await episodesInfo;
    final s = seasons.where((x) => x.season == season).firstOrNull;
    if (s == null) throw ArgumentError('Season "$season" is not found!');

    final byTranslator = <int, List<int>>{};
    final trs = <int, Translator>{};
    for (final e in s.episodes) {
      for (final t in e.translations) {
        trs[t.id] = t;
        byTranslator.putIfAbsent(t.id, () => []).add(e.episode);
      }
    }
    final trId = _resolveTranslator(translation, trs, priority, nonPriority);
    final series = byTranslator[trId]!;
    var done = 0;
    progress?.call(0, series.length);

    for (final ep in series) {
      RezkaStream? stream;
      var attempts = 0;
      while (true) {
        try {
          stream = await getStream(season: season, episode: ep, translation: trId);
          break;
        } catch (_) {
          attempts++;
          if (!ignore && attempts >= 2) break;
          if (ignore && attempts >= 5) break;
          await Future.delayed(const Duration(seconds: 1));
        }
      }
      done++;
      progress?.call(done, series.length);
      yield (ep, stream);
    }
  }
}

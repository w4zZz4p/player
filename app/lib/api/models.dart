// Data types ported from HdRezkaApi/types.py, stream.py and errors.py.

// ---------------------------------------------------------------- errors ---

class RezkaException implements Exception {
  final String message;
  const RezkaException(this.message);
  @override
  String toString() => message;
}

class LoginRequiredError extends RezkaException {
  const LoginRequiredError() : super('Login is required to access this page.');
}

class LoginFailed extends RezkaException {
  const LoginFailed(super.message);
}

class FetchFailed extends RezkaException {
  const FetchFailed() : super('Failed to fetch stream!');
}

class CaptchaError extends RezkaException {
  const CaptchaError()
      : super('The site asks for a browser check. Open it in the built-in browser to continue.');
}

class HttpError extends RezkaException {
  final int code;
  HttpError(this.code, [String reason = '']) : super('$code: $reason');
}

// ---------------------------------------------------------------- defaults --

const defaultCookies = <String, String>{'hdmbbs': '1'};
const defaultHeaders = <String, String>{
  'User-Agent':
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/81.0.4044.138 Safari/537.36',
};

const defaultTranslatorsPriority = <int>[
  56, // Дубляж
  105, // StudioBand
  111, // HDrezka Studio
];
const defaultTranslatorsNonPriority = <int>[
  238, // Оригинал + субтитры
];

// ------------------------------------------------------------------- types --

/// HdRezkaFormat: TVSeries / Movie / anything else.
class RezkaFormat {
  final String name;
  const RezkaFormat(this.name);
  static const tvSeries = RezkaFormat('tv_series');
  static const movie = RezkaFormat('movie');

  bool get isSeries => name == 'tv_series';
  bool get isMovie => name == 'movie';

  @override
  bool operator ==(Object other) =>
      (other is RezkaFormat && other.name == name) || other == name;
  @override
  int get hashCode => name.hashCode;
  @override
  String toString() => 'format.$name';
}

/// HdRezkaCategory: Film / Series / Cartoon / Anime / anything else.
class RezkaCategory {
  final String name;
  const RezkaCategory(this.name);
  static const film = RezkaCategory('film');
  static const series = RezkaCategory('series');
  static const cartoon = RezkaCategory('cartoon');
  static const anime = RezkaCategory('anime');

  /// Maps a url path segment / css class to a category.
  static RezkaCategory fromKey(String key) {
    switch (key) {
      case 'films':
        return film;
      case 'series':
        return series;
      case 'cartoons':
        return cartoon;
      case 'animation':
        return anime;
    }
    return RezkaCategory(key);
  }

  String get label {
    switch (name) {
      case 'film':
        return 'Film';
      case 'series':
        return 'Series';
      case 'cartoon':
        return 'Cartoon';
      case 'anime':
        return 'Anime';
    }
    return name;
  }

  @override
  bool operator ==(Object other) =>
      (other is RezkaCategory && other.name == name) || other == name;
  @override
  int get hashCode => name.hashCode;
  @override
  String toString() => 'category.$name';
}

class RezkaRating implements Comparable<RezkaRating> {
  final double? value;
  final int? votes;
  const RezkaRating(this.value, this.votes);
  const RezkaRating.empty()
      : value = null,
        votes = null;

  bool get isEmpty => value == null;

  @override
  int compareTo(RezkaRating other) => (value ?? -1).compareTo(other.value ?? -1);

  @override
  String toString() => isEmpty ? 'HdRezkaRating(Empty)' : '$value ($votes)';
}

class Translator {
  final int id;
  final String name;
  final bool premium;
  const Translator(this.id, this.name, this.premium);
  @override
  String toString() => name;
}

class OtherPart {
  final String title;
  final String url;
  final bool current;
  const OtherPart(this.title, this.url, this.current);
}

/// Item of fast search (title/url/rating) or listing / advanced search
/// (title/url/image/category/info).
class SearchItem {
  final String title;
  final String url;
  final double? rating;
  final String? image;
  final RezkaCategory? category;
  final String? info;
  final String? _year;
  const SearchItem({
    required this.title,
    required this.url,
    this.rating,
    this.image,
    this.category,
    this.info,
    String? year,
  }) : _year = year;

  /// Release year: given by quick search, else the first year in [info]
  /// (listings show "2026, Финляндия, Драма").
  String? get year =>
      _year ?? RegExp(r'\b(19|20)\d{2}\b').firstMatch(info ?? '')?.group(0);

  SearchItem copyWith({String? image, String? info}) => SearchItem(
        title: title,
        url: url,
        rating: rating,
        image: image ?? this.image,
        category: category,
        info: info ?? this.info,
        year: _year,
      );

  Map<String, dynamic> toJson() => {
        'title': title,
        'url': url,
        'image': image,
        'category': category?.name,
        'info': info,
      };

  factory SearchItem.fromJson(Map<String, dynamic> j) => SearchItem(
        title: j['title'] ?? '',
        url: j['url'] ?? '',
        image: j['image'],
        category: j['category'] != null ? RezkaCategory(j['category']) : null,
        info: j['info'],
      );
}

/// One translator entry of `seriesInfo`.
class SeriesTranslatorInfo {
  final Translator translator;
  final Map<int, String> seasons;
  final Map<int, Map<int, String>> episodes;
  const SeriesTranslatorInfo(this.translator, this.seasons, this.episodes);
}

/// `episodesInfo` structure.
class SeasonInfo {
  final int season;
  final String seasonText;
  final List<EpisodeInfo> episodes = [];
  SeasonInfo(this.season, this.seasonText);
}

class EpisodeInfo {
  final int episode;
  final String episodeText;
  final List<Translator> translations = [];
  EpisodeInfo(this.episode, this.episodeText);
}

// ------------------------------------------------------------------ stream --

class RezkaSubtitle {
  final String code;
  final String title;
  final String link;
  const RezkaSubtitle(this.code, this.title, this.link);
}

class RezkaStreamSubtitles {
  /// code -> subtitle, insertion-ordered.
  final Map<String, RezkaSubtitle> subtitles = {};

  RezkaStreamSubtitles(dynamic data, dynamic codes) {
    if (data is String && data.isNotEmpty) {
      for (final part in data.split(',')) {
        final open = part.indexOf('[');
        final close = part.indexOf(']');
        if (open < 0 || close < 0) continue;
        final lang = part.substring(open + 1, close);
        final link = part.substring(close + 1);
        final code = (codes is Map ? codes[lang]?.toString() : null) ?? lang;
        subtitles[code] = RezkaSubtitle(code, lang, link);
      }
    }
  }

  List<String> get keys => subtitles.keys.toList();
  bool get isEmpty => subtitles.isEmpty;

  /// Lookup by code, title or index (like `subtitles(id)` in Python).
  String? call([Object? id]) {
    if (subtitles.isEmpty || id == null) return null;
    if (subtitles.containsKey(id)) return subtitles[id]!.link;
    for (final s in subtitles.values) {
      if (s.title == id) return s.link;
    }
    final idx = id is int ? id : int.tryParse('$id');
    if (idx != null && idx >= 0 && idx < subtitles.length) {
      return subtitles.values.elementAt(idx).link;
    }
    throw ArgumentError('Subtitles "$id" is not defined');
  }

  @override
  String toString() => keys.toString();
}

class RezkaStream {
  final int? season;
  final int? episode;
  final String name;
  final int translatorId;
  final RezkaStreamSubtitles subtitles;

  /// quality -> links, insertion-ordered (low to high as served).
  final Map<String, List<String>> videos = {};

  RezkaStream({
    required this.season,
    required this.episode,
    required this.name,
    required this.translatorId,
    required this.subtitles,
  });

  void append(String resolution, String link) =>
      videos.putIfAbsent(resolution, () => []).add(link);

  /// `stream('720p')` – first quality whose name contains [resolution].
  List<String> call(Object resolution) {
    for (final k in videos.keys) {
      if (k.contains('$resolution')) return videos[k]!;
    }
    throw ArgumentError('Resolution "$resolution" is not defined');
  }

  List<String> get qualities => videos.keys.toList();

  @override
  String toString() => '<HdRezkaStream> : $qualities'
      '${subtitles.isEmpty ? '' : ', subtitles=$subtitles'}';
}

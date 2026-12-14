import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'native.dart';

import 'api/api.dart';

const kDefaultOrigin = 'https://hdrezka.ag';

/// What the user last watched for a title.
class WatchProgress {
  final int? translatorId;
  final int? season;
  final int? episode;
  final int positionMs;
  const WatchProgress({this.translatorId, this.season, this.episode, this.positionMs = 0});

  Map<String, dynamic> toJson() =>
      {'t': translatorId, 's': season, 'e': episode, 'p': positionMs};
  factory WatchProgress.fromJson(Map<String, dynamic> j) => WatchProgress(
        translatorId: j['t'],
        season: j['s'],
        episode: j['e'],
        positionMs: j['p'] ?? 0,
      );
}

/// App-wide state: the HdRezka session, persisted settings, history.
class AppState extends ChangeNotifier {
  late Prefs _prefs;
  late HdRezkaSession session;

  List<SearchItem> history = [];
  Map<String, WatchProgress> progress = {};

  Future<void> init() async {
    _prefs = await Prefs.getInstance();
    _buildSession();
    history = (_decodeList(_prefs.getString('history')))
        .map((e) => SearchItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final p = _prefs.getString('progress');
    if (p != null) {
      try {
        progress = (jsonDecode(p) as Map).map(
            (k, v) => MapEntry('$k', WatchProgress.fromJson(Map<String, dynamic>.from(v))));
      } catch (_) {}
    }
  }

  static List _decodeList(String? s) {
    if (s == null) return [];
    try {
      return jsonDecode(s) as List;
    } catch (_) {
      return [];
    }
  }

  void _buildSession() {
    final cookies = <String, String>{};
    final c = _prefs.getString('cookies');
    if (c != null) {
      try {
        cookies.addAll(Map<String, String>.from(jsonDecode(c)));
      } catch (_) {}
    }
    final ua = _prefs.getString('ua');
    session = HdRezkaSession(
      origin: origin,
      cookies: cookies,
      headers: ua == null || ua.isEmpty ? null : {'User-Agent': ua},
      translatorsPriority: _intList('priority') ?? [...defaultTranslatorsPriority],
      translatorsNonPriority: _intList('nonPriority') ?? [...defaultTranslatorsNonPriority],
    );
  }

  List<int>? _intList(String key) {
    final s = _prefs.getString(key);
    if (s == null) return null;
    return s
        .split(RegExp(r'[,\s]+'))
        .where((x) => x.isNotEmpty)
        .map(int.tryParse)
        .whereType<int>()
        .toList();
  }

  // ---------------------------------------------------------------- settings

  String get origin => _prefs.getString('origin') ?? kDefaultOrigin;
  String get userAgent => session.client.headers['User-Agent'] ?? '';
  String get priorityText => session.translatorsPriority.join(', ');
  String get nonPriorityText => session.translatorsNonPriority.join(', ');

  Future<void> setOrigin(String value) async {
    await _prefs.setString('origin', RezkaClient.normalizeOrigin(value));
    _buildSession();
    notifyListeners();
  }

  /// Preferred quality, e.g. "1080p"; null = highest available.
  /// Flutter draws through a TextureView instead of its own SurfaceView
  /// (read natively at startup; see MainActivity.getRenderMode).
  /// Check GitHub for a newer build when the app starts (on by default).
  bool get autoUpdateCheck => _prefs.getString('autoUpdateCheck') != 'off';

  Future<void> setAutoUpdateCheck(bool on) async {
    if (on) {
      await _prefs.remove('autoUpdateCheck');
    } else {
      await _prefs.setString('autoUpdateCheck', 'off');
    }
    notifyListeners();
  }

  /// Release sha the user chose to skip in the startup prompt.
  String? get skippedUpdate => _prefs.getString('skippedUpdate');
  Future<void> setSkippedUpdate(String sha) => _prefs.setString('skippedUpdate', sha);

  bool get textureRendering => _prefs.getString('renderMode') == 'texture';

  Future<void> setTextureRendering(bool on) async {
    if (on) {
      await _prefs.setString('renderMode', 'texture');
    } else {
      await _prefs.remove('renderMode');
    }
    notifyListeners();
  }

  String? get preferredQuality => _prefs.getString('quality');
  Future<void> setPreferredQuality(String? q) async {
    if (q == null) {
      await _prefs.remove('quality');
    } else {
      await _prefs.setString('quality', q);
    }
    notifyListeners();
  }

  static int _qualityRank(String q) =>
      int.tryParse(RegExp(r'\d+').firstMatch(q)?.group(0) ?? '') ?? 0;

  /// Picks the preferred quality, or the best one not above it.
  String pickQuality(List<String> qualities) {
    if (qualities.isEmpty) return '';
    final pref = preferredQuality;
    if (pref != null) {
      if (qualities.contains(pref)) return pref;
      final limit = _qualityRank(pref);
      final below = qualities.where((q) => _qualityRank(q) <= limit).toList()
        ..sort((a, b) => _qualityRank(a).compareTo(_qualityRank(b)));
      if (below.isNotEmpty) return below.last;
    }
    return qualities.last;
  }

  Future<void> setPriorities(String priority, String nonPriority) async {
    await _prefs.setString('priority', priority);
    await _prefs.setString('nonPriority', nonPriority);
    _buildSession();
    notifyListeners();
  }

  Future<void> _saveCookies() =>
      _prefs.setString('cookies', jsonEncode(session.client.cookies));

  /// Imports cookies + UA obtained from the in-app browser; switches the
  /// origin to the mirror the browser ended up on.
  Future<void> importBrowserSession({
    required String finalUrl,
    required String cookieHeader,
    required String userAgent,
  }) async {
    final newOrigin = RezkaClient.normalizeOrigin(finalUrl);
    final cookies = <String, String>{...defaultCookies};
    for (final part in cookieHeader.split(';')) {
      final eq = part.indexOf('=');
      if (eq <= 0) continue;
      cookies[part.substring(0, eq).trim()] = part.substring(eq + 1).trim();
    }
    await _prefs.setString('origin', newOrigin);
    await _prefs.setString('cookies', jsonEncode(cookies));
    if (userAgent.isNotEmpty) await _prefs.setString('ua', userAgent);
    _buildSession();
    notifyListeners();
  }

  Future<void> login(String email, String password) async {
    await session.login(email, password);
    await _saveCookies();
    notifyListeners();
  }

  Future<void> setManualCookies(String userId, String passwordHash) async {
    session.client.cookies.addAll(HdRezkaSession.makeCookies(userId, passwordHash));
    await _saveCookies();
    notifyListeners();
  }

  Future<void> logout() async {
    session.logout();
    await _prefs.remove('cookies');
    await _prefs.remove('ua');
    _buildSession();
    notifyListeners();
  }

  // ----------------------------------------------------------------- history

  String _key(String url) => Uri.parse(url).path;

  Future<void> addHistory(SearchItem item) async {
    history.removeWhere((h) => _key(h.url) == _key(item.url));
    history.insert(0, item);
    if (history.length > 60) history = history.sublist(0, 60);
    await _prefs.setString('history', jsonEncode(history.map((e) => e.toJson()).toList()));
    notifyListeners();
  }

  Future<void> clearHistory() async {
    history = [];
    await _prefs.remove('history');
    notifyListeners();
  }

  WatchProgress? progressFor(String url) => progress[_key(url)];

  Future<void> saveProgress(String url, WatchProgress p) async {
    progress[_key(url)] = p;
    await _prefs.setString(
        'progress', jsonEncode(progress.map((k, v) => MapEntry(k, v.toJson()))));
  }
}

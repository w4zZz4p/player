import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';

import 'api/api.dart';
import 'app_state.dart';
import 'main.dart';
import 'native.dart';

/// Bridge to the native Android player (PlayerActivity).
///
/// Flutter picks the stream and resolution, the native screen plays it and
/// calls back for progress, resolution changes and next / previous episode.
class NativePlayer {
  static _Session? _session;
  static Completer<void>? _closed;

  static void init() => Native.channel.setMethodCallHandler(_handle);

  /// Opens the player; completes when it is closed.
  static Future<void> start({
    required HdRezkaApi api,
    required RezkaStream stream,
    required String quality,
    int? translatorId,
    int? season,
    int? episode,
    List<(int, int)> playlist = const [],
    int resumeMs = 0,
  }) async {
    _closed?.complete();
    final s = _Session(api, translatorId, playlist, season, episode, stream, quality);
    _session = s;
    final done = Completer<void>();
    _closed = done;
    await Native.channel.invokeMethod('openPlayer', s.payload(resumeMs));
    return done.future;
  }

  static Future<dynamic> _handle(MethodCall call) async {
    if (call.method.startsWith('edit')) return Native.handleEditCall(call);
    final s = _session;
    if (s == null) return null;
    final args = call.arguments;
    switch (call.method) {
      case 'playerProgress':
        s.save((args as Map)['positionMs'] as int? ?? 0);
        return null;
      case 'playerQuality':
        s.quality = args as String;
        await app.setPreferredQuality(s.quality);
        return null;
      case 'playerRequest':
        try {
          return await s.go((args as Map)['dir'] as int);
        } catch (e) {
          return {'error': '$e'};
        }
      case 'playerClosed':
        s.save((args as Map)['positionMs'] as int? ?? 0);
        _session = null;
        _closed?.complete();
        _closed = null;
        return null;
    }
    return null;
  }
}

class _Session {
  final HdRezkaApi api;
  final int? translatorId;
  final List<(int, int)> playlist;
  int? season;
  int? episode;
  RezkaStream stream;
  String quality;

  _Session(this.api, this.translatorId, this.playlist, this.season, this.episode, this.stream,
      this.quality);

  bool get isSeries => season != null && episode != null;
  int get index => isSeries ? playlist.indexOf((season!, episode!)) : -1;
  bool get hasNext => index >= 0 && index + 1 < playlist.length;
  bool get hasPrev => index > 0;

  String get title => isSeries ? '${api.name}  ·  S$season E$episode' : api.name;

  Map<String, dynamic> payload(int startMs) {
    final qualities = stream.qualities;
    final subs = stream.subtitles.subtitles.values.toList();
    return {
      'title': title,
      'ua': app.userAgent,
      'qualities': qualities,
      'urls': [for (final q in qualities) stream.videos[q]!.first],
      'selected': max(0, qualities.indexOf(quality)),
      'subTitles': [for (final s in subs) s.title],
      'subCodes': [for (final s in subs) s.code],
      'subUrls': [for (final s in subs) s.link],
      'hasNext': hasNext,
      'hasPrev': hasPrev,
      'startMs': startMs,
    };
  }

  void save(int positionMs) {
    app.saveProgress(
      api.url,
      WatchProgress(
        translatorId: stream.translatorId,
        season: season,
        episode: episode,
        positionMs: positionMs,
      ),
    );
  }

  /// Loads the episode [dir] steps away and returns the new payload.
  Future<Map<String, dynamic>> go(int dir) async {
    final i = index + dir;
    if (i < 0 || i >= playlist.length) throw StateError('No such episode');
    final (s, e) = playlist[i];
    final next = await api.getStream(season: s, episode: e, translation: translatorId);
    season = s;
    episode = e;
    stream = next;
    quality = app.pickQuality(next.qualities);
    final p = app.progressFor(api.url);
    save(0);
    return payload(p != null && p.season == s && p.episode == e ? p.positionMs : 0);
  }
}

import 'package:flutter/services.dart';

/// Small bridge to Android (see MainActivity.kt).
class Native {
  static const _ch = MethodChannel('rezka/native');
  static MethodChannel get channel => _ch;

  /// Running on a TV (leanback / television UI mode). Set by [detectTv].
  static bool isTv = false;

  static Future<void> detectTv() async {
    try {
      isTv = await _ch.invokeMethod<bool>('isTv') ?? false;
    } catch (_) {
      isTv = false;
    }
  }

  /// Receives "editChanged" / "editDone" from the native inline editor
  /// (set by the TvTextField being edited).
  static Future<dynamic> Function(MethodCall call)? editHandler;

  static Future<dynamic> handleEditCall(MethodCall call) async => editHandler?.call(call);

  /// Native inline editor over a Flutter text field (TV); see InlineEdit.kt.
  /// [rect] is left, top, width, height in physical pixels.
  static Future<void> editStart({
    required List<int> rect,
    required String text,
    required double fontSize,
    required int color,
    bool obscure = false,
    String keyboard = 'text',
    String action = 'done',
  }) =>
      _ch.invokeMethod('editStart', {
        'rect': rect,
        'text': text,
        'fontSize': fontSize,
        'color': color,
        'obscure': obscure,
        'keyboard': keyboard,
        'action': action,
      });

  static Future<void> editMove(List<int> rect) => _ch.invokeMethod('editMove', {'rect': rect});

  static Future<void> editSetText(String text) =>
      _ch.invokeMethod('editSetText', {'text': text});

  static Future<void> editStop() => _ch.invokeMethod('editStop');

  /// Native text input dialog (TV). Returns null when cancelled.
  static Future<String?> textInput({
    required String title,
    required String text,
    bool obscure = false,
    String keyboard = 'text',
  }) =>
      _ch.invokeMethod<String>('textInput',
          {'title': title, 'text': text, 'obscure': obscure, 'keyboard': keyboard});

  /// All cookies (incl. HttpOnly) the WebView holds for [url].
  static Future<String> getCookies(String url) async =>
      (await _ch.invokeMethod<String>('getCookies', {'url': url})) ?? '';

  static Future<void> clearCookies() => _ch.invokeMethod('clearCookies');

  /// Keeps the screen awake while a video plays.
  static Future<void> keepScreenOn(bool on) => _ch.invokeMethod('keepScreenOn', {'on': on});

  /// Opens [url] in an external video player app (VLC, MX Player, …).
  static Future<void> openVideo(String url, {String? title}) =>
      _ch.invokeMethod('openVideo', {'url': url, 'title': title});

  /// Where a downloaded update APK is stored (app cache).
  static Future<String> updateApkPath() async =>
      (await _ch.invokeMethod<String>('updateApkPath'))!;

  /// Starts the system installer for [path]. False when Android first asks the
  /// user to allow installs from this app (the settings page is opened).
  static Future<bool> installApk(String path) async =>
      (await _ch.invokeMethod<bool>('installApk', {'path': path})) ?? false;
}

/// Key/value settings stored in Android SharedPreferences through the app's
/// own channel. Replaces the shared_preferences plugin, whose Android side now
/// needs the `jni` bridge that some APK runners (e.g. macapk) can't load.
class Prefs {
  final Map<String, String> _cache;
  Prefs._(this._cache);

  static Future<Prefs> getInstance() async {
    final all = await Native._ch.invokeMapMethod<String, String>('prefsGetAll');
    return Prefs._({...?all});
  }

  String? getString(String key) => _cache[key];

  Future<void> setString(String key, String value) async {
    _cache[key] = value;
    await Native._ch.invokeMethod('prefsSet', {'key': key, 'value': value});
  }

  Future<void> remove(String key) async {
    _cache.remove(key);
    await Native._ch.invokeMethod('prefsRemove', {'key': key});
  }
}

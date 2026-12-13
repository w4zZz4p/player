import 'package:flutter/services.dart';

/// Small bridge to Android (see MainActivity.kt).
class Native {
  static const _ch = MethodChannel('rezka/native');

  /// All cookies (incl. HttpOnly) the WebView holds for [url].
  static Future<String> getCookies(String url) async =>
      (await _ch.invokeMethod<String>('getCookies', {'url': url})) ?? '';

  static Future<void> clearCookies() => _ch.invokeMethod('clearCookies');

  /// Opens [url] in an external video player app (VLC, MX Player, …).
  static Future<void> openVideo(String url, {String? title}) =>
      _ch.invokeMethod('openVideo', {'url': url, 'title': title});
}

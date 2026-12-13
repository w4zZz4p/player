import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import 'models.dart';

/// Shared HTTP layer: origin, headers and cookies (the `requests` calls of the
/// Python library).
class RezkaClient {
  final http.Client _http;
  String origin;
  final Map<String, String> headers;
  final Map<String, String> cookies;
  Duration timeout;

  RezkaClient({
    required String origin,
    Map<String, String>? headers,
    Map<String, String>? cookies,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 25),
  })  : origin = normalizeOrigin(origin),
        headers = {...defaultHeaders, ...?headers},
        cookies = {...defaultCookies, ...?cookies},
        _http = httpClient ?? http.Client();

  /// `scheme://host` of any url.
  static String normalizeOrigin(String url) {
    var u = url.trim();
    if (!u.contains('://')) u = 'https://$u';
    final uri = Uri.parse(u);
    return '${uri.scheme}://${uri.authority}';
  }

  /// Rewrites any rezka url onto the configured origin (HdRezkaSession.get).
  String rebase(String url) {
    final uri = Uri.parse(url);
    final path = uri.path.replaceFirst(RegExp(r'^/+'), '');
    return '$origin/$path';
  }

  Map<String, String> _headers([Map<String, String>? extra]) => {
        ...headers,
        if (cookies.isNotEmpty)
          'Cookie': cookies.entries.map((e) => '${e.key}=${e.value}').join('; '),
        ...?extra,
      };

  Future<http.Response> get(String url, {Map<String, String>? params}) async {
    var uri = Uri.parse(url);
    if (params != null) {
      uri = uri.replace(queryParameters: {...uri.queryParameters, ...params});
    }
    final r = await _http.get(uri, headers: _headers()).timeout(timeout);
    _check(r);
    return r;
  }

  Future<http.Response> post(String url, Map<String, String> form) async {
    final r = await _http
        .post(Uri.parse(url), headers: _headers(), body: form)
        .timeout(timeout);
    _check(r);
    return r;
  }

  Future<dynamic> postJson(String url, Map<String, String> form) async {
    final r = await post(url, form);
    final body = decodeBody(r);
    try {
      return jsonDecode(body);
    } on FormatException {
      throw _pageError(body) ?? const RezkaException('Unexpected server response');
    }
  }

  void _check(http.Response r) {
    if (r.statusCode >= 400) {
      final err = (r.statusCode == 403 || r.statusCode == 503)
          ? _pageError(decodeBody(r))
          : null;
      throw err ?? HttpError(r.statusCode, r.reasonPhrase ?? '');
    }
  }

  static String decodeBody(http.Response r) =>
      utf8.decode(r.bodyBytes, allowMalformed: true);

  /// Parses an HTML page and raises the same errors as the Python library.
  Document parsePage(String body) {
    final doc = html_parser.parse(body);
    final err = _pageError(body, doc);
    if (err != null) throw err;
    return doc;
  }

  RezkaException? _pageError(String body, [Document? doc]) {
    doc ??= html_parser.parse(body);
    final title = doc.querySelector('title')?.text.trim() ?? '';
    // Original library checks + the protections mirrors use today.
    if (title == 'Sign In' || title.startsWith('Вход на')) {
      return const LoginRequiredError();
    }
    if (title == 'Verify' ||
        title == 'Just a moment...' ||
        title.contains('не бот') ||
        doc.querySelector('#anubis_challenge') != null) {
      return const CaptchaError();
    }
    return null;
  }

  /// Parses `Set-Cookie` headers (possibly comma-joined) into name=value pairs.
  static Map<String, String> parseSetCookie(String? header) {
    final out = <String, String>{};
    if (header == null || header.isEmpty) return out;
    for (final c in header.split(RegExp(r',(?=\s*[A-Za-z0-9_\-.]+=)'))) {
      final pair = c.split(';').first.trim();
      final eq = pair.indexOf('=');
      if (eq <= 0) continue;
      final name = pair.substring(0, eq).trim();
      final value = pair.substring(eq + 1).trim();
      if (value == 'deleted') continue;
      out[name] = value;
    }
    return out;
  }

  void close() => _http.close();
}

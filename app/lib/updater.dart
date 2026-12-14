import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'native.dart';

/// GitHub repository whose releases carry the APK (see .github/workflows/build-apk.yml).
const kUpdateRepo = 'w4zZz4p/player';

/// The release CI refreshes on every push to main.
const kUpdateTag = 'latest';

/// Commit this APK was built from; CI passes it with --dart-define=GIT_SHA=...
/// Empty for local builds, which then can't tell whether they're up to date.
const kBuildSha = String.fromEnvironment('GIT_SHA');

/// CI run number, also used as the Android versionCode.
const kBuildNumber = String.fromEnvironment('BUILD_NUMBER');

String get buildLabel {
  if (kBuildSha.isEmpty) return 'local build';
  final sha = kBuildSha.substring(0, kBuildSha.length < 7 ? kBuildSha.length : 7);
  return kBuildNumber.isEmpty ? sha : 'build $kBuildNumber ($sha)';
}

class UpdateInfo {
  /// Commit the release's APK was built from (short or full sha).
  final String sha;

  /// Release notes, e.g. "Built from abc1234: Commit subject".
  final String notes;
  final String apkUrl;
  final int size;
  final DateTime? publishedAt;

  const UpdateInfo({
    required this.sha,
    required this.notes,
    required this.apkUrl,
    required this.size,
    this.publishedAt,
  });

  /// True when the release was built from a different commit than this app.
  /// Unknown (local build) counts as not newer, so it is only offered on demand.
  bool get isNewer => kBuildSha.isNotEmpty && sha.isNotEmpty && !_sameCommit(sha, kBuildSha);

  static bool _sameCommit(String a, String b) {
    final n = a.length < b.length ? a.length : b.length;
    return n >= 7 && a.substring(0, n).toLowerCase() == b.substring(0, n).toLowerCase();
  }

  /// Parses a GitHub "get release" response.
  static UpdateInfo? fromRelease(Map<String, dynamic> j) {
    final assets = (j['assets'] as List? ?? []).cast<Map>();
    final apk = assets.where((a) => '${a['name']}'.endsWith('.apk')).firstOrNull;
    if (apk == null) return null;
    final notes = '${j['body'] ?? ''}'.trim();
    final sha = RegExp(r'\b([0-9a-f]{7,40})\b').firstMatch(notes)?.group(1) ?? '';
    return UpdateInfo(
      sha: sha,
      notes: notes,
      apkUrl: '${apk['browser_download_url']}',
      size: (apk['size'] as num?)?.toInt() ?? 0,
      publishedAt: DateTime.tryParse('${apk['updated_at'] ?? j['published_at'] ?? ''}'),
    );
  }
}

class Updater {
  static final _client = http.Client();

  /// Reads the latest release. Throws on network / API errors.
  static Future<UpdateInfo> fetchLatest() async {
    final res = await _client.get(
      Uri.parse('https://api.github.com/repos/$kUpdateRepo/releases/tags/$kUpdateTag'),
      headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'rezka-app'},
    ).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw HttpException('GitHub answered ${res.statusCode}');
    }
    final info = UpdateInfo.fromRelease(jsonDecode(res.body) as Map<String, dynamic>);
    if (info == null) throw const FormatException('The release has no APK');
    return info;
  }

  /// Downloads the APK into the app's cache; [onProgress] gets 0..1 (or null if unknown).
  static Future<String> download(UpdateInfo info, {void Function(double?)? onProgress}) async {
    final path = await Native.updateApkPath();
    final file = File(path);
    await file.parent.create(recursive: true);
    final res = await _client.send(http.Request('GET', Uri.parse(info.apkUrl)));
    if (res.statusCode != 200) throw HttpException('Download failed (${res.statusCode})');
    final total = res.contentLength ?? info.size;
    final sink = file.openWrite();
    var got = 0;
    try {
      await for (final chunk in res.stream) {
        sink.add(chunk);
        got += chunk.length;
        onProgress?.call(total > 0 ? got / total : null);
      }
    } finally {
      await sink.close();
    }
    if (total > 0 && got != total) throw const HttpException('Download incomplete');
    return path;
  }

  /// Hands the APK to Android's installer. Returns false when the user first has
  /// to allow this app to install apps (Android opens that settings page).
  static Future<bool> install(String path) => Native.installApk(path);
}

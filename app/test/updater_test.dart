import 'package:flutter_test/flutter_test.dart';
import 'package:rezka_app/updater.dart';

void main() {
  test('latest release is parsed into sha and apk url', () {
    final info = UpdateInfo.fromRelease({
      'tag_name': 'latest',
      'body': 'Built from 91444a9: TV remote: make every card reachable',
      'published_at': '2026-12-14T19:01:56Z',
      'assets': [
        {'name': 'notes.txt', 'browser_download_url': 'x', 'size': 1},
        {
          'name': 'rezka.apk',
          'browser_download_url':
              'https://github.com/w4zZz4p/player/releases/download/latest/rezka.apk',
          'size': 52428800,
          'updated_at': '2026-12-14T19:02:10Z',
        },
      ],
    })!;
    expect(info.sha, '91444a9');
    expect(info.apkUrl, endsWith('/latest/rezka.apk'));
    expect(info.size, 52428800);
    // Tests run without --dart-define=GIT_SHA: a local build never claims to be outdated.
    expect(info.isNewer, isFalse);
  });

  test('release without an apk is rejected', () {
    expect(UpdateInfo.fromRelease({'body': 'Built from abcdef1', 'assets': []}), isNull);
  });
}

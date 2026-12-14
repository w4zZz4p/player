import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:rezka_app/api/api.dart';

void main() {
  const plain = '[360p]https://cdn.test/a/360.mp4:hls:manifest.m3u8 or https://cdn.test/a/360.mp4,'
      '[720p]https://cdn.test/a/720.mp4:hls:manifest.m3u8 or https://cdn.test/a/720.mp4,'
      '[<span class="pjs-registered-quality">1080p Ultra<img src="x"></span>]https://cdn.test/a/1080u.mp4';

  test('clearTrash decodes obfuscated stream string', () {
    final b64 = base64.encode(utf8.encode(plain));
    final trash1 = base64.encode(utf8.encode('@#'));
    final trash2 = base64.encode(utf8.encode(r'!^$'));
    final cut = b64.length ~/ 3;
    final obfuscated = '#h${b64.substring(0, cut)}//_//$trash1'
        '${b64.substring(cut, cut * 2)}//_//$trash2${b64.substring(cut * 2)}';
    expect(HdRezkaApi.clearTrash(obfuscated), plain);
  });

  test('clearTrash passes through plain lists', () {
    expect(HdRezkaApi.clearTrash(plain), plain);
  });

  test('stream urls are parsed into qualities', () {
    final s = RezkaStream(
      season: null,
      episode: null,
      name: 'x',
      translatorId: 56,
      subtitles: RezkaStreamSubtitles(
        '[Русский]https://cdn.test/ru.vtt,[English]https://cdn.test/en.vtt',
        {'Русский': 'ru', 'English': 'en'},
      ),
    );
    HdRezkaApi.parseStreamUrls(plain, s);
    expect(s.qualities, ['360p', '720p']); // 'Ultra' entries are left out
    expect(s('720'), ['https://cdn.test/a/720.mp4']);
    expect(s.subtitles.keys, ['ru', 'en']);
    expect(s.subtitles('en'), 'https://cdn.test/en.vtt');
    expect(s.subtitles('Русский'), 'https://cdn.test/ru.vtt');
    expect(s.subtitles(1), 'https://cdn.test/en.vtt');
  });

  test('getEpisodes parses seasons and episodes', () {
    final (seasons, episodes) = HdRezkaApi.getEpisodes(
      '<ul><li class="b-simple_season__item" data-tab_id="1">Сезон 1</li>'
          '<li class="b-simple_season__item" data-tab_id="2">Сезон 2</li></ul>',
      '<ul><li class="b-simple_episode__item" data-season_id="1" data-episode_id="1">Серия 1</li>'
          '<li class="b-simple_episode__item" data-season_id="1" data-episode_id="2">Серия 2</li>'
          '<li class="b-simple_episode__item" data-season_id="2" data-episode_id="1">Серия 1</li></ul>',
    );
    expect(seasons, {1: 'Сезон 1', 2: 'Сезон 2'});
    expect(episodes[1]!.keys, [1, 2]);
    expect(episodes[2]![1], 'Серия 1');
  });

  test('listing items are parsed', () {
    final doc = html_parser.parse('''
      <div class="b-content__inline_item" data-url="https://x/films/1-a.html">
        <div class="b-content__inline_item-cover"><a href="https://x/films/1-a.html">
          <img src="https://img/1.jpg"><i class="entity">Фильм</i><i class="cat films"></i></a></div>
        <div class="b-content__inline_item-link"><a href="https://x/films/1-a.html">Матрица</a>
          <div>1999, США, Фантастика</div></div>
      </div>''');
    final items = HdRezkaSession.parseListing(doc);
    expect(items, hasLength(1));
    expect(items.first.title, 'Матрица');
    expect(items.first.image, 'https://img/1.jpg');
    expect(items.first.category, RezkaCategory.film);
    expect(items.first.info, '1999, США, Фантастика');
  });

  test('protection pages are detected', () {
    final c = RezkaClient(origin: 'https://example.org/films/x.html');
    expect(c.origin, 'https://example.org');
    expect(() => c.parsePage('<title>Проверяем, что вы не бот!</title>'),
        throwsA(isA<CaptchaError>()));
    expect(() => c.parsePage('<title>Вход на HDrezka</title>'),
        throwsA(isA<LoginRequiredError>()));
    expect(c.rebase('https://other.tv/series/1-b.html'), 'https://example.org/series/1-b.html');
  });

  test('set-cookie parsing', () {
    final m = RezkaClient.parseSetCookie(
        'dle_user_id=123; expires=Wed, 21 Oct 2026 07:28:00 GMT; path=/, dle_password=abc; path=/');
    expect(m, {'dle_user_id': '123', 'dle_password': 'abc'});
  });

  test('quick search items carry year and original name', () {
    final doc = html_parser.parse('''
<div class="b-search__section"><ul class="b-search__section_list">
  <li><a href="https://hdrezka.ag/films/drama/81234-den-otca-2026.html"><span class="enty">День отца</span> (Isänpäivä, 2026)<span class="rating">6.5</span></a></li>
  <li><a href="https://hdrezka.ag/series/comedy/1-1984-show-2019.html"><span class="enty">Шоу</span> (1984 Show, 2019 - 2021)</a></li>
  <li><a href="https://hdrezka.ag/films/x.html"><span class="enty">Без года</span></a></li>
</ul></div>''');
    final items = HdRezkaSession.parseFastSearch(doc);
    expect(items, hasLength(3));
    expect(items[0].title, 'День отца');
    expect(items[0].year, '2026');
    expect(items[0].info, 'Isänpäivä, 2026');
    expect(items[0].rating, 6.5);
    expect(items[1].year, '2021');
    expect(items[2].year, isNull);
    expect(items[2].info, isNull);
  });
}

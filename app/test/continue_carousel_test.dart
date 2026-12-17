import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rezka_app/api/api.dart';
import 'package:rezka_app/app_state.dart';
import 'package:rezka_app/main.dart';
import 'package:rezka_app/theme.dart';
import 'package:rezka_app/widgets/continue_carousel.dart';
import 'package:rezka_app/widgets/tv_focus.dart';

/// "Continue" row: every title is reachable by swiping (phone) or with the
/// remote (TV), and nothing overflows.
void main() {
  final items = [
    for (var i = 0; i < 5; i++)
      SearchItem(title: 'A rather long title number $i that wraps', url: 'https://x/$i.html'),
  ];
  setUp(() {
    for (var i = 0; i < 5; i++) {
      app.progress['/$i.html'] =
          WatchProgress(season: 1, episode: i + 1, positionMs: 25 * 60000);
    }
  });

  Widget wrap(Widget child, Size size) => MediaQuery(
        data: MediaQueryData(size: size),
        child: MaterialApp(
          theme: buildTheme(),
          builder: (context, c) => DpadShortcuts(child: c!),
          home: Scaffold(body: ListView(children: [child])),
        ),
      );

  bool visible(WidgetTester t, String text) {
    final f = find.text(text);
    if (f.evaluate().isEmpty) return false;
    final r = t.getRect(f.first);
    return r.left >= 0 && r.right <= t.view.physicalSize.width / t.view.devicePixelRatio;
  }

  testWidgets('phone: swipe moves to the next card', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(wrap(ContinueCarousel(items: items, wide: false, pad: 16),
        const Size(400, 800)));
    await t.pumpAndSettle();
    expect(visible(t, items[0].title), isTrue);

    for (var i = 1; i < items.length; i++) {
      await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await t.pumpAndSettle();
      expect(visible(t, items[i].title), isTrue, reason: 'card $i after swipe');
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('TV: right arrow walks through all cards', (t) async {
    t.view.physicalSize = const Size(1280, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(wrap(ContinueCarousel(items: items, wide: true, pad: 48),
        const Size(1280, 720)));
    await t.pumpAndSettle();

    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    for (var i = 1; i < items.length; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
    }
    expect(visible(t, items.last.title), isTrue);
    expect(t.takeException(), isNull);
  });
}

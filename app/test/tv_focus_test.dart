import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rezka_app/api/api.dart';
import 'package:rezka_app/theme.dart';
import 'package:rezka_app/widgets/common.dart';
import 'package:rezka_app/widgets/tv_focus.dart';

/// D-pad (TV remote) navigation: every card and control must be reachable.
void main() {
  final items = [
    for (var i = 0; i < 6; i++) SearchItem(title: 'Title $i', url: 'https://x/$i.html'),
  ];

  Widget wrap(Widget child) => MaterialApp(
        theme: buildTheme(),
        builder: (context, c) => DpadShortcuts(child: c!),
        home: Scaffold(body: child),
      );

  String? focusedCard() =>
      primaryFocus?.context?.findAncestorWidgetOfExactType<PosterCard>()?.item.title;

  testWidgets('arrow keys move through poster cards and the row header', (t) async {
    var seeAll = 0;
    await t.pumpWidget(wrap(ListView(children: [
      const TextField(),
      PosterRow(title: 'Films', items: items, onSeeAll: () => seeAll++),
      PosterRow(title: 'Series', items: items),
    ])));

    // Start in the text field: Down must leave it (not just move the cursor).
    await t.tap(find.byType(TextField));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    // The "Films" header (See all) is the next control below the field.
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pump();
    expect(seeAll, 1);

    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(focusedCard(), 'Title 0');

    for (var i = 1; i < 4; i++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.pumpAndSettle();
      expect(focusedCard(), 'Title $i');
    }

    // Down into the second row (no "See all" there, so straight to a card).
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pumpAndSettle();
    expect(focusedCard(), isNotNull);
    expect(primaryFocus!.context!.findAncestorWidgetOfExactType<PosterRow>()!.title, 'Series');
  });

  testWidgets('FocusRing shows while focused in key mode', (t) async {
    await t.pumpWidget(wrap(Column(children: [
      FocusRing(child: InkWell(onTap: () {}, child: const Text('a'))),
      FocusRing(child: InkWell(onTap: () {}, child: const Text('b'))),
    ])));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(keyNavigation.value, isTrue);
    final rings = t.widgetList<DecoratedBox>(find.descendant(
        of: find.byType(FocusRing), matching: find.byType(DecoratedBox)));
    final borders =
        rings.map((d) => (d.decoration as BoxDecoration).border).whereType<Border>();
    expect(borders.length, 1);
  });
}

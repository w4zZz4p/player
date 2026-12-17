import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rezka_app/theme.dart';
import 'package:rezka_app/widgets/common.dart';
import 'package:rezka_app/widgets/tv_focus.dart';
import 'package:rezka_app/widgets/tv_text_field.dart';

/// TV text input goes through a native dialog: Flutter's keyboard can't be
/// typed into with the remote on some TVs (flutter/flutter#154924).
void main() {
  Widget wrap(Widget child) => MaterialApp(
        theme: buildTheme(),
        builder: (context, c) => DpadShortcuts(child: c!),
        home: Scaffold(body: Column(children: [child])),
      );

  for (final key in [LogicalKeyboardKey.select, LogicalKeyboardKey.enter]) {
    testWidgets('OK (${key.keyLabel}) on the focused field opens the input dialog', (t) async {
      final ctl = TextEditingController(text: 'old');
      final focus = FocusNode();
      final asked = <String>[];
      final changed = <String>[];
      final submitted = <String>[];
      await t.pumpWidget(wrap(TvTextField(
        controller: ctl,
        focusNode: focus,
        tv: true,
        decoration: const InputDecoration(hintText: 'Search'),
        inputDialog: (title, text) async {
          asked.add('$title|$text');
          return 'matrix';
        },
        onChanged: changed.add,
        onSubmitted: submitted.add,
      )));
      focus.requestFocus();
      await t.pump();
      // No Flutter keyboard on TV.
      expect(t.testTextInput.isVisible, isFalse);

      await t.sendKeyEvent(key);
      await t.pumpAndSettle();
      expect(asked, ['Search|old']);
      expect(ctl.text, 'matrix');
      expect(changed, ['matrix']);
      expect(submitted, ['matrix']);
      expect(t.testTextInput.isVisible, isFalse);
    });
  }

  testWidgets('cancelling the dialog keeps the text', (t) async {
    final ctl = TextEditingController(text: 'old');
    var submitted = 0;
    await t.pumpWidget(wrap(TvTextField(
      controller: ctl,
      tv: true,
      inputDialog: (_, __) async => null,
      onSubmitted: (_) => submitted++,
    )));
    await t.tap(find.byType(TextField));
    await t.pumpAndSettle();
    expect(ctl.text, 'old');
    expect(submitted, 0);
  });

  testWidgets('D-pad still moves focus off the field on TV', (t) async {
    final focus = FocusNode();
    var picked = 0;
    await t.pumpWidget(wrap(Column(children: [
      TvTextField(controller: TextEditingController(), focusNode: focus, tv: true),
      PillChip(label: 'Films', selected: true, onTap: () => picked++),
    ])));
    focus.requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.select);
    await t.pump();
    expect(picked, 1);
  });

  testWidgets('a normal TextField with the keyboard off TV', (t) async {
    final ctl = TextEditingController();
    await t.pumpWidget(wrap(TvTextField(controller: ctl, tv: false)));
    await t.tap(find.byType(TextField));
    await t.pump();
    expect(t.testTextInput.isVisible, isTrue);
    await t.enterText(find.byType(TextField), 'abc');
    expect(ctl.text, 'abc');
  });
}

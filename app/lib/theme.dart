import 'package:flutter/material.dart';

import 'widgets/tv_focus.dart';

/// "Poster shelf" palette: warm dark ground, one amber accent.
class Palette {
  static const bg = Color(0xFF14110F);
  static const surface = Color(0xFF201C19);
  static const surfaceHigh = Color(0xFF2E2823);
  static const line = Color(0xFF3A332D);
  static const text = Color(0xFFF6F1EA);
  static const muted = Color(0xFFB5ACA2);
  static const dim = Color(0xFF8F867D);
  static const accent = Color(0xFFF2A541);
  static const onAccent = Color(0xFF1B1208);

  /// Episode tiles already watched.
  static const watched = Color(0xFF1A1613);
  static const watchedBar = Color(0xFF6B635B);
}

const kFont = 'Manrope';

/// Thick ring around a control while it has keyboard / remote focus (not
/// after a touch: a screen's autofocused button shows no ring on a phone).
WidgetStateProperty<BorderSide?> focusSide({Color color = Palette.text, BorderSide? idle}) =>
    WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) && keyNavigation.value
        ? BorderSide(color: color, width: 3)
        : idle);

const _pill = StadiumBorder();

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: Palette.accent,
    onPrimary: Palette.onAccent,
    secondary: Palette.accent,
    onSecondary: Palette.onAccent,
    surface: Palette.bg,
    onSurface: Palette.text,
    surfaceContainerHighest: Palette.surfaceHigh,
    secondaryContainer: Palette.surfaceHigh,
    onSecondaryContainer: Palette.text,
    outline: Palette.line,
  );
  final base = ThemeData(useMaterial3: true, brightness: Brightness.dark, fontFamily: kFont);
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.bg,
    canvasColor: Palette.bg,
    hintColor: Palette.muted,
    focusColor: Colors.white24,
    appBarTheme: const AppBarTheme(
      backgroundColor: Palette.bg,
      foregroundColor: Palette.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle:
          TextStyle(fontFamily: kFont, fontSize: 20, fontWeight: FontWeight.w800, color: Palette.text),
    ),
    textTheme: base.textTheme.apply(bodyColor: Palette.text, displayColor: Palette.text),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Palette.accent,
        foregroundColor: Palette.onAccent,
        disabledBackgroundColor: Palette.surfaceHigh,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        shape: _pill,
        textStyle: const TextStyle(fontFamily: kFont, fontWeight: FontWeight.w800, fontSize: 15),
      ).copyWith(side: focusSide()),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Palette.text,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        shape: _pill,
        textStyle: const TextStyle(fontFamily: kFont, fontWeight: FontWeight.w700, fontSize: 14),
      ).copyWith(
        side: focusSide(idle: const BorderSide(color: Palette.line)),
        backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.focused) ? Colors.white12 : null),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll(Palette.text),
        side: focusSide(),
        backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.focused) ? Colors.white12 : null),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        side: focusSide(),
        backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.focused) ? Colors.white24 : null),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Palette.surface,
      showDragHandle: true,
    ),
    dialogTheme: const DialogThemeData(backgroundColor: Palette.surface),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: Palette.surfaceHigh,
      contentTextStyle: TextStyle(fontFamily: kFont, color: Palette.text),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Palette.accent),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Palette.onAccent : Palette.muted),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Palette.accent : Palette.surfaceHigh),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.surface,
      border: OutlineInputBorder(
          borderSide: BorderSide.none, borderRadius: BorderRadius.circular(12)),
    ),
    dividerColor: Palette.surfaceHigh,
  );
}

/// The one primary action of a screen (Play / Resume): amber pill.
class PrimaryButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool autofocus;
  const PrimaryButton(
      {super.key, required this.icon, required this.label, this.onPressed, this.autofocus = false});

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
        icon: Icon(icon, size: 24),
        label: Text(label, style: const TextStyle(fontSize: 16)),
        onPressed: onPressed,
        autofocus: autofocus,
      );
}

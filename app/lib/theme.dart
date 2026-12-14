import 'package:flutter/material.dart';

/// Netflix-like palette.
class Palette {
  static const red = Color(0xFFE50914);
  static const bg = Color(0xFF141414);
  static const surface = Color(0xFF1F1F1F);
  static const surfaceHigh = Color(0xFF2B2B2B);
  static const text = Colors.white;
  static const muted = Color(0xFFB3B3B3);
  static const green = Color(0xFF46D369);
}

/// Thick ring around a button while it has keyboard / remote focus.
WidgetStateProperty<BorderSide?> focusSide({Color color = Colors.white, BorderSide? idle}) =>
    WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.focused) ? BorderSide(color: color, width: 3) : idle);

ThemeData buildTheme() {
  final scheme = const ColorScheme.dark(
    primary: Palette.red,
    onPrimary: Colors.white,
    secondary: Palette.red,
    onSecondary: Colors.white,
    surface: Palette.bg,
    onSurface: Palette.text,
    surfaceContainerHighest: Palette.surfaceHigh,
    secondaryContainer: Palette.surfaceHigh,
    onSecondaryContainer: Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.bg,
    canvasColor: Palette.bg,
    hintColor: Palette.muted,
    focusColor: Colors.white24,
    appBarTheme: const AppBarTheme(
      backgroundColor: Palette.bg,
      foregroundColor: Colors.white,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    textTheme: Typography.whiteMountainView.apply(
      bodyColor: Palette.text,
      displayColor: Palette.text,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Palette.surface,
      selectedColor: Colors.white,
      labelStyle: const TextStyle(color: Colors.white),
      secondaryLabelStyle: const TextStyle(color: Colors.black),
      side: BorderSide.none,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      showCheckmark: false,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Palette.red,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
      ).copyWith(side: focusSide()),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ).copyWith(
        side: focusSide(idle: const BorderSide(color: Palette.muted)),
        backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.focused) ? Colors.white12 : null),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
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
      contentTextStyle: TextStyle(color: Colors.white),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Palette.red),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: Palette.surface,
      border: OutlineInputBorder(borderSide: BorderSide.none),
    ),
    dividerColor: Palette.surfaceHigh,
  );
}

/// Netflix-style "white" primary action button (Play).
class WhiteButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool autofocus;
  const WhiteButton(
      {super.key, required this.icon, required this.label, this.onPressed, this.autofocus = false});

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          disabledBackgroundColor: Colors.white24,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        ).copyWith(side: focusSide(color: Palette.red)),
        icon: Icon(icon, size: 26),
        label: Text(label),
        onPressed: onPressed,
        autofocus: autofocus,
      );
}

/// Netflix-style grey secondary button (More info).
class GreyButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool autofocus;
  const GreyButton(
      {super.key, required this.icon, required this.label, this.onPressed, this.autofocus = false});

  @override
  Widget build(BuildContext context) => FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0x996D6D6E),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        ).copyWith(side: focusSide()),
        icon: Icon(icon, size: 24),
        label: Text(label),
        onPressed: onPressed,
        autofocus: autofocus,
      );
}

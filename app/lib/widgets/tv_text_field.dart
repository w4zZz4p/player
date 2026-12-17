import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../native.dart';

/// A [TextField] that works with a TV remote.
///
/// On some TVs (TCL …) Flutter's text field opens the on-screen keyboard, but
/// the keyboard never gets the D-pad, so nothing can be typed
/// (flutter/flutter#154924). On TV the field is therefore read-only: OK /
/// Enter (or a tap) opens a native Android input dialog, whose plain EditText
/// works with every TV keyboard, and the result is written back. Elsewhere it
/// is an ordinary [TextField].
class TvTextField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final InputDecoration? decoration;
  final TextStyle? style;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// Title of the TV input dialog; defaults to the label or hint text.
  final String? title;

  /// Forces the TV behaviour on or off (tests); defaults to [Native.isTv].
  final bool? tv;

  /// Replaces the native dialog (tests).
  final Future<String?> Function(String title, String text)? inputDialog;

  const TvTextField({
    super.key,
    required this.controller,
    this.focusNode,
    this.decoration,
    this.style,
    this.keyboardType,
    this.textInputAction,
    this.obscureText = false,
    this.onChanged,
    this.onSubmitted,
    this.title,
    this.tv,
    this.inputDialog,
  });

  Future<void> _edit() async {
    final t = title ?? decoration?.labelText ?? decoration?.hintText ?? '';
    final String? text;
    if (inputDialog != null) {
      text = await inputDialog!(t, controller.text);
    } else {
      text = await Native.textInput(
        title: t,
        text: controller.text,
        obscure: obscureText,
        keyboard: keyboardType == TextInputType.url ? 'url' : 'text',
      );
    }
    if (text == null) return;
    final changed = text != controller.text;
    controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    if (changed) onChanged?.call(text);
    onSubmitted?.call(text);
  }

  @override
  Widget build(BuildContext context) {
    final isTv = tv ?? Native.isTv;
    final field = TextField(
      controller: controller,
      focusNode: focusNode,
      decoration: decoration,
      style: style,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      obscureText: obscureText,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      // TV: no Flutter keyboard; OK or a tap opens the native dialog.
      readOnly: isTv,
      showCursor: isTv ? false : null,
      enableInteractiveSelection: !isTv,
      onTap: isTv ? _edit : null,
    );
    if (!isTv) return field;
    // Remotes send OK as D-pad center (select) or Enter; text fields map
    // Enter to "do nothing", so map it back to activate here.
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): ActivateIntent(),
      },
      child: Actions(
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _edit())},
        child: field,
      ),
    );
  }
}

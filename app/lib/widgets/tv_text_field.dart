import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../native.dart';

/// A [TextField] that works with a TV remote.
///
/// On some TVs (TCL …) Flutter's text field opens the on-screen keyboard, but
/// the keyboard never gets the D-pad, so nothing can be typed
/// (flutter/flutter#154924). On TV the field is therefore read-only for
/// Flutter, and OK / Enter (or a tap) starts native editing, which works with
/// every TV keyboard:
///
/// * [inline]: a native EditText is laid exactly over this field while
///   editing, so the TV keyboard types right into it; every change arrives as
///   [onChanged] (live results). Keyboard action submits, Back / Up / Down
///   leave the field.
/// * otherwise: a native input dialog; the result is written back.
///
/// Elsewhere it is an ordinary [TextField].
class TvTextField extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final InputDecoration? decoration;
  final TextStyle? style;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// TV: edit in place instead of in a dialog.
  final bool inline;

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
    this.inline = false,
    this.title,
    this.tv,
    this.inputDialog,
  });

  @override
  State<TvTextField> createState() => _TvTextFieldState();
}

class _TvTextFieldState extends State<TvTextField> {
  final _fieldKey = GlobalKey();
  bool _editing = false;
  List<int>? _rect;

  bool get _isTv => widget.tv ?? Native.isTv;
  String get _keyboard => widget.keyboardType == TextInputType.url ? 'url' : 'text';

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onController);
  }

  @override
  void didUpdateWidget(TvTextField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onController);
      widget.controller.addListener(_onController);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onController);
    if (_editing) _stopInline();
    super.dispose();
  }

  void _setText(String text) {
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  // ---- dialog ----

  Future<void> _dialog() async {
    final d = widget.decoration;
    final t = widget.title ?? d?.labelText ?? d?.hintText ?? '';
    final text = widget.inputDialog != null
        ? await widget.inputDialog!(t, widget.controller.text)
        : await Native.textInput(
            title: t,
            text: widget.controller.text,
            obscure: widget.obscureText,
            keyboard: _keyboard,
          );
    if (text == null || !mounted) return;
    final changed = text != widget.controller.text;
    _setText(text);
    if (changed) widget.onChanged?.call(text);
    widget.onSubmitted?.call(text);
  }

  // ---- inline ----

  /// Where the text is drawn (the field's RenderEditable), in physical
  /// pixels within the Flutter view.
  List<int>? _editableRect() {
    RenderEditable? found;
    void visit(RenderObject o) {
      if (found != null) return;
      if (o is RenderEditable) {
        found = o;
      } else {
        o.visitChildren(visit);
      }
    }

    final root = _fieldKey.currentContext?.findRenderObject();
    if (root == null) return null;
    visit(root);
    final r = found;
    if (r == null || !r.attached || !r.hasSize) return null;
    final dpr = View.of(context).devicePixelRatio;
    final o = r.localToGlobal(Offset.zero);
    return [
      (o.dx * dpr).round(),
      (o.dy * dpr).round(),
      (r.size.width * dpr).round(),
      (r.size.height * dpr).round(),
    ];
  }

  TextStyle get _textStyle => Theme.of(context).textTheme.bodyLarge!.merge(widget.style);

  Future<void> _startInline() async {
    final rect = _editableRect();
    if (rect == null) return;
    final style = _textStyle;
    final dpr = View.of(context).devicePixelRatio;
    final fontSize = MediaQuery.textScalerOf(context).scale(style.fontSize ?? 16) * dpr;
    setState(() => _editing = true);
    _rect = rect;
    Native.editHandler = _onEditCall;
    _track();
    await Native.editStart(
      rect: rect,
      text: widget.controller.text,
      fontSize: fontSize,
      color: (style.color ?? Colors.white).toARGB32(),
      obscure: widget.obscureText,
      keyboard: _keyboard,
      action: widget.textInputAction == TextInputAction.search ? 'search' : 'done',
    );
  }

  /// Keeps the native field over this one when the layout changes (e.g. the
  /// results replace the grid, the clear button appears).
  void _track() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_editing) return;
      final r = _editableRect();
      if (r != null && !listEquals(r, _rect)) {
        _rect = r;
        Native.editMove(r);
      }
      _track();
    });
  }

  void _endInline() {
    if (Native.editHandler == _onEditCall) Native.editHandler = null;
    if (mounted) setState(() => _editing = false);
  }

  void _stopInline() {
    _editing = false;
    if (Native.editHandler == _onEditCall) Native.editHandler = null;
    Native.editStop();
  }

  Future<dynamic> _onEditCall(MethodCall call) async {
    if (!mounted || !_editing) return null;
    final args = (call.arguments as Map?) ?? const {};
    final text = args['text'] as String? ?? '';
    switch (call.method) {
      case 'editChanged':
        if (text == widget.controller.text) return null;
        _setText(text);
        widget.onChanged?.call(text);
      case 'editDone':
        final changed = text != widget.controller.text;
        _endInline();
        if (changed) {
          _setText(text);
          widget.onChanged?.call(text);
        }
        if (args['submitted'] == true) widget.onSubmitted?.call(text);
    }
    return null;
  }

  /// Text changed on the Dart side (e.g. the clear button) while editing.
  void _onController() {
    if (_editing) Native.editSetText(widget.controller.text);
  }

  void _activate() => widget.inline ? _startInline() : _dialog();

  @override
  Widget build(BuildContext context) {
    final isTv = _isTv;
    final field = TextField(
      key: _fieldKey,
      controller: widget.controller,
      focusNode: widget.focusNode,
      decoration: widget.decoration,
      // While the native field is on top, it draws the text.
      style: _editing ? _textStyle.copyWith(color: Colors.transparent) : widget.style,
      keyboardType: widget.keyboardType,
      textInputAction: widget.textInputAction,
      obscureText: widget.obscureText,
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
      // TV: no Flutter keyboard; OK or a tap starts native editing.
      readOnly: isTv,
      showCursor: isTv ? false : null,
      enableInteractiveSelection: !isTv,
      onTap: isTv ? _activate : null,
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
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _activate())},
        child: field,
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// True while the user drives the app with a keyboard / TV remote (D-pad),
/// false after touch input. Focus rings are only drawn in this mode, like
/// Material's own focus highlights.
final ValueNotifier<bool> keyNavigation = _KeyNavigation();

class _KeyNavigation extends ValueNotifier<bool> {
  _KeyNavigation() : super(_isKeys(FocusManager.instance.highlightMode)) {
    FocusManager.instance.addHighlightModeListener((m) => value = _isKeys(m));
  }

  static bool _isKeys(FocusHighlightMode m) => m == FocusHighlightMode.traditional;
}

/// Lets D-pad up/down leave single-line text fields (they would otherwise
/// swallow the keys as "move cursor to start/end"). Wrap the app with it.
class DpadShortcuts extends StatelessWidget {
  final Widget child;
  const DpadShortcuts({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.arrowUp):
              DirectionalFocusIntent(TraversalDirection.up, ignoreTextFields: false),
          SingleActivator(LogicalKeyboardKey.arrowDown):
              DirectionalFocusIntent(TraversalDirection.down, ignoreTextFields: false),
        },
        child: child,
      );
}

/// Draws a white ring (and optionally scales up) while anything inside
/// [child] has keyboard focus. The child must contain the focusable widget
/// (InkWell, ListTile, button …).
class FocusRing extends StatefulWidget {
  final Widget child;
  final double radius;
  final double scale;
  const FocusRing({super.key, required this.child, this.radius = 4, this.scale = 1});

  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (f) => setState(() => _focused = f),
      child: ValueListenableBuilder<bool>(
        valueListenable: keyNavigation,
        builder: (context, keys, child) {
          final on = _focused && keys;
          return AnimatedScale(
            scale: on ? widget.scale : 1,
            duration: const Duration(milliseconds: 120),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                border: on ? Border.all(color: Colors.white, width: 3) : null,
              ),
              child: child,
            ),
          );
        },
        child: widget.child,
      ),
    );
  }
}

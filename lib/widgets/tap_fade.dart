import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// A tap target that dims briefly instead of splashing. Used everywhere a
/// Material ripple would be too loud.
///
/// On a keyboard it takes focus with Tab and is pressed with Enter or
/// Space, and while focused from the keyboard it is outlined in ink.
///
/// [focusable] false leaves it out of the Tab order, for targets the
/// keyboard reaches another way (the day cells, moved with the arrows).
/// Those are built far more often than any button (a row of seven for
/// every week that scrolls into view), so they get a lighter build: no
/// focus machinery, and a dim that is on while pressed rather than one
/// that fades, which needs no animation of its own.
class TapFade extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool selected;
  final bool focusable;

  const TapFade({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.selected = false,
    this.focusable = true,
  });

  @override
  State<TapFade> createState() => _TapFadeState();
}

class _TapFadeState extends State<TapFade> {
  bool _down = false;
  bool _focused = false;

  static const double _dimmed = 0.72;

  void _set(bool value) {
    if (_down != value && mounted) setState(() => _down = value);
  }

  void _showFocus(bool value) {
    if (_focused != value && mounted) setState(() => _focused = value);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final Widget pressable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      child: widget.focusable
          ? AnimatedOpacity(
              opacity: _down ? _dimmed : 1,
              duration: Motion.of(context, Motion.press),
              // Always the same wrapper, outline or not, so gaining focus
              // doesn't rebuild what is inside.
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: _focused
                    ? BoxDecoration(
                        border: Border.all(color: context.c.ink, width: 2),
                      )
                    : const BoxDecoration(),
                child: widget.child,
              ),
            )
          : Opacity(opacity: _down ? _dimmed : 1, child: widget.child),
    );

    return Semantics(
      button: enabled,
      selected: widget.selected,
      label: widget.semanticLabel,
      child: widget.focusable
          ? FocusableActionDetector(
              enabled: enabled,
              mouseCursor:
                  enabled ? SystemMouseCursors.click : MouseCursor.defer,
              // Only a keyboard user sees the outline; a tap or click shows
              // none.
              onShowFocusHighlight: _showFocus,
              actions: <Type, Action<Intent>>{
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    widget.onTap?.call();
                    return null;
                  },
                ),
              },
              child: pressable,
            )
          : MouseRegion(
              cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
              child: pressable,
            ),
    );
  }
}

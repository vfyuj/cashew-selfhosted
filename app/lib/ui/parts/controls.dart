import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Every press in the redesign: no splash, a slight dip, and a real button for
/// keyboards and screen readers.
class UiPress extends StatefulWidget {
  const UiPress({
    super.key,
    required this.onTap,
    required this.child,
    this.onLongPress,
    this.label,
    this.selected,
    this.toggled,
    this.radius = 20,
  });

  final VoidCallback? onTap, onLongPress;
  final Widget child;

  /// Replaces the text inside when the button is only an icon or a number.
  final String? label;
  final bool? selected, toggled;
  final double radius;

  @override
  State<UiPress> createState() => _UiPressState();
}

class _UiPressState extends State<UiPress> {
  bool _down = false, _focused = false, _hovered = false;

  void _set(bool down) {
    if (_down != down && mounted) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: widget.toggled == null,
      enabled: enabled,
      selected: widget.selected,
      toggled: widget.toggled,
      label: widget.label,
      excludeSemantics: widget.label != null,
      onTap: widget.label == null ? null : widget.onTap,
      child: FocusableActionDetector(
        enabled: enabled,
        mouseCursor:
            enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onShowFocusHighlight: (on) => setState(() => _focused = on),
        onShowHoverHighlight: (on) => setState(() => _hovered = on),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) => widget.onTap?.call()),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onTapDown: enabled ? (_) => _set(true) : null,
          onTapUp: (_) => _set(false),
          onTapCancel: () => _set(false),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 90),
            opacity: _down
                ? .65
                : _hovered && enabled
                    ? .8
                    : 1,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                border: _focused
                    ? Border.all(color: const Color(0xff9b6fc0), width: 3)
                    : null,
              ),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The circle with an icon: back, home settings, rare actions.
class UiRound extends StatelessWidget {
  const UiRound(
    this.icon, {
    super.key,
    required this.label,
    required this.onTap,
    this.size = UiShape.roundButton,
    this.color = Colors.white,
    this.ink = Colors.black,
    this.iconSize = 23,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final double size, iconSize;
  final Color color, ink;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: UiPress(
          onTap: onTap,
          label: label,
          radius: size / 2,
          child: Opacity(
            opacity: onTap == null ? .35 : 1,
            child: Container(
              width: size,
              height: size,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: Icon(icon, size: iconSize, color: ink),
            ),
          ),
        ),
      );
}

/// The one main action of a screen. On the black base it is 66 high and
/// coloured, inside a sheet 58 high and black.
class UiAction extends StatelessWidget {
  const UiAction(
    this.text, {
    super.key,
    required this.onTap,
    this.color = Colors.black,
    this.height = 58,
  });

  const UiAction.dock(this.text,
      {super.key, required this.onTap, this.color = UiColors.mint})
      : height = UiShape.actionHeight;

  final String text;
  final VoidCallback? onTap;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    // At the top of a wide page there is no black base under it.
    final top =
        height == UiShape.actionHeight && UiPlace.of(context) == UiPlace.page;
    final height_ = top ? 48.0 : height;
    final color = top ? Colors.black : this.color;
    return UiPress(
      onTap: onTap,
      radius: height_ / 2,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: onTap == null ? .25 : 1,
        child: Container(
          constraints: BoxConstraints(minHeight: height_),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(height_ / 2),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: UiText.action.copyWith(
              color:
                  color.computeLuminance() > .3 ? Colors.black : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// A text button under the main action: the way out of a question.
class UiQuietAction extends StatelessWidget {
  const UiQuietAction(this.text, {super.key, required this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => UiPress(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(text, textAlign: TextAlign.center, style: UiText.row),
        ),
      );
}

/// The switch on the black base: expense, income, transfer. The thumb follows
/// the finger. CupertinoSlidingSegmentedControl has a fixed corner radius, so
/// it cannot take this shape.
class UiSegments extends StatefulWidget {
  const UiSegments({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    required this.color,
    this.light = false,
  });

  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final Color color;

  /// On a page instead of the black base.
  final bool light;

  @override
  State<UiSegments> createState() => _UiSegmentsState();
}

class _UiSegmentsState extends State<UiSegments> {
  double? _drag;

  @override
  Widget build(BuildContext context) => Container(
        height: UiShape.actionHeight,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: widget.light ? Colors.white : UiColors.onBase,
          borderRadius: BorderRadius.circular(UiShape.actionHeight / 2),
        ),
        child: LayoutBuilder(builder: (context, box) {
          final step = box.maxWidth / widget.labels.length;
          final last = widget.labels.length - 1;
          double at(double x) => (x / step - .5).clamp(0, last.toDouble());
          return GestureDetector(
            dragStartBehavior: DragStartBehavior.down,
            onHorizontalDragUpdate: (d) =>
                setState(() => _drag = at(d.localPosition.dx)),
            onHorizontalDragEnd: (_) {
              final to = _drag?.round();
              setState(() => _drag = null);
              if (to != null && to != widget.index) widget.onChanged(to);
            },
            onHorizontalDragCancel: () => setState(() => _drag = null),
            child: Stack(children: [
              AnimatedPositioned(
                duration: _drag != null
                    ? Duration.zero
                    : UiMotion.of(context, const Duration(milliseconds: 300)),
                curve: UiMotion.curve,
                left: step * (_drag ?? widget.index),
                top: 0,
                bottom: 0,
                width: step,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  decoration: BoxDecoration(
                    color: widget.color,
                    borderRadius: BorderRadius.circular(28),
                  ),
                ),
              ),
              Row(children: [
                for (final (i, label) in widget.labels.indexed)
                  Expanded(
                    child: UiPress(
                      radius: 28,
                      selected: i == widget.index,
                      onTap: () {
                        if (i != widget.index) widget.onChanged(i);
                      },
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              style: UiText.style(
                                16,
                                bold: i == widget.index,
                                color: i == widget.index
                                    ? Colors.black
                                    : widget.light
                                        ? UiColors.muted
                                        : const Color(0xffc4c4c4),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ]),
          );
        }),
      );
}

/// A pill: a filter, a period, one of several options.
class UiChip extends StatelessWidget {
  const UiChip(
    this.text, {
    super.key,
    required this.onTap,
    this.selected = false,
    this.icon,
    this.color = UiColors.page,
    this.height = 44,
    this.empty = false,
  });

  final String text;
  final VoidCallback? onTap;
  final bool selected;
  final IconData? icon;
  final Color color;
  final double height;

  /// Nothing is chosen in it yet: an outline without a filling.
  final bool empty;

  @override
  Widget build(BuildContext context) {
    final ink = selected
        ? Colors.white
        : empty
            ? UiColors.muted
            : Colors.black;
    return UiPress(
      onTap: onTap,
      selected: selected,
      radius: height / 2,
      child: Container(
        constraints: BoxConstraints(minHeight: height),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? Colors.black
              : empty
                  ? null
                  : color,
          border: empty && !selected
              ? Border.all(color: const Color(0xffcfcfcf))
              : null,
          borderRadius: BorderRadius.circular(height / 2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: ink),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(text,
                  textAlign: TextAlign.center,
                  style: UiText.style(15, color: ink, height: 1.25)),
            ),
          ],
        ),
      ),
    );
  }
}

class UiSwitch extends StatelessWidget {
  const UiSwitch(this.on, {super.key});

  final bool on;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 54,
        height: 32,
        padding: const EdgeInsets.all(3),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        decoration: BoxDecoration(
          color: on ? Colors.black : const Color(0xffd4d4d4),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const DecoratedBox(
          decoration:
              BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: SizedBox(width: 26, height: 26),
        ),
      );
}

/// The floating "plus". A long press opens the full "Add" menu.
class UiPlus extends StatelessWidget {
  const UiPlus({
    super.key,
    required this.label,
    required this.onTap,
    this.onLongPress,
  });

  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => UiPress(
        label: label,
        radius: UiShape.plusRadius,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Container(
          width: UiShape.plusSize,
          height: UiShape.plusSize,
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(UiShape.plusRadius),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 16,
                  offset: Offset(0, 5)),
            ],
          ),
          child: const Icon(Icons.add_rounded, size: 28, color: Colors.white),
        ),
      );
}

/// The handle a row is dragged by in a reorderable list.
class UiGrip extends StatelessWidget {
  const UiGrip(this.index, {super.key});

  final int index;

  @override
  Widget build(BuildContext context) => ReorderableDragStartListener(
        index: index,
        child: const MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: SizedBox(
            width: 48,
            height: 62,
            child: Icon(Icons.drag_handle_rounded,
                size: 24, color: UiColors.faint),
          ),
        ),
      );
}

/// A rare action on the black base, above the sheet. Without [text] it is as
/// wide as it is high.
class UiRare extends StatelessWidget {
  const UiRare(this.icon,
      {super.key,
      required this.label,
      required this.onTap,
      this.text,
      this.on = false,
      this.color = UiColors.mint});

  final IconData icon;
  final String label;
  final String? text;
  final bool on;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final light = UiPlace.of(context) == UiPlace.page;
    final ink = on || light ? Colors.black : Colors.white;
    final height = light ? 48.0 : UiShape.roundButton;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: UiPress(
        onTap: onTap,
        label: label,
        selected: on ? true : null,
        radius: height / 2,
        child: Container(
          height: height,
          constraints: BoxConstraints(minWidth: height),
          padding: EdgeInsets.symmetric(horizontal: text == null ? 0 : 18),
          decoration: BoxDecoration(
            color: on
                ? color
                : light
                    ? Colors.white
                    : UiColors.onBase,
            borderRadius: BorderRadius.circular(height / 2),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: text == null ? 24 : 20, color: ink),
              if (text != null) ...[
                const SizedBox(width: 8),
                Text(text!, style: UiText.style(15, color: ink)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Rows that change places by their [UiGrip]. Every child needs a key.
class UiReorder extends StatelessWidget {
  const UiReorder({super.key, required this.children, required this.onMove});

  final List<Widget> children;
  final void Function(int from, int to) onMove;

  @override
  Widget build(BuildContext context) => ReorderableListView(
        shrinkWrap: true,
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        proxyDecorator: (child, _, __) => Material(
          elevation: 8,
          shadowColor: const Color(0x33000000),
          borderRadius: BorderRadius.circular(20),
          color: Colors.white,
          child: child,
        ),
        onReorderItem: onMove,
        children: children,
      );
}

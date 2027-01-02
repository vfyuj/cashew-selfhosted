import 'dart:math';

import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart' show RowDots;
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Where a screen stands: on a phone it takes everything, in a wide window it
/// is either the page in the middle or the layer on the right of it.
enum UiPlace {
  phone,
  page,
  side;

  static UiPlace of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<UiPlaceScope>()?.place ??
      phone;
}

class UiPlaceScope extends InheritedWidget {
  const UiPlaceScope(this.place, {super.key, required super.child});

  final UiPlace place;

  @override
  bool updateShouldNotify(UiPlaceScope old) => old.place != place;
}

/// How a window is divided. Only for what stands above the pages: inside a
/// layer [MediaQuery] already speaks of the layer.
class UiFrame {
  const UiFrame(this.width);

  UiFrame.of(BuildContext context) : this(MediaQuery.sizeOf(context).width);

  final double width;

  bool get wide => width >= UiShape.wide;

  /// Below this the navigation has no words.
  bool get words => width >= UiShape.twoColumns;
  double get nav => words ? 236 : 76;

  /// No room for the page beside a layer, so the layer covers it.
  bool get cramped => width - nav - 420 < 320;
  double get side => cramped ? width - nav : 420;
}

/// A whole page of a wide window: a title with its actions, then the content.
class UiPage extends StatelessWidget {
  const UiPage(
      {super.key,
      required this.title,
      this.actions = const [],
      this.controller,
      required this.child});

  final String title;
  final List<Widget> actions;
  final ScrollController? controller;
  final Widget child;

  /// With the margins of the boxes this makes 24 on the sides.
  static const padding = EdgeInsets.fromLTRB(16, 22, 16, 100);

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        controller: controller,
        padding: padding,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          UiPageHead(title, actions: actions),
          child,
        ]),
      );
}

class UiPageHead extends StatelessWidget {
  const UiPageHead(this.title, {super.key, this.actions = const []});

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 18),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Row(children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                    header: true, child: Text(title, style: UiText.title)),
              ),
            ),
            for (final action in actions)
              Padding(padding: const EdgeInsets.only(left: 8), child: action),
          ]),
        ),
      );
}

/// Columns of equal width, as many as fit. Each child goes to the shortest one
/// and keeps its state when the window is resized.
class UiMasonry extends MultiChildRenderObjectWidget {
  const UiMasonry({super.key, required super.children, this.least = 346});

  /// The narrowest column, with the margins of the boxes.
  final double least;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMasonry(least);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderMasonry).least = least;
}

class _MasonryData extends ContainerBoxParentData<RenderBox> {}

class _RenderMasonry extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _MasonryData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _MasonryData> {
  _RenderMasonry(this._least);

  double _least;
  set least(double value) {
    if (_least == value) return;
    _least = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _MasonryData) child.parentData = _MasonryData();
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    // One thing alone does not stretch over a page that has two columns.
    final count = max(1, min(max(childCount, 2), width ~/ _least));
    final column = width / count, heights = List.filled(count, 0.0);
    for (var child = firstChild; child != null; child = childAfter(child)) {
      var at = 0;
      for (var i = 1; i < count; i++) {
        if (heights[i] < heights[at] - .5) at = i;
      }
      child.layout(BoxConstraints.tightFor(width: column),
          parentUsesSize: true);
      (child.parentData! as _MasonryData).offset =
          Offset(column * at, heights[at]);
      heights[at] += child.size.height;
    }
    size = constraints.constrain(Size(width, heights.fold(0, max)));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

/// The actions of a row as icons when the row has room for them, otherwise the
/// three dots. [slots] are the icons in their order: what a row does not have
/// leaves a gap, so the columns stay straight.
class RowActions extends StatelessWidget {
  const RowActions(this.name, this.items,
      {super.key, required this.slots, required this.icons});

  final String name;
  final List<UiMenuItem> items;
  final List<List<IconData>> slots;
  final bool icons;

  @override
  Widget build(BuildContext context) {
    if (!icons) {
      return RowDots(name, onTap: () => showUiMenu(context, name, items));
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (final slot in slots)
        SizedBox(
          width: 36,
          height: 62,
          child: switch (
              items.where((item) => slot.contains(item.icon)).firstOrNull) {
            null => null,
            final item => Tooltip(
                message: item.enabled ? item.text : item.detail ?? item.text,
                excludeFromSemantics: true,
                child: UiPress(
                  label: '$name. ${item.text}',
                  onTap: item.enabled ? item.onTap : null,
                  child: Icon(item.icon,
                      size: 21,
                      color: item.enabled
                          ? const Color(0xff777777)
                          : const Color(0xffd0d0d0)),
                ),
              ),
          },
        ),
    ]);
  }
}

/// Anything on screen that would be lost by going elsewhere.
class UiUnsaved extends StatefulWidget {
  const UiUnsaved(
      {super.key,
      required this.changed,
      this.busy,
      this.onDrop,
      required this.child});

  final bool Function() changed;

  /// While this is true the screen cannot be left at all.
  final bool Function()? busy;
  final VoidCallback? onDrop;
  final Widget child;

  static final _open = <_UiUnsavedState>{};

  /// Whether the open layers may be closed. Asks if something would be lost.
  static Future<bool> leave(Future<bool?> Function() ask) async {
    if (_open.any((s) => s.widget.busy?.call() ?? false)) return false;
    final changed = _open.where((s) => s.widget.changed()).toList();
    if (changed.isEmpty) return true;
    if (await ask() != false) return false;
    for (final state in changed) {
      if (state.mounted) state.widget.onDrop?.call();
    }
    return true;
  }

  @override
  State<UiUnsaved> createState() => _UiUnsavedState();
}

class _UiUnsavedState extends State<UiUnsaved> {
  @override
  void initState() {
    super.initState();
    UiUnsaved._open.add(this);
  }

  @override
  void dispose() {
    UiUnsaved._open.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

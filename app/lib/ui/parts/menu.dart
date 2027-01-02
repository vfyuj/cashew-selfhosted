import 'dart:math';

import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:flutter/material.dart';

/// One line of an actions sheet.
class UiMenuItem {
  const UiMenuItem(this.text, this.onTap,
      {this.detail, this.icon, this.enabled = true});

  final String text;
  final String? detail;

  /// For the rows of wide screens, where actions are icons.
  final IconData? icon;
  final bool enabled;
  final VoidCallback onTap;
}

/// Rare actions as a sheet. It closes first, then the action runs.
Future<void> showUiMenu(
    BuildContext context, String title, List<UiMenuItem> items) async {
  final chosen = await showUiSheet<UiMenuItem>(
    context,
    title: title,
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, item) in items.indexed) ...[
          if (i > 0)
            const Divider(height: 1, thickness: 1, color: UiColors.page),
          UiPress(
            onTap: item.enabled ? () => Navigator.pop(context, item) : null,
            child: Opacity(
              opacity: item.enabled ? 1 : .4,
              child: Container(
                constraints: const BoxConstraints(minHeight: 62),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.text, style: UiText.row),
                        if (item.detail != null)
                          Text(item.detail!, style: UiText.small),
                      ],
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ],
      ],
    ),
  );
  chosen?.onTap();
}

/// One of several values, with a mark at the present one. Null: dismissed.
Future<T?> askChoice<T extends Object>(BuildContext context, String title,
        List<(T, String)> choices, T? present,
        {String? note}) =>
    showUiSheet<T>(
      context,
      title: title,
      builder: (context) => Column(children: [
        for (final (i, (value, name)) in choices.indexed) ...[
          if (i > 0)
            const Divider(height: 1, thickness: 1, color: UiColors.page),
          UiPress(
            selected: value == present,
            onTap: () => Navigator.pop(context, value),
            child: Container(
              constraints: const BoxConstraints(minHeight: 58),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Row(children: [
                Expanded(child: Text(name, style: UiText.row)),
                if (value == present)
                  const Icon(Icons.check_rounded,
                      size: 24, color: Colors.black),
              ]),
            ),
          ),
        ],
        if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 10, 6, 0),
            child: Text(note, style: UiText.small),
          ),
      ]),
    );

/// A category, subcategory or "add" choice: picture above, name below.
class UiTile extends StatelessWidget {
  const UiTile({
    super.key,
    required this.name,
    required this.picture,
    required this.color,
    required this.onTap,
    this.badge,
    this.badgeLabel,
  });

  final String name;
  final Widget picture;
  final Color color;
  final VoidCallback? onTap;
  final String? badge, badgeLabel;

  /// Small enough for the longest word to stay whole.
  TextStyle _fitting(BuildContext context) {
    final style = UiText.style(14, height: 1.15);
    final width = _ColumnWidth.of(context);
    if (width == null) return style;
    final words = TextPainter(
      text: TextSpan(text: name.split(' ').join('\n'), style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final part = (width - 24.5) / words.width;
    words.dispose();
    return part >= 1 ? style : style.copyWith(fontSize: 14 * max(part, .6));
  }

  @override
  Widget build(BuildContext context) => UiPress(
        onTap: onTap,
        radius: 24,
        label: badgeLabel == null ? null : '$name, $badgeLabel',
        child: Container(
          constraints: BoxConstraints(
              minHeight: MediaQuery.sizeOf(context).height <= 800 ? 88 : 104),
          padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(24)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  picture,
                  if (badge != null)
                    Transform.translate(
                      offset: const Offset(0, -2),
                      child: Container(
                        constraints:
                            const BoxConstraints(minWidth: 24, minHeight: 24),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                            color: const Color(0xa6ffffff),
                            borderRadius: BorderRadius.circular(12)),
                        child: Text(badge!, style: UiText.style(13)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _fitting(context)),
            ],
          ),
        ),
      );
}

/// Three equal columns whose rows are as high as their tallest tile.
class UiGrid extends StatelessWidget {
  const UiGrid(
      {super.key, required this.children, this.columns = 3, this.gap = 6});

  final List<Widget> children;
  final int columns;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => _ColumnWidth(
          (box.maxWidth - gap * (columns - 1)) / columns,
          child: Column(children: [
            for (var i = 0; i < children.length; i += columns)
              Padding(
                padding: EdgeInsets.only(top: i == 0 ? 0 : gap),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = i; j < i + columns; j++) ...[
                        if (j > i) SizedBox(width: gap),
                        Expanded(
                            child: j < children.length
                                ? children[j]
                                : const SizedBox.shrink()),
                      ],
                    ],
                  ),
                ),
              ),
          ]),
        ),
      );
}

class _ColumnWidth extends InheritedWidget {
  const _ColumnWidth(this.width, {required super.child});

  final double width;

  static double? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ColumnWidth>()?.width;

  @override
  bool updateShouldNotify(_ColumnWidth old) => old.width != width;
}

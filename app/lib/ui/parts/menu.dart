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
        for (final item in items)
          UiPress(
            onTap: item.enabled ? () => Navigator.pop(context, item) : null,
            child: Opacity(
              opacity: item.enabled ? 1 : .4,
              child: Container(
                constraints: const BoxConstraints(minHeight: 62),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(children: [
                  if (item.icon != null) ...[
                    Icon(item.icon, size: 24),
                    const SizedBox(width: 16),
                  ],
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
    ),
  );
  chosen?.onTap();
}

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
                  style: UiText.style(14, height: 1.15)),
            ],
          ),
        ),
      );
}

/// Three equal columns whose rows are as high as their tallest tile.
class UiGrid extends StatelessWidget {
  const UiGrid({super.key, required this.children, this.columns = 3});

  final List<Widget> children;
  final int columns;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (var i = 0; i < children.length; i += columns)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + columns; j++) ...[
                    if (j > i) const SizedBox(width: 6),
                    Expanded(
                        child: j < children.length
                            ? children[j]
                            : const SizedBox.shrink()),
                  ],
                ],
              ),
            ),
          ),
      ]);
}

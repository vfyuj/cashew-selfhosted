import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// Which blocks the home page shows and in what order. Personal, and separate
/// for phones and wide screens.
class HomeSettings extends StatefulWidget {
  const HomeSettings({super.key, this.wide = false});

  final bool wide;

  @override
  State<HomeSettings> createState() => _HomeSettingsState();
}

class _HomeSettingsState extends State<HomeSettings> {
  late final _on = homeBlocks(wide: widget.wide).toSet();

  /// Shown blocks in their order, then the rest.
  late final _all = [
    ..._on,
    for (final block in HomeBlock.values)
      if (!_on.contains(block)) block
  ];

  Future<void> _save() => uiSetting(
      context,
      () => updateSettings(
            widget.wide ? 'homeBlocksWide' : 'homeBlocks',
            [
              for (final block in _all)
                if (_on.contains(block)) block.name
            ],
            updateGlobalState: true,
          ));

  @override
  Widget build(BuildContext context) => UiLayer(
        title: 'ui-home-page'.tr(),
        dock: UiAction.dock('done'.tr(), onTap: () => Navigator.pop(context)),
        child: UiBox(children: [
          UiRow(
            leading: const UiIconDisc(asset: 'wallet.png'),
            title: 'ui-accounts'.tr(),
            subtitle: 'ui-set-up-accounts'.tr(),
            trailing: const UiIconDisc(
                icon: Icons.edit_rounded,
                color: Colors.black,
                ink: Colors.white,
                size: 48),
            onTap: () => UiGo.accounts(context),
          ),
          ReorderableListView(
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
            onReorderItem: (from, to) {
              setState(() => _all.insert(to, _all.removeAt(from)));
              _save();
            },
            children: [
              for (final (i, block) in _all.indexed)
                Row(key: ValueKey(block), children: [
                  Expanded(
                    child: UiRow(
                      leading: UiIconDisc(
                        asset: '${block.icon}.png',
                        color: _on.contains(block)
                            ? UiColors.mint
                            : UiColors.page,
                      ),
                      title: (block == HomeBlock.recent
                              ? 'ui-transactions'
                              : block.title)
                          .tr(),
                      subtitle: '${block.title}-about'.tr(),
                      toggled: _on.contains(block),
                      onTap: () {
                        setState(() => _on.contains(block)
                            ? _on.remove(block)
                            : _on.add(block));
                        _save();
                      },
                    ),
                  ),
                  UiGrip(i),
                ]),
            ],
          ),
        ]),
      );
}

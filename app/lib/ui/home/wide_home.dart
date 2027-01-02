import 'dart:math';

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart';
import 'package:cashew_selfhosted/ui/home/home.dart';
import 'package:cashew_selfhosted/ui/home/home_settings.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// The home page of a wide window: whole cards in a row, blocks in columns.
class WideHome extends StatelessWidget {
  const WideHome({super.key});

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final name = (appStateSettings['username'] as String? ?? '').trim();
    final hello = UiHome.greeting(ledger.now);
    final accounts = ledger.homeAccounts;
    return UiPage(
      title: name.isEmpty ? hello : '$hello, $name',
      actions: [
        UiRound(Icons.dashboard_customize_outlined,
            label: 'ui-set-up-home'.tr(),
            onTap: () => UiGo.layer(context, const HomeSettings(wide: true))),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          child: LayoutBuilder(builder: (context, box) {
            final count =
                max(1, min(accounts.length, (box.maxWidth + 10) ~/ 178));
            final width = min(340.0, (box.maxWidth - 10 * (count - 1)) / count);
            return Wrap(spacing: 10, runSpacing: 10, children: [
              for (final account in accounts)
                SizedBox(
                  key: ValueKey(account.walletPk),
                  width: width.floorToDouble(),
                  height: width / UiShape.cardRatio,
                  child: _SmallCard(
                      account,
                      ledger.money(ledger.balanceOf(account.walletPk),
                          currency: account.currency)),
                ),
            ]);
          }),
        ),
        UiMasonry(children: [
          for (final block in homeBlocks(wide: true))
            KeyedSubtree(
              key: ValueKey(block),
              child: block == HomeBlock.recent
                  ? const RecentBlock(rows: 8)
                  : block.build(context),
            ),
        ]),
      ]),
    );
  }
}

class _SmallCard extends StatelessWidget {
  const _SmallCard(this.account, this.balance);

  final TransactionWallet account;
  final String balance;

  @override
  Widget build(BuildContext context) {
    final tone = Ledger.of(context).accountTone(account);
    return UiPress(
      radius: UiShape.accountRadius,
      onTap: () => UiGo.account(context, account),
      child: MediaQuery.withNoTextScaling(
        child: CustomPaint(
          painter: RayPainter(tone, radius: UiShape.accountRadius),
          child: LayoutBuilder(builder: (context, box) {
            final w = box.maxWidth;
            return Stack(children: [
              Positioned(
                left: w * .07,
                top: w * .065,
                right: w * .07,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(balance,
                        softWrap: false,
                        style: UiText.style(w * .125,
                            bold: true,
                            height: 1.1,
                            tracking: -.035,
                            color: tone.ink)),
                  ),
                ),
              ),
              Positioned(
                left: w * .07,
                right: w * .07,
                top: w * .225,
                child: Text(account.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.style(max(14, w * .06),
                        height: 1.25, color: tone.ink)),
              ),
              Positioned(
                right: w * .06,
                bottom: w * .05,
                child: UiPicture(asset: account.iconName, size: w * .16),
              ),
            ]);
          }),
        ),
      ),
    );
  }
}

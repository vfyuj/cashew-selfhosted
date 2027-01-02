import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart';
import 'package:cashew_selfhosted/ui/home/deck.dart';
import 'package:cashew_selfhosted/ui/home/home_settings.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

class UiHome extends StatelessWidget {
  const UiHome({super.key});

  static String greeting(DateTime now) => switch (now.hour) {
        >= 5 && < 12 => 'greetings-morning-1'.tr(),
        >= 12 && < 18 => 'greetings-afternoon-1'.tr(),
        _ => 'greetings-evening-1'.tr(),
      };

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final ledger = Ledger.of(context), size = box.biggest;
        final low = MediaQuery.sizeOf(context).height <= 800;
        final name = (appStateSettings['username'] as String? ?? '').trim();
        final hello = greeting(ledger.now);
        return Stack(children: [
          DeckScroll(
            size: size,
            top: uiTopInset(context),
            headerHeight: low ? 76 : 94,
            header: _Header(
              name.isEmpty ? hello : '$hello,${low ? ' ' : '\n'}$name',
              low: low,
            ),
            accounts: ledger.homeAccounts,
            onAccount: (account) => UiGo.account(context, account),
            onArrange: () => UiGo.accounts(context),
            below: HomeBlocks(blocks: homeBlocks(wide: false)),
          ),
          const _TopFade(),
        ]);
      });
}

/// Rows slide under the status bar, so the page colour covers it.
class _TopFade extends StatelessWidget {
  const _TopFade();

  @override
  Widget build(BuildContext context) => Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: uiTopInset(context) - 4,
        child: const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [.82, 1],
                colors: [UiColors.page, Color(0x00f2f2f2)],
              ),
            ),
          ),
        ),
      );
}

class _Header extends StatelessWidget {
  const _Header(this.text, {required this.low});

  final String text;
  final bool low;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 16, 14),
        child: Row(children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 1.4),
                child: Semantics(
                  header: true,
                  child: Text(text,
                      style: UiText.style(low ? 27 : 33,
                          bold: true, height: 1.12, tracking: -.03)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          UiRound(
            Icons.dashboard_customize_outlined,
            label: 'ui-set-up-home'.tr(),
            onTap: () => Navigator.push(
                context, uiLayerRoute((_) => const HomeSettings())),
          ),
        ]),
      );
}

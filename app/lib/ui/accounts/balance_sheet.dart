import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// Asks what [account] really has. The balance [before] stays in sight next to
/// the new one, with the difference under them. Null means it was dismissed.
Future<double?> askBalance(
    BuildContext context, TransactionWallet account, double before) {
  final ledger = Ledger.read(context), currency = account.currency ?? 'usd';
  final digits = ledger.digitsOf(currency), decimals = digits < 2 ? 2 : digits;
  final tone = UiTone.parse(account.colour);
  String money(double amount, {bool plus = false}) =>
      ledger.money(amount, currency: currency, plus: plus);
  var input = CalculatorInput(before < 0 ? '−' : '', signed: true);
  return showUiSheet<double>(
    context,
    title: 'ui-fix-balance'.tr(),
    builder: (_) => StatefulBuilder(builder: (context, setState) {
      final now = input.value(decimals: decimals), difference = now - before;
      void done() => Navigator.pop(context, now);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(account.name, textAlign: TextAlign.center, style: UiText.small),
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            label: '${money(before)} → ${money(now)}, '
                '${'ui-difference'.tr(args: [money(difference, plus: true)])}',
            excludeSemantics: true,
            child: MediaQuery.withNoTextScaling(
              child: Column(children: [
                SizedBox(
                  height: 44,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(children: [
                      Text(money(before),
                          style: UiText.style(34, color: UiColors.muted)),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 10),
                        child: Icon(Icons.arrow_forward_rounded, size: 26),
                      ),
                      Text(money(now), style: UiText.style(34, bold: true)),
                    ]),
                  ),
                ),
                const SizedBox(height: 4),
                Text(money(difference, plus: true),
                    style: UiText.style(20,
                        bold: true,
                        color: money(difference.abs()) == money(0)
                            ? UiColors.muted
                            : difference < 0
                                ? UiColors.red
                                : const Color(0xff12874a))),
                SizedBox(
                  height: 22,
                  child: input.isExpression
                      ? FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(input.text,
                              style: UiText.style(14, color: UiColors.muted)))
                      : null,
                ),
              ]),
            ),
          ),
          UiRow(
            title: 'ui-negative-amount'.tr(),
            toggled: input.isNegative,
            onTap: () =>
                setState(() => input = input.negated(decimals: decimals)),
          ),
          UiKeypad(
            input: input,
            color: tone.ink == Colors.white ? UiColors.mint : tone.color,
            decimals: decimals,
            onChanged: (next) => setState(() => input = next),
            onDone: done,
          ),
          const SizedBox(height: 10),
          UiAction('ui-save'.tr(), onTap: done),
        ],
      );
    }),
  );
}

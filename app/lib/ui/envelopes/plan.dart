import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/amount_sheet.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/widgets.dart';

/// Asks for the plan of [category] in [month] and saves it. The sum stays in
/// the currency it was typed in, so a rate never rounds it again.
Future<void> askPlan(
    BuildContext context, TransactionCategory category, DateTime month) async {
  final ledger = Ledger.read(context);
  final current = ledger.plan.resolvedEnvelopeFor(category.categoryPk, month);
  final wallet = current?.walletFk ?? ledger.mainWalletPk;
  final currency = ledger.currencyOf(wallet);
  final used = ledger.usedIn(category, month);
  final result = await askAmount(
    context,
    title: 'ui-plan-for'.tr(args: [
      category.name,
      // Inside a phrase the month is written as the language writes it.
      DateFormat(
              month.year == ledger.now.year ? 'LLLL' : 'LLLL y', ledger.locale)
          .format(month),
    ]),
    initial: current?.amount ?? 0,
    currency: currency,
    currencies: {
      currency,
      ledger.mainCurrency,
      for (final w in ledger.accounts) w.currency ?? ledger.mainCurrency,
    }.toList(),
    color: ledger.toneOf(category).color,
    note: (amount, typed) {
      if (category.income) {
        return 'ui-plan-received'.tr(args: [ledger.money(used)]);
      }
      final left = ledger.convert(amount, typed, ledger.mainCurrency) - used;
      return (left < 0 ? 'ui-plan-over' : 'ui-plan-left')
          .tr(args: [ledger.money(left.abs())]);
    },
  );
  if (result == null || !context.mounted) return;
  final (amount, typed) = result;
  final same = typed == currency;
  if (same && amount == (current?.amount ?? 0)) return;
  await uiCommit(
      context,
      () => database.createOrUpdateCategoryEnvelope(newCategoryEnvelope(
            categoryPk: category.categoryPk,
            periodStart: month,
            amount: amount,
            walletPk: same
                ? wallet
                : ledger.allAccounts
                    .firstWhere((w) =>
                        (w.currency ?? ledger.mainCurrency) == typed &&
                        !ledger.archivedWallets.contains(w.walletPk))
                    .walletPk,
          )));
}

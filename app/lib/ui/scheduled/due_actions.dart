import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart' show Every;
import 'package:cashew_selfhosted/ui/record/record_page.dart'
    show AccountPicker, deleteTransaction;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// "every month", or nothing for a single payment.
String? everyText(Transaction t) => isRepeating(t) && t.reoccurrence != null
    ? Every(t.periodLength ?? 1, t.reoccurrence!).label
    : null;

/// The row as the database has it now: the one on screen may be older.
Future<Transaction> _stored(Transaction t) =>
    database.getTransactionFromPk(t.transactionPk);

/// What can be done with a payment that has not happened yet.
Future<void> showDueMenu(BuildContext context, Transaction t) {
  final ledger = Ledger.read(context);
  final root = Navigator.of(context).context;
  return showUiMenu(context, ledger.titleOf(t), [
    UiMenuItem('ui-edit'.tr(), () => UiGo.transaction(context, t),
        detail: 'ui-edit-due-about'.tr(), icon: Icons.edit_outlined),
    UiMenuItem(
        (isRepeating(t) ? 'ui-skip-once' : 'ui-skip').tr(),
        () => uiCommit(context, () => skipDue(t),
            done: 'ui-skipped'.tr(),
            onUndo: () =>
                uiCommit(root, () async => returnSkipped(await _stored(t)))),
        detail: 'ui-skip-about'.tr(),
        icon: Icons.redo_rounded),
    if (isRepeating(t))
      UiMenuItem('ui-stop-repeating'.tr(), () {
        final pair = ledger.pairOf(t);
        // The side another one points at comes back first.
        final sides = [t, if (pair != null) pair]..sort((a, b) =>
            (a.pairedTransactionFk == null ? 0 : 1) -
            (b.pairedTransactionFk == null ? 0 : 1));
        uiCommit(context, () => deleteWithSides([t]),
            done: 'ui-stopped'.tr(),
            onUndo: () => uiCommit(root, () => restoreDeleted(sides)));
      }, detail: 'ui-stop-about'.tr(), icon: Icons.block_rounded)
    else
      UiMenuItem('ui-delete'.tr(), () => deleteTransaction(context, t),
          icon: Icons.delete_outline_rounded),
  ]);
}

/// Settles a payment after a look at the sum and the account.
Future<void> askPay(BuildContext context, Transaction t) async {
  final ledger = Ledger.read(context);
  final pair = ledger.pairOf(t);
  final root = Navigator.of(context).context;
  final archived = ledger.archivedWallets.contains(t.walletFk);
  var wallet = archived ? ledger.mainWalletPk : t.walletFk;
  final verb = pair != null
      ? 'ui-move'
      : t.income
          ? 'ui-receive'
          : 'ui-pay';
  final sure = await showUiSheet<bool>(
    context,
    title: ledger.titleOf(t),
    builder: (_) => StatefulBuilder(builder: (context, setState) {
      final ledger = Ledger.of(context);
      final from = ledger.currencyOf(t.walletFk),
          to = ledger.currencyOf(wallet);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
                ledger.money(ledger.convert(t.amount.abs(), from, to),
                    currency: to),
                style:
                    UiText.style(50, bold: true, height: 1.15, tracking: -.04)),
          ),
          const SizedBox(height: 8),
          if (pair != null)
            Text(
                '${ledger.walletsByPk[t.walletFk]?.name ?? ''} → '
                '${ledger.walletsByPk[pair.walletFk]?.name ?? ''}',
                textAlign: TextAlign.center,
                style: UiText.small)
          else
            AccountPicker(
                inset: 4,
                selected: wallet,
                onPick: (pk) => setState(() => wallet = pk)),
          const SizedBox(height: 12),
          UiAction(verb.tr(), onTap: () => Navigator.pop(context, true)),
        ],
      );
    }),
  );
  if (sure != true || !context.mounted) return;
  await uiCommit(
    context,
    () => payDue(t, walletPk: pair == null ? wallet : null),
    done: (pair != null
            ? 'ui-moved'
            : t.income
                ? 'ui-got'
                : 'ui-paid')
        .tr(),
    onUndo: () => uiCommit(root, () async => undoPayment(await _stored(t)),
        done: 'ui-payment-undone'.tr()),
  );
}

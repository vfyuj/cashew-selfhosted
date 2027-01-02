import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/struct/loanActions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/loans/loans.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart'
    show CardHead, deleteTransaction;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// One loan: how much is left, and every payment.
class LoanPage extends StatelessWidget {
  const LoanPage(this.loanKey, {super.key});

  final String loanKey;

  @override
  Widget build(BuildContext context) => WhileExists(
        find: (ledger) =>
            ledger.loans.where((l) => l.key == loanKey).firstOrNull,
        builder: _page,
      );

  Widget _page(BuildContext context, LoanLine line) {
    final ledger = Ledger.of(context);
    final records = [
      if (line.single != null)
        line.single!
      else
        for (final t in ledger.transactions)
          if (t.objectiveLoanFk == loanKey) t
    ];
    String money(double x) => ledger.money(x, currency: line.currency);
    final color = loanColor(line.lent);
    return UiLayer(
      rare: [
        UiRare(Icons.more_horiz_rounded,
            text: 'ui-actions'.tr(),
            label: 'ui-actions'.tr(),
            onTap: () => showUiMenu(
                context, line.nameIn(ledger), _actions(context, line))),
      ],
      dock: line.forgiven
          ? UiAction.dock('ui-open-again'.tr(),
              color: color,
              onTap: () => uiCommit(
                  context, () => closeObjective(loanKey, closed: false)))
          : line.closed
              ? null
              : UiAction.dock(
                  (line.lent ? 'ui-record-return' : 'ui-record-payment').tr(),
                  color: color,
                  onTap: () => UiGo.loanPayment(context, loanKey)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: RayCard(
              tone: UiTone.of(color),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  CardHead(
                    picture: line.disc(ledger,
                        color: const Color(0x8cffffff), size: 50),
                    title: line.nameIn(ledger),
                    detail:
                        (line.lent ? 'ui-owed-to-you' : 'ui-your-loan').tr(),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                          line.forgiven
                              ? 'ui-forgiven'.tr()
                              : line.closed
                                  ? 'ui-repaid'.tr()
                                  : money(line.left),
                          style: UiText.style(62,
                              bold: true, height: 1.1, tracking: -.045)),
                    ),
                  ),
                  ScaleText(
                    '${(line.lent ? 'ui-came-back' : 'ui-paid-back').tr()} '
                        '${money(line.back)}',
                    'ui-of'.tr(args: [money(line.total)]),
                    value: line.total == 0 ? 0 : line.back / line.total,
                  ),
                ],
              ),
            ),
          ),
          UiBox(title: 'ui-payments'.tr(), children: [
            if (records.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 12),
                child: Text('ui-no-payments-yet'.tr(),
                    style:
                        UiText.body.copyWith(color: const Color(0xff555555))),
              ),
            for (final t in records)
              UiRow(
                key: ValueKey(t.transactionPk),
                leading: line.disc(ledger, color: color),
                title: line.single != null
                    ? (line.lent ? 'ui-lent' : 'ui-borrowed').tr()
                    : ledger.loanWord(t),
                subtitle: ledger.dayOf(t.dateCreated),
                trailing: Text(ledger.moneyOf(t), style: UiText.bodyBold),
                onTap: () => line.single != null
                    ? UiGo.transaction(context, t)
                    : UiGo.loanPayment(context, loanKey, record: t),
              ),
          ]),
        ],
      ),
    );
  }

  List<UiMenuItem> _actions(BuildContext context, LoanLine line) {
    final ledger = Ledger.read(context);
    final name = line.nameIn(ledger);
    return [
      UiMenuItem(
          'ui-edit'.tr(),
          () => line.single != null
              ? UiGo.transaction(context, line.single!)
              : UiGo.editLoan(context, line.loan!),
          icon: Icons.edit_outlined),
      if (!line.closed && line.left > 0)
        UiMenuItem('ui-forgive'.tr(), () => _forgive(context, line, name),
            detail: 'ui-balances-stay'.tr(), icon: Icons.favorite_border),
      UiMenuItem('ui-delete'.tr(), () => _delete(context, line, name),
          detail: 'ui-with-payments'.tr(), icon: Icons.delete_outline_rounded),
    ];
  }

  Future<void> _forgive(BuildContext context, LoanLine line, String name) =>
      uiCommit(
        context,
        () => database.transaction(() async {
          if (line.single != null) {
            await splitSingleLoan(line.single!, name: name);
          }
          await closeObjective(loanKey, closed: true);
        }),
        done: 'ui-forgiven'.tr(),
        onUndo: () =>
            uiCommit(context, () => closeObjective(loanKey, closed: false)),
      );

  Future<void> _delete(BuildContext context, LoanLine line, String name) async {
    if (line.single != null) {
      await deleteTransaction(context, line.single!);
      return;
    }
    await askDeleteLoan(context, line.loan!);
  }
}

/// True once the loan is gone.
Future<bool> askDeleteLoan(BuildContext context, Objective loan) async {
  final keep = await askUi(
    context,
    title: 'ui-delete-one'.tr(args: [loan.name]),
    message: 'ui-delete-loan-about'.tr(),
    confirm: 'ui-keep'.tr(),
    alternative: 'ui-delete'.tr(),
  );
  if (keep != false || !context.mounted) return false;
  return uiCommit(context, () async {
    await deleteUnusedFiles(await deleteLoan(loan));
  }, done: 'ui-deleted'.tr());
}

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart'
    show balanceCorrectionCategoryPk;
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/struct/loanActions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/loans/loan_page.dart';
import 'package:cashew_selfhosted/ui/loans/loans.dart';
import 'package:cashew_selfhosted/ui/parts/amount_sheet.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/date_wheel.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart'
    show AccountPicker, BigSumText, CardHead, deleteTransaction;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// One payment on a loan, new or already recorded: sum, day and account.
class LoanPaymentPage extends StatefulWidget {
  const LoanPaymentPage(this.loanKey,
      {super.key, this.record, this.fromLoan = true});

  final String loanKey;
  final Transaction? record;

  /// Opened from the loan itself, so there is no need to offer the way to it.
  final bool fromLoan;

  @override
  State<LoanPaymentPage> createState() => _LoanPaymentPageState();
}

class _LoanPaymentPageState extends State<LoanPaymentPage> {
  late final _record = widget.record;
  final _key = uuid.v4();

  /// In the loan's currency.
  late double _amount;
  late final double _was;
  late String _wallet;
  late DateTime _date;

  @override
  void initState() {
    super.initState();
    final ledger = Ledger.read(context);
    final line = _line(ledger)!;
    _wallet = _record?.walletFk ?? ledger.mainWalletPk;
    _date = _record?.dateCreated ?? ledger.now;
    _was = _record == null
        ? 0
        : ledger
            .convert(_record!.amount, ledger.currencyOf(_wallet), line.currency)
            .abs();
    _amount = _record == null ? line.left : _was;
  }

  LoanLine? _line(Ledger ledger) =>
      ledger.loans.where((l) => l.key == widget.loanKey).firstOrNull;

  bool get _changed =>
      _record != null &&
      (_amount != _was ||
          _wallet != _record!.walletFk ||
          _date != _record!.dateCreated);

  /// True when this record is the loan itself and not a payment on it.
  bool _gives(LoanLine line) =>
      _record != null && _record!.income != line.lent;

  /// What a payment can be at most.
  double _most(LoanLine line) =>
      line.left + (_record != null && _record!.paid ? _was : 0);

  Future<void> _sum(LoanLine line) async {
    final gives = _gives(line), most = _most(line);
    final answer = await askAmount(
      context,
      title: (gives
              ? 'ui-loan-sum'
              : line.lent
                  ? 'ui-how-much-back'
                  : 'ui-how-much-paid')
          .tr(),
      initial: _amount,
      currency: line.currency,
      color: loanColor(line.lent),
      note: gives
          ? null
          : (amount, _) => 'ui-plan-left'.tr(args: [
                Ledger.read(context).money(
                    (most - amount).clamp(0, double.infinity),
                    currency: line.currency)
              ]),
    );
    if (answer == null || !mounted) return;
    setState(() => _amount =
        gives || answer.$1 <= most ? answer.$1 : most);
  }

  Future<void> _pickDate() async {
    final day = await pickUiDate(context,
        title: 'ui-date'.tr(),
        initial: _date,
        now: Ledger.read(context).now);
    if (day != null && mounted) setState(() => _date = day);
  }

  Future<void> _save(LoanLine line) async {
    final ledger = Ledger.read(context);
    final old = _record;
    final income = _gives(line) ? !line.lent : line.lent;
    final sum = old != null && _amount == _was && _wallet == old.walletFk
        ? old.amount.abs()
        : ledger.convert(_amount, line.currency, ledger.currencyOf(_wallet));
    // Payments follow the category this loan already uses, if it uses one.
    final category = old?.categoryFk ??
        ledger.transactions
            .where((t) =>
                t.objectiveLoanFk == widget.loanKey && t.income == income)
            .firstOrNull
            ?.categoryFk ??
        balanceCorrectionCategoryPk;
    final end = DateTime(
        ledger.now.year, ledger.now.month, ledger.now.day, 23, 59, 59);
    final paid = !_date.isAfter(end);
    final row = (old ??
            Transaction(
              transactionPk: _key,
              name: '',
              amount: 0,
              note: '',
              categoryFk: category,
              walletFk: _wallet,
              dateCreated: _date,
              income: income,
              paid: paid,
              skipPaid: false,
            ))
        .copyWith(
      amount: income ? sum : -sum,
      walletFk: _wallet,
      dateCreated: _date,
      paid: paid,
      type: paid
          ? const Value.absent()
          : const Value(TransactionSpecialType.upcoming),
      objectiveLoanFk: Value(widget.loanKey),
    );
    final saved = await uiCommit(
        context,
        () => database.transaction(() async {
              if (category == balanceCorrectionCategoryPk) {
                await ensureCorrectionCategory('balance-correction'.tr());
              }
              if (line.single != null) {
                await splitSingleLoan(line.single!, name: line.nameIn(ledger));
              }
              await database.createOrUpdateTransaction(row);
            }));
    if (saved && mounted) Navigator.pop(context);
  }

  Future<void> _delete(LoanLine line) async {
    final records = Ledger.read(context)
        .transactions
        .where((t) => t.objectiveLoanFk == widget.loanKey);
    // Without its only record there is no loan.
    final gone = _gives(line) && line.loan!.amount == 0 && records.length == 1
        ? await askDeleteLoan(context, line.loan!)
        : await deleteTransaction(context, _record!);
    if (gone && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => UiDraftGuard(
        changed: _changed,
        builder: (context, back) => WhileExists(
          find: _line,
          builder: (context, line) => _form(context, line, back),
        ),
      );

  Widget _form(BuildContext context, LoanLine line, VoidCallback back) {
    final ledger = Ledger.of(context);
    final color = loanColor(line.lent), gives = _gives(line);
    final sum = ledger.money(_amount, currency: line.currency);
    return UiLayer(
      onBack: back,
      rare: [
        if (!widget.fromLoan)
          UiRare(Icons.person_rounded,
              text: 'ui-to-loan'.tr(),
              label: 'ui-to-loan'.tr(),
              onTap: () => UiGo.loan(context, widget.loanKey)),
        if (_record != null)
          UiRare(Icons.delete_outline_rounded,
              label: 'ui-delete'.tr(), onTap: () => _delete(line)),
      ],
      dock: UiAction.dock((_record == null ? 'ui-record' : 'ui-save').tr(),
          color: color, onTap: _amount > 0 ? () => _save(line) : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: RayCard(
              tone: UiTone.of(color),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  CardHead(
                    picture: line.disc(ledger,
                        color: const Color(0x8cffffff), size: 50),
                    title: line.nameIn(ledger),
                    detail: (gives
                            ? (line.lent ? 'ui-lent' : 'ui-borrowed')
                            : line.lent
                                ? 'ui-loan-return'
                                : 'ui-loan-payment')
                        .tr(),
                  ),
                  const SizedBox(height: 8),
                  UiPress(
                    onTap: () => _sum(line),
                    label: '${'ui-amount'.tr()}: $sum',
                    child: BigSumText(sum),
                  ),
                  const SizedBox(height: 8),
                  UiChip(ledger.dayOf(_date),
                      icon: Icons.calendar_today_rounded,
                      color: Colors.white,
                      onTap: _pickDate),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          AccountPicker(
              selected: _wallet,
              onPick: (pk) => setState(() => _wallet = pk)),
        ],
      ),
    );
  }
}

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/loanActions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/loans/loans.dart';
import 'package:cashew_selfhosted/ui/parts/amount_sheet.dart';
import 'package:cashew_selfhosted/ui/parts/appearance_picker.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart'
    show AccountPicker;
import 'package:cashew_selfhosted/ui/record/sheets.dart' show pickCategory;
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// A new loan with the money that moved at once, or an old one's name, sum and
/// picture.
class LoanForm extends StatefulWidget {
  const LoanForm({super.key, this.loan, this.lent = false});

  final Objective? loan;
  final bool lent;

  @override
  State<LoanForm> createState() => _LoanFormState();
}

class _LoanFormState extends State<LoanForm> {
  late final _old = widget.loan;
  final _key = uuid.v4(), _recordKey = uuid.v4();
  late final _name = TextEditingController(text: _old?.name ?? '')
    ..addListener(() => setState(() {}));
  late UiIconChoice _icon =
      (asset: _old?.iconName ?? 'loan.png', emoji: _old?.emojiIconName);
  late bool _lent = _old?.income ?? widget.lent;
  late double _total;
  late final double _was;
  late String _currency, _wallet;
  bool _touched = false;

  @override
  void initState() {
    super.initState();
    final ledger = Ledger.read(context);
    final line = _old == null
        ? null
        : ledger.loans.firstWhere((l) => l.key == _old!.objectivePk);
    _was = _total = line?.total ?? 0;
    _wallet = ledger.mainWalletPk;
    _currency = line?.currency ?? ledger.mainCurrency;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _edit(VoidCallback change) => setState(() {
        change();
        _touched = true;
      });

  Future<void> _save() async {
    // The money that moves now is a transaction like any other.
    final category = _old != null
        ? null
        : await pickCategory(context,
            title: 'ui-category'.tr(), income: !_lent);
    if (!mounted || _old == null && category == null) return;
    final ledger = Ledger.read(context);
    final name = _name.text.trim(), old = _old;
    final now = ledger.now;
    var loan = (old ??
            Objective(
              objectivePk: _key,
              type: ObjectiveType.loan,
              name: name,
              amount: 0,
              order: 0,
              dateCreated: now,
              income: _lent,
              archived: false,
              walletFk: ledger.accounts
                  .firstWhere((w) => ledger.currencyOf(w.walletPk) == _currency)
                  .walletPk,
            ))
        .copyWith(
      name: name,
      iconName: Value(_icon.asset),
      emojiIconName: Value(_icon.emoji),
    );
    Transaction? record;
    if (old != null && _total != _was) {
      final given = [
        for (final t in ledger.transactions)
          if (t.objectiveLoanFk == old.objectivePk && t.income != old.income) t
      ];
      if (old.amount == 0 && given.length == 1) {
        // The loan is its one record, so that is what was wrong.
        final sum = ledger.convert(
            _total, _currency, ledger.currencyOf(given.single.walletFk));
        record = given.single.copyWith(amount: old.income ? -sum : sum);
      } else {
        loan = loan.copyWith(amount: old.amount + _total - _was);
      }
    }
    final saved = await uiCommit(
        context,
        () => old == null
            ? addLoan(
                loan: loan,
                recordPk: _recordKey,
                walletPk: _wallet,
                sum: ledger.convert(
                    _total, _currency, ledger.currencyOf(_wallet)),
                categoryPk: category!.$1.categoryPk,
                subcategoryPk: category.$2)
            : database.transaction(() async {
                await saveObjective(loan, isNew: false);
                if (record != null) {
                  await database.createOrUpdateTransaction(record);
                }
              }));
    if (saved && mounted) uiClose(context);
  }

  Future<void> _sum() async {
    final ledger = Ledger.read(context);
    final answer = await askAmount(
      context,
      title: 'ui-loan-sum'.tr(),
      initial: _total,
      currency: _currency,
      currencies: _old != null
          ? const []
          : {
              _currency,
              for (final w in ledger.accounts) ledger.currencyOf(w.walletPk)
            }.toList(),
      color: loanColor(_lent),
    );
    if (answer == null || !mounted) return;
    _edit(() {
      _total = answer.$1;
      _currency = answer.$2;
    });
  }

  @override
  Widget build(BuildContext context) => UiDraftGuard(
        changed: _touched || _name.text.trim() != (_old?.name ?? ''),
        builder: (context, back) => _form(context, back),
      );

  Widget _form(BuildContext context, VoidCallback back) {
    final color = loanColor(_lent);
    return UiLayer(
      onBack: back,
      dock: UiAction.dock((_old == null ? 'ui-add-loan' : 'ui-save').tr(),
          color: color,
          onTap: _name.text.trim().isEmpty || _total <= 0 ? null : _save),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: SumCard(
              tone: UiTone.of(color),
              sum: Ledger.of(context).money(_total, currency: _currency),
              empty: _total == 0,
              onSum: _sum,
              icon: _icon,
              onIcon: (icon) => _edit(() => _icon = icon),
              name: _name,
              hint: 'ui-loan-name'.tr(),
            ),
          ),
          if (_old == null) ...[
            UiBox(children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: UiPair(
                  ('ui-borrowed'.tr(), 'ui-lent'.tr()),
                  second: _lent,
                  onChanged: (lent) => _edit(() => _lent = lent),
                ),
              ),
            ]),
            AccountPicker(
                selected: _wallet, onPick: (pk) => _edit(() => _wallet = pk)),
          ],
        ],
      ),
    );
  }
}

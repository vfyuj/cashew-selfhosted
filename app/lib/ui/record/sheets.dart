import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/amount_sheet.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/date_wheel.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart' show CategoryGrid;
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

class _Caption extends StatelessWidget {
  const _Caption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
        child:
            Semantics(header: true, child: Text(text, style: UiText.boxTitle)),
      );
}

/// A row of choices that fills the width.
class UiChoices<T> extends StatelessWidget {
  const UiChoices(this.choices,
      {super.key, required this.value, required this.onChanged});

  final List<(T, String)> choices;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) =>
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (choice, name) in choices)
          UiChip(name,
              selected: choice == value, onTap: () => onChanged(choice)),
      ]);
}

/// The children of [category]. Returns '' for none of them, null if dismissed.
Future<String?> pickSubcategory(
    BuildContext context, TransactionCategory category) {
  final ledger = Ledger.read(context);
  final color = ledger.toneOf(category).color;
  return showUiSheet<String>(
    context,
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          CategoryDisc(category, size: 50),
          const SizedBox(width: 12),
          Expanded(
            child: Semantics(
                header: true,
                child: Text(category.name, style: UiText.sheetTitle)),
          ),
        ]),
        const SizedBox(height: 18),
        UiGrid(children: [
          for (final sub in ledger.subcategoriesOf(category))
            UiTile(
              name: sub.name,
              color: color,
              picture: UiPicture(
                  asset: sub.iconName, emoji: sub.emojiIconName, size: 38),
              onTap: () => Navigator.pop(context, sub.categoryPk),
            ),
        ]),
        const SizedBox(height: 12),
        UiAction('ui-no-subcategory'.tr(),
            onTap: () => Navigator.pop(context, '')),
      ],
    ),
  );
}

/// A category with its subcategory for something that is recorded along the way.
/// Null if dismissed.
Future<(TransactionCategory, String?)?> pickCategory(BuildContext context,
    {required String title, required bool income}) async {
  final category = await showUiSheet<TransactionCategory>(
    context,
    title: title,
    builder: (sheet) => StatefulBuilder(
      builder: (context, setState) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiPair(('ui-expenses'.tr(), 'ui-income'.tr()),
              second: income,
              onChanged: (value) => setState(() => income = value)),
          const SizedBox(height: 16),
          CategoryGrid(
              income: income,
              corrections: true,
              onPick: (c) => Navigator.pop(sheet, c)),
        ],
      ),
    ),
  );
  return category == null || !context.mounted
      ? null
      : _withSubcategory(context, category);
}

Future<(TransactionCategory, String?)?> _withSubcategory(
    BuildContext context, TransactionCategory category) async {
  if (Ledger.read(context).subcategoriesOf(category).isEmpty) {
    return (category, null);
  }
  final sub = await pickSubcategory(context, category);
  return sub == null ? null : (category, sub.isEmpty ? null : sub);
}

/// The category a new transfer counts as spending in, with its subcategory. Two
/// nulls: none, the money only changes its account. Null if dismissed.
Future<(String?, String?)?> pickTransferCategory(BuildContext context,
    {required bool chosen}) async {
  final answer = await showUiSheet<Object>(
    context,
    title: 'ui-category'.tr(),
    builder: (sheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
          child: Text('ui-transfer-as-expense'.tr(),
              textAlign: TextAlign.center, style: UiText.small),
        ),
        if (chosen) ...[
          UiAction('ui-no-category'.tr(),
              onTap: () => Navigator.pop(sheet, false)),
          const SizedBox(height: 12),
        ],
        CategoryGrid(income: false, onPick: (c) => Navigator.pop(sheet, c)),
      ],
    ),
  );
  if (answer is! TransactionCategory) {
    return answer == null ? null : (null, null);
  }
  if (!context.mounted) return null;
  final picked = await _withSubcategory(context, answer);
  return picked == null ? null : (picked.$1.categoryPk, picked.$2);
}

/// An account as a thin coloured line: balance left, name right.
class AccountStrip extends StatelessWidget {
  const AccountStrip(this.account,
      {super.key,
      this.label,
      required this.onTap,
      this.height = 58,
      this.radius = 18});

  final TransactionWallet account;
  final String? label;
  final VoidCallback? onTap;
  final double height, radius;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final tone = ledger.accountTone(account);
    return UiPress(
      onTap: onTap,
      radius: radius,
      child: Container(
        constraints: BoxConstraints(minHeight: height),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: tone.onBase,
          borderRadius: BorderRadius.circular(radius),
        ),
        child: Row(children: [
          Text(
              ledger.money(ledger.balanceOf(account.walletPk),
                  currency: account.currency),
              style: UiText.style(17, bold: true, color: tone.ink)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (label != null)
                  Text(label!,
                      style: UiText.style(13,
                          color: tone.ink.withValues(alpha: .65), height: 1.2)),
                Text(account.name,
                    textAlign: TextAlign.end,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.style(16, color: tone.ink, height: 1.2)),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

Future<String?> pickAccount(BuildContext context,
        {required String title,
        String? selected,
        String? except,
        String? currency,
        String? note}) =>
    showUiSheet<String>(
      context,
      title: title,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final account in Ledger.of(context).accounts)
            if (account.walletPk != except &&
                (currency == null || account.currency == currency))
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: AccountStrip(
                  account,
                  label: account.walletPk == selected ? 'selected'.tr() : null,
                  onTap: () => Navigator.pop(context, account.walletPk),
                ),
              ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
              child:
                  Text(note, textAlign: TextAlign.center, style: UiText.small),
            ),
        ],
      ),
    );

String typeName(TransactionSpecialType? type) => switch (type) {
      null => 'ui-type-ordinary',
      TransactionSpecialType.upcoming => 'ui-type-upcoming',
      TransactionSpecialType.subscription => 'ui-subscription',
      TransactionSpecialType.repetitive => 'ui-type-repeating',
      TransactionSpecialType.credit => 'ui-lent',
      TransactionSpecialType.debt => 'ui-borrowed',
    }
        .tr();

/// The type, and for a repeating one how often. Changes [draft] as the person
/// taps.
Future<void> editType(BuildContext context, RecordDraft draft) =>
    showUiSheet<void>(
      context,
      title: 'ui-type'.tr(),
      builder: (_) => StatefulBuilder(
        builder: (context, setState) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiChoices(
              [for (final type in draft.types) (type, typeName(type))],
              value: draft.type,
              onChanged: (type) => setState(() => draft.setType(type)),
            ),
            if (draft.isPlanned && !draft.paid || draft.isSingleLoan)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
                child: Text(
                    (draft.isPlanned
                            ? 'ui-type-planned-about'
                            : draft.isIncome
                                ? 'ui-new-loan-borrowed'
                                : 'ui-new-loan-lent')
                        .tr(),
                    style: UiText.small),
              ),
            if (draft.repeats)
              EveryPicker(
                draft.every,
                start: draft.date,
                onChanged: (every) => setState(() => draft.every = every),
              ),
            const SizedBox(height: 16),
            UiAction('done'.tr(), onTap: () => Navigator.pop(context)),
          ],
        ),
      ),
    );

/// The period, how many of them, and the last day.
class EveryPicker extends StatelessWidget {
  const EveryPicker(this.every,
      {super.key, required this.start, required this.onChanged});

  final Every every;
  final DateTime start;
  final ValueChanged<Every> onChanged;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    Widget step(IconData icon, String label, int by) => UiRound(
          icon,
          label: label,
          size: 48,
          color: UiColors.page,
          onTap: every.number + by < 1 || every.number + by > 30
              ? null
              : () =>
                  onChanged(Every(every.number + by, every.unit, every.end)),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Caption('ui-period'.tr()),
        Row(children: [
          Expanded(child: Text(every.label, style: UiText.row)),
          step(Icons.remove_rounded, 'ui-less-often'.tr(), -1),
          SizedBox(
            width: 44,
            child: Text('${every.number}',
                textAlign: TextAlign.center,
                style: UiText.style(20, bold: true)),
          ),
          step(Icons.add_rounded, 'ui-more-often'.tr(), 1),
        ]),
        const SizedBox(height: 10),
        UiChoices(
          [
            for (final unit in RepeatUnit.values.skip(1))
              (unit, uiCount('ui-unit-${unit.name}', every.number))
          ],
          value: every.unit,
          onChanged: (unit) => onChanged(Every(every.number, unit, every.end)),
        ),
        _Caption('ui-until'.tr()),
        Wrap(spacing: 6, runSpacing: 6, children: [
          UiChip('ui-no-end'.tr(),
              selected: every.end == null,
              onTap: () => onChanged(Every(every.number, every.unit))),
          UiChip(
              every.end == null
                  ? 'ui-choose-date'.tr()
                  : ledger.dayOf(every.end!),
              selected: every.end != null, onTap: () async {
            final day = await pickUiDate(
              context,
              title: 'ui-last-day'.tr(),
              initial: every.end ??
                  DateTime(start.year + 1, start.month, start.day, 23, 59),
              now: ledger.now,
              shortcuts: false,
            );
            if (day != null) onChanged(Every(every.number, every.unit, day));
          }),
        ]),
      ],
    );
  }
}

/// Part of an open loan, or a new one that is added together with the
/// transaction. Who owes whom follows from where the money goes.
Future<void> editLoan(BuildContext context, RecordDraft draft) =>
    showUiSheet<void>(
      context,
      title: 'ui-loan'.tr(),
      builder: (_) => StatefulBuilder(builder: (context, setState) {
        final ledger = Ledger.of(context);
        final open = [
          for (final line in ledger.loans)
            if (line.loan != null &&
                (!line.closed || line.loan!.objectivePk == draft.loanPk))
              line.loan!
        ];
        void set({String? pk, String? name}) =>
            setState(() => draft.setLoan(pk: pk, name: name));
        Future<void> add() async {
          final name = await askText(
            context,
            title: 'ui-new-loan'.tr(),
            hint: 'ui-loan-name'.tr(),
            action: 'done'.tr(),
            note: (draft.isIncome ? 'ui-new-loan-borrowed' : 'ui-new-loan-lent')
                .tr(),
            initial: draft.newLoanName ?? '',
            maxLength: 40,
          );
          if (name == null || !context.mounted) return;
          set(name: name);
          Navigator.pop(context);
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(spacing: 6, runSpacing: 6, children: [
              UiChip('ui-no'.tr(), selected: !draft.inLoan, onTap: () => set()),
              for (final loan in open)
                UiChip(loan.name,
                    selected: draft.loanPk == loan.objectivePk,
                    onTap: () => set(pk: loan.objectivePk)),
              UiChip(draft.newLoanName ?? 'ui-new-loan'.tr(),
                  icon: draft.newLoanName == null ? Icons.add_rounded : null,
                  selected: draft.newLoanName != null,
                  onTap: add),
            ]),
            const SizedBox(height: 16),
            UiAction('done'.tr(), onTap: () => Navigator.pop(context)),
          ],
        );
      }),
    );

/// Which goal the money counts towards.
Future<void> editGoal(BuildContext context, RecordDraft draft) =>
    showUiSheet<void>(
      context,
      title: 'ui-goal'.tr(),
      builder: (_) => StatefulBuilder(
        builder: (context, setState) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            UiChoices<String?>(
              [
                (null, 'ui-no'.tr()),
                for (final line in openGoals(Ledger.of(context), draft))
                  (line.goal.objectivePk, line.goal.name),
              ],
              value: draft.goalPk,
              onChanged: (pk) => setState(() => draft.goalPk = pk),
            ),
            const SizedBox(height: 16),
            UiAction('done'.tr(), onTap: () => Navigator.pop(context)),
          ],
        ),
      ),
    );

List<GoalLine> openGoals(Ledger ledger, RecordDraft draft) => [
      for (final line in ledger.goals)
        if (!line.goal.archived || line.goal.objectivePk == draft.goalPk) line
    ];

/// The amount of the form, and for a transfer between currencies the other sum
/// and the rate between them.
Future<void> editAmount(BuildContext context, RecordDraft draft,
    {Color color = UiColors.mint, bool other = false}) async {
  final ledger = Ledger.read(context);
  await showUiSheet<void>(
    context,
    title: other
        ? (draft.typedInTarget ? 'ui-bank-took' : 'ui-bank-gave').tr()
        : null,
    builder: (_) => _AmountForm(draft, ledger, color: color, other: other),
  );
}

class _AmountForm extends StatefulWidget {
  const _AmountForm(this.draft, this.ledger,
      {required this.color, required this.other});

  final RecordDraft draft;
  final Ledger ledger;
  final Color color;

  /// The second sum is being corrected; the first one stays.
  final bool other;

  @override
  State<_AmountForm> createState() => _AmountFormState();
}

class _AmountFormState extends State<_AmountForm> {
  late final draft = widget.draft, ledger = widget.ledger;
  late final exchange = draft.isExchange(ledger);

  String get _otherCurrency => ledger
      .currencyOf(draft.typedInTarget ? draft.walletPk : draft.toWalletPk!);
  double get _otherSum =>
      draft.typedInTarget ? draft.sums(ledger).$1 : draft.sums(ledger).$2;
  int get _otherDigits {
    final digits = ledger.digitsOf(_otherCurrency);
    return digits < 2 ? 2 : digits;
  }

  late var _second = widget.other
      ? CalculatorInput.of(_otherSum, decimals: _otherDigits)
      : const CalculatorInput('');

  void _done() => Navigator.pop(context);

  String _rate() {
    final rate = draft.ownRate ?? draft.usualRate(ledger);
    final from = ledger.currencyOf(draft.walletPk),
        to = ledger.currencyOf(draft.toWalletPk!);
    final (one, many, value) =
        rate < 1 && rate > 0 ? (to, from, 1 / rate) : (from, to, rate);
    final number = NumberFormat.decimalPatternDigits(
            locale: ledger.locale, decimalDigits: 4)
        .format(value)
        .replaceFirst(RegExp(r'[.,]?0+$'), '');
    return '1$nbsp${Ledger.symbolOf(one)} = $number$nbsp${Ledger.symbolOf(many)}';
  }

  @override
  Widget build(BuildContext context) {
    final typed = draft.input;
    final digits = draft.inputDigits(ledger);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (exchange && !widget.other)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 6,
            children: [
              for (final target in [false, true])
                UiChip(
                  Ledger.symbolOf(ledger
                      .currencyOf(target ? draft.toWalletPk! : draft.walletPk)),
                  selected: draft.typedInTarget == target,
                  onTap: () =>
                      setState(() => draft.typeIn(ledger, target: target)),
                ),
            ],
          ),
        const SizedBox(height: 14),
        widget.other
            ? AmountDisplay(_second, _otherCurrency, decimals: _otherDigits)
            : AmountDisplay(typed, draft.typedCurrency(ledger),
                decimals: digits),
        if (draft.isTransfer &&
            (exchange || widget.other || draft.ownRate != null)) ...[
          Center(
            child: widget.other
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Text(
                        '${(draft.typedInTarget ? 'ui-will-arrive' : 'ui-will-leave').tr()} '
                        '${ledger.money(draft.amount(ledger), currency: draft.typedCurrency(ledger))}',
                        style: UiText.body),
                  )
                : OtherSum(draft, color: UiColors.page, onTap: () async {
                    await editAmount(context, draft,
                        color: widget.color, other: true);
                    if (mounted) setState(() {});
                  }),
          ),
          if (exchange && !widget.other)
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                    (draft.ownRate == null ? 'ui-by-rate' : 'ui-own-rate')
                        .tr(args: [_rate()]),
                    style: UiText.style(14, color: UiColors.muted)),
                if (draft.ownRate != null)
                  UiPress(
                    onTap: () => setState(() => draft.ownRate = null),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 44),
                      alignment: Alignment.center,
                      child: Text('ui-usual-rate'.tr(),
                          style: UiText.style(14)
                              .copyWith(decoration: TextDecoration.underline)),
                    ),
                  ),
              ],
            ),
        ],
        const SizedBox(height: 10),
        UiKeypad(
          input: widget.other ? _second : typed,
          color: widget.color,
          decimals: widget.other ? _otherDigits : digits,
          onChanged: (next) => setState(() {
            widget.other ? _second = next : draft.input = next;
          }),
          onDone: _finish,
        ),
        const SizedBox(height: 10),
        UiAction('done'.tr(), onTap: _finish),
      ],
    );
  }

  void _finish() {
    if (widget.other) {
      draft.setOtherSum(ledger, _second.value(decimals: _otherDigits));
    }
    _done();
  }
}

/// The sum in the other currency with a pencil: it can be made exact.
class OtherSum extends StatelessWidget {
  const OtherSum(this.draft,
      {super.key, required this.onTap, this.color = const Color(0x8cffffff)});

  final RecordDraft draft;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final (out, into) = draft.sums(ledger);
    final target = !draft.typedInTarget;
    final text = '${(target ? 'ui-will-arrive' : 'ui-will-leave').tr()} '
        '${ledger.money(target ? into : out, currency: ledger.currencyOf(target ? draft.toWalletPk! : draft.walletPk))}';
    final ready = draft.amount(ledger) > 0;
    return UiPress(
      onTap: ready ? onTap : null,
      label: '$text. ${'ui-correct'.tr()}',
      radius: 22,
      child: Opacity(
        opacity: ready ? 1 : .45,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(22)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Text(text, style: UiText.style(15))),
            const SizedBox(width: 7),
            const Icon(Icons.edit_rounded, size: 17),
          ]),
        ),
      ),
    );
  }
}

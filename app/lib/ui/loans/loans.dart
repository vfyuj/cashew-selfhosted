import 'package:cashew_selfhosted/ui/home/blocks.dart' show BigSum;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart' show uiCount;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

Color loanColor(bool lent) => lent ? UiColors.peach : UiColors.lilac;

extension LoanLook on LoanLine {
  String nameIn(Ledger ledger) => loan?.name ?? ledger.titleOf(single!);

  /// Loans kept as one transaction show that transaction's category.
  Widget disc(Ledger ledger, {Color color = Colors.white, double size = 46}) {
    final category = single == null
        ? null
        : ledger.subcategoryOf(single!) ?? ledger.categoryOf(single!);
    return UiIconDisc(
        asset: loan?.iconName ?? category?.iconName ?? 'loan.png',
        emoji: loan?.emojiIconName ?? category?.emojiIconName,
        color: color,
        size: size);
  }
}

/// What is still owed, on one side at a time.
class LoansPage extends StatefulWidget {
  const LoansPage({super.key, this.lent = false});

  final bool lent;

  @override
  State<LoansPage> createState() => _LoansPageState();
}

class _LoansPageState extends State<LoansPage> {
  late bool _lent = widget.lent;

  /// The sides whose closed loans are shown.
  final _closed = <bool>{};

  @override
  Widget build(BuildContext context) {
    // The switch of the phone becomes two columns.
    final page = UiPlace.of(context) == UiPlace.page;
    return UiLayer(
      name: 'ui-loans'.tr(),
      rare: [
        UiRare(Icons.add_rounded,
            text: 'ui-new-loan'.tr(),
            label: 'ui-new-loan'.tr(),
            onTap: () => UiGo.newLoan(context, lent: !page && _lent)),
      ],
      dock: page
          ? null
          : UiSegments(
              labels: ['ui-you-owe'.tr(), 'ui-owed-to-you'.tr()],
              index: _lent ? 1 : 0,
              color: loanColor(_lent),
              onChanged: (i) => setState(() {
                _lent = i == 1;
                _closed.clear();
              }),
            ),
      child: page
          ? UiMasonry(children: [_side(context, false), _side(context, true)])
          : _side(context, _lent),
    );
  }

  Widget _side(BuildContext context, bool lent) {
    final ledger = Ledger.of(context);
    final all = ledger.loans.where((l) => l.lent == lent).toList();
    final open = all.where((l) => !l.closed).toList();
    final closed = all.where((l) => l.closed).toList();
    final sum = open.fold(0.0, (sum, l) => sum + l.leftInMain);
    final color = loanColor(lent);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RayCard(
            tone: UiTone.of(color),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    UiCaption((lent ? 'ui-owed-to-you' : 'ui-you-owe').tr()),
                    BigSum(ledger.money(sum)),
                  ],
                ),
                UiCaption(open.isEmpty
                    ? 'ui-no-open-loans'.tr()
                    : uiCount('ui-open-loans-n', open.length)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          for (final l in open)
            ScaleLine(
              key: ValueKey(l.key),
              color: color,
              fill: l.total == 0 ? 0 : (l.left / l.total).clamp(0, 1),
              leading: l.disc(ledger),
              title: l.nameIn(ledger),
              subtitle: l.back > 0
                  ? '${(lent ? 'ui-came-back' : 'ui-paid-back').tr()} '
                      '${ledger.money(l.back, currency: l.currency)}'
                  : 'ui-no-payments'.tr(),
              value: ledger.money(l.left, currency: l.currency),
              valueDetail: 'ui-of'
                  .tr(args: [ledger.money(l.total, currency: l.currency)]),
              onTap: () => UiGo.loan(context, l.key),
            ),
          if (all.isEmpty) UiNothing('ui-no-loans'.tr()),
          if (closed.isNotEmpty && !_closed.contains(lent))
            UiQuietAction('ui-show-closed'.tr(args: ['${closed.length}']),
                onTap: () => setState(() => _closed.add(lent))),
          if (_closed.contains(lent))
            Transform.translate(
              offset: const Offset(0, 2),
              child: UiBox(title: 'ui-closed'.tr(), children: [
                for (final l in closed)
                  UiRow(
                    key: ValueKey(l.key),
                    leading: l.disc(ledger, color: UiColors.page),
                    title: l.nameIn(ledger),
                    subtitle: (l.forgiven ? 'ui-forgiven' : 'ui-repaid').tr(),
                    trailing: Text(ledger.money(l.total, currency: l.currency),
                        style: UiText.bodyBold),
                    onTap: () => UiGo.loan(context, l.key),
                  ),
              ]),
            ),
        ],
      ),
    );
  }
}

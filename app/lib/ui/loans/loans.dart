import 'package:cashew_selfhosted/ui/home/blocks.dart' show BigSum;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart' show uiCount;
import 'package:cashew_selfhosted/ui/shell.dart';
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
  bool _closed = false;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final all = ledger.loans.where((l) => l.lent == _lent).toList();
    final open = all.where((l) => !l.closed).toList();
    final closed = all.where((l) => l.closed).toList();
    final sum = open.fold(0.0, (sum, l) => sum + l.leftInMain);
    final color = loanColor(_lent);
    return UiLayer(
      rare: [
        UiRare(Icons.add_rounded,
            text: 'ui-new-loan'.tr(),
            label: 'ui-new-loan'.tr(),
            onTap: () => UiGo.newLoan(context, lent: _lent)),
      ],
      dock: UiSegments(
        labels: ['ui-you-owe'.tr(), 'ui-owed-to-you'.tr()],
        index: _lent ? 1 : 0,
        color: color,
        onChanged: (i) => setState(() {
          _lent = i == 1;
          _closed = false;
        }),
      ),
      child: Padding(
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
                      UiCaption((_lent ? 'ui-owed-to-you' : 'ui-you-owe').tr()),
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
                    ? '${(_lent ? 'ui-came-back' : 'ui-paid-back').tr()} '
                        '${ledger.money(l.back, currency: l.currency)}'
                    : 'ui-no-payments'.tr(),
                value: ledger.money(l.left, currency: l.currency),
                valueDetail: 'ui-of'.tr(
                    args: [ledger.money(l.total, currency: l.currency)]),
                onTap: () => UiGo.loan(context, l.key),
              ),
            if (all.isEmpty) UiNothing('ui-no-loans'.tr()),
            if (closed.isNotEmpty && !_closed)
              UiQuietAction('ui-show-closed'.tr(args: ['${closed.length}']),
                  onTap: () => setState(() => _closed = true)),
            if (_closed)
              Transform.translate(
                offset: const Offset(0, 2),
                child: UiBox(title: 'ui-closed'.tr(), children: [
                  for (final l in closed)
                    UiRow(
                      key: ValueKey(l.key),
                      leading: l.disc(ledger, color: UiColors.page),
                      title: l.nameIn(ledger),
                      subtitle:
                          (l.forgiven ? 'ui-forgiven' : 'ui-repaid').tr(),
                      trailing: Text(
                          ledger.money(l.total, currency: l.currency),
                          style: UiText.bodyBold),
                      onTap: () => UiGo.loan(context, l.key),
                    ),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}

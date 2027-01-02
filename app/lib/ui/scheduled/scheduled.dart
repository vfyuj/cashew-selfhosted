import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart' show BigSum;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/scheduled/due_actions.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// How many times a year a payment comes.
double timesAYear(Transaction t) =>
    switch (t.reoccurrence) {
      RepeatUnit.daily => 365.0,
      RepeatUnit.weekly => 365 / 7,
      RepeatUnit.monthly => 12.0,
      RepeatUnit.yearly => 1.0,
      _ => 0.0,
    } /
    (t.periodLength ?? 1).clamp(1, 1 << 30);

/// Payments to come, and what the subscriptions cost.
class ScheduledPage extends StatefulWidget {
  const ScheduledPage({super.key});

  @override
  State<ScheduledPage> createState() => _ScheduledPageState();
}

class _ScheduledPageState extends State<ScheduledPage> {
  bool _subscriptions = false, _yearly = false;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    // The switch of the phone becomes two columns.
    final page = UiPlace.of(context) == UiPlace.page;
    Widget column(List<Widget> children, [String? title]) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: Semantics(
                    header: true,
                    child:
                        Text(title.tr(), style: UiText.style(19, bold: true))),
              ),
            ...children,
          ],
        );
    return UiLayer(
      name: 'ui-scheduled'.tr(),
      rare: [
        UiRare(Icons.add_rounded,
            text: 'ui-add'.tr(),
            label: 'ui-add'.tr(),
            onTap: () => UiGo.newScheduled(context,
                subscription: !page && _subscriptions)),
      ],
      dock: page
          ? null
          : UiSegments(
              labels: ['ui-upcoming-tab'.tr(), 'ui-subscriptions'.tr()],
              index: _subscriptions ? 1 : 0,
              color: _subscriptions ? UiColors.mint : UiColors.lilac,
              onChanged: (i) => setState(() => _subscriptions = i == 1),
            ),
      child: page
          ? UiMasonry(children: [
              column(_upcoming(context, ledger), 'ui-upcoming-tab'),
              column(_subscriptionList(ledger), 'ui-subscriptions'),
            ])
          : column(_subscriptions
              ? _subscriptionList(ledger)
              : _upcoming(context, ledger)),
    );
  }

  Widget _head(Color color, String caption, String sum,
          {Widget? below, double height = 136}) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: RayCard(
          tone: UiTone.of(color),
          height: height,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [UiCaption(caption), BigSum(sum)],
              ),
              if (below != null) below,
            ],
          ),
        ),
      );

  List<Widget> _upcoming(BuildContext context, Ledger ledger) {
    final end = DateTime(ledger.now.year, ledger.now.month + 1);
    final left = ledger.due
        .where((t) => t.dateCreated.isBefore(end) && !ledger.isPlainTransfer(t))
        .fold(0.0, (sum, t) => sum + ledger.inMain(t));
    final late = ledger.due.where(ledger.isOverdue).toList();
    final soon = ledger.due.where((t) => !ledger.isOverdue(t)).toList();
    final since = DateTime(ledger.now.year, ledger.now.month - 3);
    final skipped = [
      for (final t in ledger.transactions)
        if (t.skipPaid &&
            !t.paid &&
            t.dateCreated.isAfter(since) &&
            !(ledger.pairOf(t) != null && t.amount > 0))
          t
    ];
    Widget rows(String title, List<Transaction> due) =>
        UiBox(title: title.tr(), children: [
          for (final t in due)
            DueRow(t,
                key: ValueKey(t.transactionPk),
                // The heading has already said it.
                sayOverdue: false,
                onTap: () => UiGo.due(context, t),
                onPay: () => UiGo.pay(context, t)),
        ]);
    return [
      _head(UiColors.lilac, 'ui-until-month-end'.tr(),
          ledger.money(left, plus: true)),
      if (late.isNotEmpty) rows('ui-overdue', late),
      if (soon.isNotEmpty) rows('ui-next-up', soon),
      if (ledger.due.isEmpty) UiNothing('ui-no-upcoming'.tr()),
      if (skipped.isNotEmpty)
        UiBox(title: 'ui-status-skipped'.tr(), children: [
          for (final t in skipped)
            UiRow(
              key: ValueKey(t.transactionPk),
              leading: TransactionDisc(t),
              title: ledger.titleOf(t),
              subtitle: [
                '${ledger.dayOf(t.dateCreated)}, ${ledger.moneyOf(t)}',
                ledger.inMainText(t.amount, ledger.currencyOf(t.walletFk)) ?? ''
              ].join(' ').trim(),
              trailing: UiChip('ui-return'.tr(),
                  onTap: () => uiCommit(context, () => returnSkipped(t),
                      done: 'ui-returned'.tr())),
            ),
        ]),
    ];
  }

  List<Widget> _subscriptionList(Ledger ledger) {
    final all = [
      for (final t in ledger.due)
        if (t.type == TransactionSpecialType.subscription) t
    ];
    final year =
        all.fold(0.0, (sum, t) => sum - ledger.inMain(t) * timesAYear(t));
    return [
      _head(
        UiColors.mint,
        'ui-subscriptions'.tr(),
        ledger.money(_yearly ? year : year / 12),
        height: 172,
        below: all.isEmpty
            ? null
            : Wrap(spacing: 6, runSpacing: 6, children: [
                for (final (yearly, text) in const [
                  (false, 'ui-per-month'),
                  (true, 'ui-per-year'),
                ])
                  UiChip(text.tr(),
                      color: Colors.white,
                      selected: _yearly == yearly,
                      onTap: () => setState(() => _yearly = yearly)),
              ]),
      ),
      if (all.isEmpty)
        UiNothing('ui-no-subscriptions'.tr())
      else
        UiBox(title: 'ui-next-charges'.tr(), children: [
          for (final t in all)
            DueRow(t,
                key: ValueKey(t.transactionPk),
                detail: lowerFirst(everyText(t) ?? ''),
                onPay: null,
                onTap: () => UiGo.due(context, t)),
        ]),
    ];
  }
}

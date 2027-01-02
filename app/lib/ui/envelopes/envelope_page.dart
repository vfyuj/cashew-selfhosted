import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/ui/envelopes/envelopes.dart' show todayMark;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// One envelope in one month: what is left, where it went, every transaction.
class EnvelopePage extends StatelessWidget {
  const EnvelopePage(this.categoryPk, this.month, {super.key});

  final String categoryPk;
  final DateTime month;

  @override
  Widget build(BuildContext context) => WhileExists(
        find: (ledger) => ledger.categoriesByPk[categoryPk],
        builder: _page,
      );

  Widget _page(BuildContext context, TransactionCategory category) {
    final ledger = Ledger.of(context);
    final gauge = Gauge(ledger, category, month);
    final tone = ledger.toneOf(category);
    final live = !ledger.plan.isArchivedIn(categoryPk, month);
    final start = envelopePeriodStart(month);
    final records = [
      for (final t
          in ledger.within(start, DateTime(start.year, start.month + 1)))
        if (t.categoryFk == categoryPk && t.paid && t.income == category.income)
          t
    ];
    final parts = <String?, double>{};
    for (final t in records) {
      final sub = ledger.subcategoryOf(t)?.categoryPk;
      parts[sub] = (parts[sub] ?? 0) + ledger.inMain(t).abs();
    }
    final sorted = parts.entries.toList()
      ..sort((a, b) => a.key == null
          ? 1
          : b.key == null
              ? -1
              : b.value.compareTo(a.value));
    void plan() => UiGo.plan(context, category, month);
    return UiLayer(
      dock: live
          ? UiAction.dock(
              (gauge.plan > 0 ? 'ui-change-plan' : 'ui-set-plan').tr(),
              onTap: plan)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: _face(
                context, ledger, category, gauge, tone, live ? plan : null),
          ),
          if (parts.keys.any((k) => k != null))
            UiBox(title: 'ui-subcategories'.tr(), children: [
              for (final MapEntry(:key, :value) in sorted) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: Text(
                        ledger.categoriesByPk[key]?.name ??
                            'ui-no-subcategory'.tr(),
                        style: UiText.style(15, height: 1.35)),
                  ),
                  const SizedBox(width: 10),
                  Text(ledger.money(value),
                      style: UiText.style(15, height: 1.35)),
                ]),
                const SizedBox(height: 8),
                UiLine(value / gauge.used,
                    color: tone.ray, track: UiColors.page),
                const SizedBox(height: 10),
              ],
            ]),
          UiBox(title: 'ui-transactions'.tr(), children: [
            if (records.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 12),
                child: Text('ui-no-transactions'.tr(),
                    style:
                        UiText.body.copyWith(color: const Color(0xff555555))),
              ),
            for (final t in records)
              TransactionRow(t,
                  key: ValueKey(t.transactionPk),
                  onTap: () => UiGo.transaction(context, t)),
          ]),
        ],
      ),
    );
  }

  Widget _face(BuildContext context, Ledger ledger, TransactionCategory c,
      Gauge gauge, UiTone tone, VoidCallback? onPlan) {
    final own = ledger.plan.resolvedEnvelopeFor(categoryPk, month);
    final planned = gauge.plan > 0;
    final simple = c.income || !planned;
    final sum =
        ledger.money(simple ? gauge.used : (gauge.plan - gauge.used).abs());
    final small = UiText.style(15, height: 1.35);
    return CustomPaint(
      painter: FlapPainter(tone),
      child: Container(
        constraints: const BoxConstraints(minHeight: 236),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                        header: true,
                        child: Text(c.name, style: UiText.boxTitle)),
                    Text(ledger.monthTitle(month), style: small),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              CategoryDisc(c, color: Colors.white),
            ]),
            const SizedBox(height: 8),
            Text(
                (c.income
                        ? 'ui-received'
                        : !planned
                            ? 'ui-spent'
                            : gauge.over
                                ? 'ui-overspent'
                                : 'ui-left')
                    .tr(),
                style: UiText.style(16,
                    height: 1.35, color: const Color(0xcc000000))),
            UiPress(
              label: '$sum. ${'ui-change-plan'.tr()}',
              onTap: onPlan,
              child: SizedBox(
                height: 76,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: MediaQuery.withNoTextScaling(
                    child: Text(sum,
                        style: UiText.style(74,
                            bold: true, height: 1, tracking: -.045)),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 10,
              children: [
                Text(
                    simple
                        ? ''
                        : '${'ui-spent'.tr()} ${ledger.money(gauge.used)}',
                    style: small),
                Text(
                    planned
                        // As it was typed, in its own currency.
                        ? 'ui-plan-sum'.tr(args: [
                            ledger.money(own!.amount,
                                currency: ledger.currencyOf(own.walletFk))
                          ])
                        : 'ui-no-plan'.tr(),
                    style: small),
              ],
            ),
            const SizedBox(height: 12),
            UiLine(planned ? gauge.used / gauge.plan : 0,
                mark: planned && !gauge.over ? todayMark(ledger, month) : null),
          ],
        ),
      ),
    );
  }
}

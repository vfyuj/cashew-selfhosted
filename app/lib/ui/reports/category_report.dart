import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart' show BigSum;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart' show CardHead;
import 'package:cashew_selfhosted/ui/reports/period.dart';
import 'package:cashew_selfhosted/ui/reports/reports.dart' show share;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

void showCategoryReport(
        BuildContext context, String categoryPk, ReportPeriod period,
        {required bool income}) =>
    UiGo.layer(context, CategoryReport(categoryPk, period, income: income));

/// One category of a report: its subcategories and transactions.
class CategoryReport extends StatelessWidget {
  const CategoryReport(this.categoryPk, this.period,
      {super.key, required this.income});

  final String categoryPk;
  final ReportPeriod period;
  final bool income;

  @override
  Widget build(BuildContext context) => WhileExists(
        find: (ledger) => ledger.categoriesByPk[categoryPk],
        builder: _page,
      );

  Widget _page(BuildContext context, TransactionCategory category) {
    final ledger = Ledger.of(context);
    final records = [
      for (final t in ledger.within(period.from, period.to))
        if (t.paid && t.categoryFk == categoryPk && t.income == income) t
    ];
    final parts = <String?, double>{};
    for (final t in records) {
      // A subcategory that is gone counts as none.
      final sub = ledger.subcategoryOf(t)?.categoryPk;
      parts[sub] = (parts[sub] ?? 0) + ledger.inMain(t).abs();
    }
    final total = parts.values.fold(0.0, (a, b) => a + b);
    final sorted = parts.entries.toList()
      ..sort((a, b) => a.key == null
          ? 1
          : b.key == null
              ? -1
              : b.value.compareTo(a.value));
    final tone = ledger.toneOf(category);
    return UiLayer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: RayCard(
              tone: tone,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CardHead(
                    picture: CategoryDisc(category,
                        color: const Color(0x8cffffff), size: 50),
                    title: category.name,
                    detail: period.title(ledger),
                  ),
                  const SizedBox(height: 22),
                  BigSum(ledger.money(total), size: 62),
                ],
              ),
            ),
          ),
          if (parts.keys.any((sub) => sub != null))
            UiBox(title: 'ui-subcategories'.tr(), children: [
              for (final MapEntry(key: sub, value: sum) in sorted)
                UiRow(
                  key: ValueKey(sub),
                  leading: CategoryDisc(
                      ledger.categoriesByPk[sub] ?? category,
                      color: tone.color),
                  title: ledger.categoriesByPk[sub]?.name ??
                      'ui-no-subcategory'.tr(),
                  subtitle: share(sum, total),
                  trailing: Text(ledger.money(sum), style: UiText.bodyBold),
                ),
            ]),
          if (records.isNotEmpty)
            UiBox(title: 'ui-transactions'.tr(), children: [
              for (final t in records)
                TransactionRow(t,
                    key: ValueKey(t.transactionPk),
                    onTap: () => UiGo.transaction(context, t)),
            ]),
        ],
      ),
    );
  }
}

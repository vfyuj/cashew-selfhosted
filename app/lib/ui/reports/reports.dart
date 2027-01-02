import 'dart:math';

import 'package:cashew_selfhosted/ui/home/blocks.dart'
    show HeatMap, NetWorthBlock, SumTile;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/reports/category_report.dart';
import 'package:cashew_selfhosted/ui/reports/period.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// Where the money went, how it moved by month, and how much there is.
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  int _tab = 0;
  bool _income = false;
  late ReportPeriod _shown = ReportPeriod.month(_month);

  DateTime get _month =>
      monthAt(shownMonth.value ?? monthIndex(Ledger.read(context).now));

  @override
  void initState() {
    super.initState();
    shownMonth.addListener(_follow);
  }

  @override
  void dispose() {
    shownMonth.removeListener(_follow);
    super.dispose();
  }

  void _follow() => setState(() => _shown = switch (_shown.kind) {
        PeriodKind.month => ReportPeriod.month(_month),
        PeriodKind.year => ReportPeriod.year(_month.year),
        PeriodKind.range => _shown,
      });

  @override
  Widget build(BuildContext context) =>
      UiPlace.of(context) == UiPlace.page ? _page() : _layer();

  Widget _period() =>
      PeriodBox(_shown, onChanged: (period) => setState(() => _shown = period));

  Widget _categories() => CategoriesReport(_shown,
      income: _income, onIncome: (income) => setState(() => _income = income));

  /// The three reports side by side.
  Widget _page() => UiPage(
        title: 'ui-reports'.tr(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 436),
                  child: _period()),
            ),
            UiMasonry(children: [
              _categories(),
              FlowReport(_shown),
              const NetWorthBlock(),
            ]),
          ],
        ),
      );

  Widget _layer() => UiLayer(
        dock: UiSegments(
          labels: [
            'ui-categories'.tr(),
            'ui-flow'.tr(),
            'ui-money'.tr(),
          ],
          index: _tab,
          color: UiColors.mint,
          onChanged: (i) => setState(() => _tab = i),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _tab == 2
              ? const [NetWorthBlock()]
              : [
                  _period(),
                  if (_tab == 0) _categories() else FlowReport(_shown),
                ],
        ),
      );
}

class CategoriesReport extends StatelessWidget {
  const CategoriesReport(this.period,
      {super.key, required this.income, required this.onIncome});

  final ReportPeriod period;
  final bool income;
  final ValueChanged<bool> onIncome;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final flow = ledger.flow(period.from, period.to);
    double total(bool income) => flow.entries
        .where((e) => e.key.$2 == income)
        .fold(0.0, (sum, e) => sum + e.value.abs());
    final rows = [
      for (final e in flow.entries)
        if (e.key.$2 == income && e.value.abs() >= .005)
          (ledger.categoriesByPk[e.key.$1], e.value.abs())
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final all = total(income);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          IntrinsicHeight(
            child:
                Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (side, text, color) in const [
                (false, 'ui-expenses', UiColors.peach),
                (true, 'ui-income', UiColors.mint),
              ]) ...[
                if (side) const SizedBox(width: 8),
                Expanded(
                  child: SumTile(
                    text.tr(),
                    ledger.money(total(side)),
                    color: color,
                    selected: income == side,
                    faded: income != side,
                    onTap: () => onIncome(side),
                  ),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 8),
          for (final (category, sum) in rows)
            ScaleLine(
              key: ValueKey(category?.categoryPk),
              color: ledger.toneOf(category).color,
              fill: sum / rows.first.$2,
              leading: CategoryDisc(category, color: Colors.white),
              title: category?.name ?? '',
              subtitle: share(sum, all),
              value: ledger.money(sum),
              onTap: category == null
                  ? null
                  : () => showCategoryReport(
                      context, category.categoryPk, period,
                      income: income),
            ),
          if (rows.isEmpty)
            UiNothing((income ? 'ui-no-income-in' : 'ui-no-expenses-in').tr()),
        ],
      ),
    );
  }
}

/// "33%", and never a zero for something that is there.
String share(double part, double all) {
  final percent = all == 0 ? 0 : (part / all * 100).round();
  return percent == 0 ? '<1%' : '$percent%';
}

/// Income and spending month by month.
class FlowReport extends StatelessWidget {
  const FlowReport(this.period, {super.key});

  final ReportPeriod period;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final now = monthIndex(ledger.now);
    final single = period.kind == PeriodKind.month;
    final last =
        single ? monthIndex(period.from) : min(now, monthIndex(period.lastDay));
    final first = single ? last - 5 : max(monthIndex(period.from), last - 11);
    final months = [
      for (var i = first; i <= last; i++)
        () {
          final start = monthAt(i), end = monthAt(i + 1);
          final flow = ledger.flow(
              !single && period.from.isAfter(start) ? period.from : start,
              !single && period.to.isBefore(end) ? period.to : end);
          double sum(bool income) => flow.entries
              .where((e) => e.key.$2 == income)
              .fold(0.0, (sum, e) => sum + e.value.abs());
          return (start, sum(true), sum(false));
        }()
    ];
    if (months.every((m) => m.$2 == 0 && m.$3 == 0)) {
      return UiNothing('ui-nothing-in-period'.tr());
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        UiBox(title: 'ui-income-and-expenses'.tr(), children: [
          _Columns(months, current: single ? period.from : null),
        ]),
        UiBox(title: 'ui-month-totals'.tr(), children: [
          for (final (month, income, expense) in months.reversed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: [
                Expanded(
                    child: Text(ledger.monthTitle(month),
                        style: UiText.style(15, height: 1.35))),
                const SizedBox(width: 10),
                Text(ledger.money(income - expense, plus: true),
                    style: UiText.style(15, bold: true, height: 1.35)),
              ]),
            ),
        ]),
        if (single && last <= now)
          UiBox(
              title: 'ui-spending-by-day'.tr(),
              children: [HeatMap(period.from)]),
      ],
    );
  }
}

class _Columns extends StatelessWidget {
  const _Columns(this.months, {this.current});

  final List<(DateTime, double, double)> months;
  final DateTime? current;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final most = months.fold(1e-9, (m, x) => max(m, max(x.$2, x.$3)));
    final thin = months.length > 6;
    final colors = [
      UiTone.of(UiColors.mint).ray,
      UiTone.of(UiColors.peach).ray,
    ];
    final name = DateFormat(thin ? 'LLLLL' : 'LLL', ledger.locale);
    Widget bar(double value, Color color) => Container(
          width: thin ? 8 : 15,
          height: 118 * value / most,
          decoration: BoxDecoration(
            color: color,
            borderRadius: const BorderRadius.vertical(
                top: Radius.circular(6), bottom: Radius.circular(3)),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (month, income, expense) in months)
              Expanded(
                child: Semantics(
                  label: '${ledger.monthTitle(month)}. '
                      '${'ui-income'.tr()} ${ledger.money(income)}, '
                      '${'ui-expenses'.tr()} ${ledger.money(expense)}',
                  excludeSemantics: true,
                  child: Column(children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        bar(income, colors[0]),
                        SizedBox(width: thin ? 2 : 3),
                        bar(expense, colors[1]),
                      ],
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(name.format(month),
                          style: UiText.style(13,
                              bold: month == current,
                              color: month == current
                                  ? Colors.black
                                  : const Color(0xff555555))),
                    ),
                  ]),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 16, runSpacing: 4, children: [
          for (final (i, text) in const ['ui-income', 'ui-expenses'].indexed)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                    color: colors[i], borderRadius: BorderRadius.circular(4)),
              ),
              const SizedBox(width: 6),
              Text(text.tr(),
                  style: UiText.style(14, color: const Color(0xff555555))),
            ]),
        ]),
        const SizedBox(height: 8),
      ],
    );
  }
}

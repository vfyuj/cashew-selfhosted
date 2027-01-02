import 'dart:math';

import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// The seven blocks under the accounts. The names are stored on the server.
enum HomeBlock {
  recent('ui-recent', 'paper-bill'),
  envelopes('ui-envelopes', 'package'),
  upcoming('ui-upcoming', 'calendar'),
  cashFlow('ui-cash-flow', 'exchange-arrows-circle'),
  loans('ui-loans', 'loan'),
  netWorth('ui-net-worth', 'safe-box'),
  heatMap('ui-heat-map', 'charts');

  const HomeBlock(this.title, this.icon);

  final String title, icon;

  Widget build(BuildContext context) => switch (this) {
        recent => const RecentBlock(),
        envelopes => const EnvelopesBlock(),
        upcoming => const UpcomingBlock(),
        cashFlow => const CashFlowBlock(),
        loans => const LoansBlock(),
        netWorth => const NetWorthBlock(),
        heatMap => const HeatMapBlock(),
      };
}

List<HomeBlock> homeBlocks({required bool wide}) => [
      for (final name
          in appStateSettings[wide ? 'homeBlocksWide' : 'homeBlocks']
                  as List? ??
              const ['recent'])
        ...HomeBlock.values.where((b) => b.name == name)
    ];

class HomeBlocks extends StatelessWidget {
  const HomeBlocks({super.key, required this.blocks});

  final List<HomeBlock> blocks;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final block in blocks)
            KeyedSubtree(key: ValueKey(block), child: block.build(context)),
        ],
      );
}

/// Just saved transactions, so the home page can point them out once.
final freshTransactions = ValueNotifier<Set<String>>(const {});

class RecentBlock extends StatelessWidget {
  const RecentBlock({super.key, this.rows = 5});

  final int rows;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final rows = ledger.recorded.take(this.rows).toList();
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(UiShape.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('ui-recent'.tr(), style: UiText.section),
          ),
          const SizedBox(height: 4),
          if (rows.isEmpty)
            UiNothing('no-transactions-found'.tr())
          else
            ValueListenableBuilder(
              valueListenable: freshTransactions,
              builder: (context, fresh, _) => Column(children: [
                for (final t in rows)
                  TransactionRow(
                    t,
                    key: ValueKey(t.transactionPk),
                    fresh: fresh.contains(t.transactionPk),
                    onTap: () => UiGo.transaction(context, t),
                  ),
              ]),
            ),
          const SizedBox(height: 8),
          _WideButton('ui-all-transactions'.tr(),
              onTap: () => UiGo.tab(context, 1)),
        ],
      ),
    );
  }
}

class _WideButton extends StatelessWidget {
  const _WideButton(this.text, {required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => UiPress(
        onTap: onTap,
        radius: 26,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: UiColors.page,
            borderRadius: BorderRadius.circular(26),
          ),
          child: Text(text, textAlign: TextAlign.center, style: UiText.body),
        ),
      );
}

class EnvelopesBlock extends StatelessWidget {
  const EnvelopesBlock({super.key});

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final month = DateTime(ledger.now.year, ledger.now.month);
    final planned = [
      for (final c in ledger.plan.categoriesOfType(income: false))
        if (Gauge(ledger, c, month) case final gauge when gauge.plan > 0)
          (c, gauge)
    ]..sort((a, b) => a.$2.left.compareTo(b.$2.left));
    if (planned.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: UiPress(
          radius: UiShape.boxRadius,
          onTap: () => UiGo.tab(context, 2),
          child: Container(
            constraints: const BoxConstraints(minHeight: 72),
            decoration: BoxDecoration(
              color: UiColors.lilac,
              borderRadius: BorderRadius.circular(UiShape.boxRadius),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.mail_rounded, size: 24),
                const SizedBox(width: 10),
                Text('ui-envelopes'.tr(), style: UiText.action),
              ],
            ),
          ),
        ),
      );
    }
    final shown = planned.take(3).map((x) => x.$1.categoryPk).toSet();
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 18, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Semantics(
              header: true,
              child: Text('ui-envelopes'.tr(), style: UiText.section),
            ),
          ),
          // The three emptiest ones, in the household's own order.
          for (final c in ledger.plan.categoriesOfType(income: false))
            if (shown.contains(c.categoryPk))
              EnvelopeLine(
                c,
                month,
                key: ValueKey(c.categoryPk),
                onTap: () => UiGo.envelope(context, c, month),
                onPlan: () => UiGo.plan(context, c, month),
              ),
        ],
      ),
    );
  }
}

class UpcomingBlock extends StatelessWidget {
  const UpcomingBlock({super.key});

  @override
  Widget build(BuildContext context) {
    final due = Ledger.of(context).due;
    return UiBox(title: 'ui-upcoming'.tr(), children: [
      if (due.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 12),
          child: Text('ui-no-upcoming'.tr(),
              style: UiText.body.copyWith(color: const Color(0xff555555))),
        ),
      for (final t in due.take(3))
        DueRow(
          t,
          key: ValueKey(t.transactionPk),
          onTap: () => UiGo.due(context, t),
          onPay: () => UiGo.pay(context, t),
        ),
    ]);
  }
}

class CashFlowBlock extends StatelessWidget {
  const CashFlowBlock({super.key});

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final income = ledger.totalIn(ledger.now, income: true);
    final expense = ledger.totalIn(ledger.now, income: false);
    return UiBox(title: 'ui-cash-flow'.tr(), children: [
      BigSum(ledger.money(income - expense, plus: true)),
      const SizedBox(height: 12),
      FlowBar(income: income, expense: expense),
    ]);
  }
}

/// Income against expense as two parts of one strip.
class FlowBar extends StatelessWidget {
  const FlowBar({super.key, required this.income, required this.expense});

  final double income, expense;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context), total = income + expense;
    Widget part(double value, Color color) => Expanded(
          flex: max(1, (value / total * 1000).round()),
          child: ColoredBox(color: color, child: const SizedBox.expand()),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 10,
        children: [
          Text('${'ui-income'.tr()} ${ledger.money(income)}',
              style: UiText.style(15, height: 1.35)),
          Text('${'ui-expenses'.tr()} ${ledger.money(expense)}',
              style: UiText.style(15, height: 1.35)),
        ],
      ),
      const SizedBox(height: 9),
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          height: 22,
          color: UiColors.page,
          child: total == 0
              ? null
              : Row(children: [
                  if (income > 0) part(income, UiTone.of(UiColors.mint).ray),
                  if (income > 0 && expense > 0) const SizedBox(width: 3),
                  if (expense > 0) part(expense, UiTone.of(UiColors.peach).ray),
                ]),
        ),
      ),
      const SizedBox(height: 10),
    ]);
  }
}

/// A figure as large as its place allows.
class BigSum extends StatelessWidget {
  const BigSum(this.text, {super.key, this.size = 50, this.color});

  final String text;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(text,
              softWrap: false,
              style: UiText.style(size,
                  bold: true, height: 1.1, tracking: -.04, color: color)),
        ),
      );
}

class LoansBlock extends StatelessWidget {
  const LoansBlock({super.key});

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final open = ledger.loans.where((l) => !l.closed).toList();
    if (open.isEmpty) {
      return UiBox(title: 'ui-loans'.tr(), children: [
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 8),
          child: Text('ui-no-loans'.tr(),
              style: UiText.body.copyWith(color: const Color(0xff555555))),
        ),
        _WideButton('ui-new-loan'.tr(), onTap: () => UiGo.newLoan(context)),
        const SizedBox(height: 8),
      ]);
    }
    double sum(bool lent) => open
        .where((l) => l.lent == lent)
        .fold(0.0, (total, l) => total + l.leftInMain);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: SumTile(
              'ui-you-owe'.tr(),
              ledger.money(sum(false)),
              color: UiColors.lilac,
              onTap: () => UiGo.loans(context, lent: false),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SumTile(
              'ui-owed-to-you'.tr(),
              ledger.money(sum(true)),
              color: UiColors.peach,
              onTap: () => UiGo.loans(context, lent: true),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Half a row: a caption and a figure on a colour.
class SumTile extends StatelessWidget {
  const SumTile(this.title, this.value,
      {super.key,
      required this.color,
      required this.onTap,
      this.selected,
      this.faded = false});

  final String title, value;
  final Color color;
  final VoidCallback? onTap;
  final bool? selected;
  final bool faded;

  @override
  Widget build(BuildContext context) => UiPress(
        onTap: onTap,
        selected: selected,
        radius: 26,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: faded ? .45 : 1,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
            decoration: BoxDecoration(
                color: color, borderRadius: BorderRadius.circular(26)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(title, style: UiText.style(15, height: 1.35)),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(value,
                      style: UiText.style(29,
                          bold: true, height: 1.2, tracking: -.04)),
                ),
              ],
            ),
          ),
        ),
      );
}

class NetWorthBlock extends StatelessWidget {
  const NetWorthBlock({super.key});

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    return UiBox(title: 'ui-net-worth'.tr(), children: [
      BigSum(ledger.money(ledger.netWorth)),
      if (ledger.transactions.isEmpty)
        const SizedBox(height: 8)
      else
        WorthLine(ledger.netWorthHistory(6)),
    ]);
  }
}

/// Six months of total money as one line, the first and the last point named.
class WorthLine extends StatelessWidget {
  const WorthLine(this.points, {super.key});

  final List<(DateTime, double)> points;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final first = points.first;
    final caption = UiText.style(15, color: const Color(0xff555555));
    return Semantics(
      label: [
        for (final (month, value) in points)
          '${ledger.monthName(month)} ${ledger.money(value)}'
      ].join(', '),
      excludeSemantics: true,
      child: Column(children: [
        const SizedBox(height: 8),
        SizedBox(
          height: 110,
          width: double.infinity,
          child: CustomPaint(
              painter: _WorthPainter([for (final p in points) p.$2])),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: Text(
                '${ledger.monthName(first.$1)} ${ledger.money(first.$2)}',
                style: caption),
          ),
          Text('ui-now'.tr(), style: caption),
        ]),
        const SizedBox(height: 9),
      ]),
    );
  }
}

class _WorthPainter extends CustomPainter {
  const _WorthPainter(this.values);

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final high = values.reduce(max), low = values.reduce(min);
    final span = high - low;
    Offset at(int i) => Offset(
          4 + i * (size.width - 16) / (values.length - 1),
          // A flat line stands in the middle.
          span == 0
              ? size.height / 2
              : size.height -
                  14 -
                  (values[i] - low) / span * (size.height - 28),
        );
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < values.length; i++) {
      path.lineTo(at(i).dx, at(i).dy);
    }
    canvas
      ..drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round)
      ..drawCircle(at(values.length - 1), 9.5, Paint()..color = Colors.white)
      ..drawCircle(at(values.length - 1), 6.5,
          Paint()..color = UiTone.of(UiColors.deepLilac).ray);
  }

  @override
  bool shouldRepaint(_WorthPainter old) => old.values != values;
}

class HeatMapBlock extends StatelessWidget {
  const HeatMapBlock({super.key});

  @override
  Widget build(BuildContext context) => UiBox(
      title: 'ui-heat-map'.tr(), children: [HeatMap(Ledger.of(context).now)]);
}

/// A month as a calendar: the darker a day, the more was spent on it.
class HeatMap extends StatelessWidget {
  const HeatMap(this.month, {super.key});

  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final first = DateTime(month.year, month.month);
    final next = DateTime(month.year, month.month + 1);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final spent = <int, double>{};
    for (final t in ledger.within(first, next)) {
      if (!t.paid || t.income || ledger.isCorrection(t)) continue;
      spent[t.dateCreated.day] =
          (spent[t.dateCreated.day] ?? 0) - ledger.inMain(t);
    }
    // Shades follow this month's own days, so they work in any currency.
    final sorted = spent.values.where((v) => v > 0).toList()..sort();
    Color shade(double v) => v <= 0
        ? UiColors.page
        : v > sorted[(sorted.length * .8).floor()]
            ? UiTone.of(UiColors.deepLilac).ray
            : v > sorted[(sorted.length * .5).floor()]
                ? UiColors.deepLilac
                : UiColors.lilac;
    final start = firstWeekday(context);
    final names = DateFormat.E(ledger.locale);
    final blanks = (first.weekday % 7 - start + 7) % 7;
    final cells = <Widget>[
      for (var i = 0; i < 7; i++)
        ExcludeSemantics(
          child: Center(
            // 3 January 2027 was a Sunday.
            child: Text(names.format(DateTime(2027, 1, 3 + start + i)),
                style: UiText.style(13, color: UiColors.muted)),
          ),
        ),
      for (var i = 0; i < blanks; i++) const SizedBox.shrink(),
      for (var day = 1; day <= days; day++)
        () {
          final value = spent[day] ?? 0;
          final text =
              value > 0 ? ledger.money(value) : 'ui-nothing-spent'.tr();
          final isToday = ledger.now.year == first.year &&
              ledger.now.month == first.month &&
              ledger.now.day == day;
          return Tooltip(
            message: text,
            triggerMode: TooltipTriggerMode.tap,
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: shade(value),
                borderRadius: BorderRadius.circular(11),
                border: isToday ? Border.all(width: 2) : null,
              ),
              child: MediaQuery.withNoTextScaling(
                  child: Text('$day', style: UiText.style(14))),
            ),
          );
        }(),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 8),
      child: LayoutBuilder(builder: (context, box) {
        final side = (box.maxWidth - 6 * 5) / 7;
        return Wrap(spacing: 5, runSpacing: 5, children: [
          for (final (i, cell) in cells.indexed)
            SizedBox(width: side - .01, height: i < 7 ? 20 : side, child: cell),
        ]);
      }),
    );
  }
}

/// 0 is Sunday, as in the setting, which can also follow the language.
int firstWeekday(BuildContext context) {
  final own = appStateSettings['firstDayOfWeek'];
  return own is int && own >= 0
      ? own
      : MaterialLocalizations.of(context).firstDayOfWeekIndex;
}

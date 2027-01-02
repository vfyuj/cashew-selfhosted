import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/date_wheel.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

enum PeriodKind { month, year, range }

/// What a report is about: [from] up to, not including, [to].
class ReportPeriod {
  const ReportPeriod(this.kind, this.from, this.to);

  ReportPeriod.month(DateTime month)
      : this(PeriodKind.month, DateTime(month.year, month.month),
            DateTime(month.year, month.month + 1));
  ReportPeriod.year(int year)
      : this(PeriodKind.year, DateTime(year), DateTime(year + 1));

  /// Both days are included.
  ReportPeriod.range(DateTime first, DateTime last)
      : this(PeriodKind.range, DateTime(first.year, first.month, first.day),
            DateTime(last.year, last.month, last.day + 1));

  final PeriodKind kind;
  final DateTime from, to;

  DateTime get lastDay => DateTime(to.year, to.month, to.day - 1);

  String title(Ledger ledger) => switch (kind) {
        PeriodKind.month => '${ledger.monthName(from)} ${from.year}',
        PeriodKind.year => '${from.year}',
        PeriodKind.range => '${ledger.dayOf(from)} – ${ledger.dayOf(lastDay)}',
      };
}

/// The box that chooses a period. A month and a year follow [shownMonth], so
/// the report opens on the month the other pages were showing.
class PeriodBox extends StatelessWidget {
  const PeriodBox(this.period, {super.key, required this.onChanged});

  final ReportPeriod period;
  final ValueChanged<ReportPeriod> onChanged;

  void _choose(BuildContext context, PeriodKind kind) {
    final ledger = Ledger.read(context);
    final month = monthAt(shownMonth.value ?? monthIndex(ledger.now));
    onChanged(switch (kind) {
      PeriodKind.month => ReportPeriod.month(month),
      PeriodKind.year => ReportPeriod.year(month.year),
      PeriodKind.range =>
        ReportPeriod.range(DateTime(ledger.now.year), ledger.now),
    });
  }

  Future<void> _pickDay(BuildContext context, {required bool first}) async {
    final day = await pickUiDate(context,
        title: (first ? 'ui-from-day' : 'ui-to-day').tr(),
        initial: first ? period.from : period.lastDay,
        now: Ledger.read(context).now,
        shortcuts: false);
    if (day == null || !context.mounted) return;
    var from = first ? day : period.from, last = first ? period.lastDay : day;
    // The other end gives way.
    if (from.isAfter(last)) first ? last = from : from = last;
    onChanged(ReportPeriod.range(from, last));
  }

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    return UiBox(children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final (kind, text) in const [
          (PeriodKind.month, 'ui-month'),
          (PeriodKind.year, 'ui-year'),
          (PeriodKind.range, 'ui-range'),
        ])
          UiChip(text.tr(),
              selected: period.kind == kind,
              onTap: () => _choose(context, kind)),
      ]),
      const SizedBox(height: 8),
      if (period.kind == PeriodKind.range)
        Wrap(spacing: 6, runSpacing: 6, children: [
          UiChip('ui-range-from'.tr(args: [ledger.dayInside(period.from)]),
              onTap: () => _pickDay(context, first: true)),
          UiChip('ui-range-to'.tr(args: [ledger.dayInside(period.lastDay)]),
              onTap: () => _pickDay(context, first: false)),
        ])
      else
        MonthStepper(year: period.kind == PeriodKind.year),
      const SizedBox(height: 4),
    ]);
  }
}

/// The shown month or its year between two arrows. A tap on it opens the grid.
class MonthStepper extends StatelessWidget {
  const MonthStepper({super.key, this.year = false});

  final bool year;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
      valueListenable: shownMonth,
      builder: (context, chosen, _) {
        final ledger = Ledger.of(context), step = year ? 12 : 1;
        final (first, count) = monthSpan(ledger);
        final month = chosen ?? monthIndex(ledger.now);
        final shown = year ? month ~/ 12 * 12 : month;
        Widget arrow(int by, IconData icon, String label) => UiRound(icon,
            label: label.tr(),
            size: 44,
            color: UiColors.page,
            onTap: shown + by < first || shown + by >= first + count
                ? null
                : () => shownMonth.value = month + by);
        return Row(children: [
          arrow(-step, Icons.chevron_left_rounded, 'ui-earlier'),
          Expanded(
            child: UiPress(
              onTap: () => year
                  ? pickYear(context, from: first ~/ 12, count: count ~/ 12)
                  : pickMonth(context),
              child: SizedBox(
                height: 44,
                child:
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                          (year
                                  ? ReportPeriod.year(month ~/ 12)
                                  : ReportPeriod.month(monthAt(month)))
                              .title(ledger),
                          style: UiText.bodyBold),
                    ),
                  ),
                  const Icon(Icons.arrow_drop_down_rounded,
                      color: UiColors.muted),
                ]),
              ),
            ),
          ),
          arrow(step, Icons.chevron_right_rounded, 'ui-later'),
        ]);
      });
}

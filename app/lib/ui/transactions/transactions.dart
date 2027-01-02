import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart'
    show SumTile, freshTransactions;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/ui/transactions/filter.dart';
import 'package:cashew_selfhosted/ui/transactions/many.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The filter of the transactions page, kept while the app is open.
final transactionFilter = TransactionFilter();

class UiTransactions extends StatelessWidget {
  const UiTransactions({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge(
            [transactionFilter, selectedTransactions, freshTransactions]),
        builder: (context, _) {
          final filter = transactionFilter, ledger = Ledger.of(context);
          final many = selectedTransactions.value.isNotEmpty;
          if (UiPlace.of(context) == UiPlace.page) {
            return _wide(filter, ledger, many);
          }
          return Stack(children: [
            if (filter.hasPeriod)
              Column(children: [
                _PeriodHead(filter.period(ledger)),
                // Not const: it has to follow the filter.
                // ignore: prefer_const_constructors
                Expanded(child: _Days()),
              ])
            else
              MonthPager(builder: (context, month) => _Days(month: month)),
            Positioned(
              left: UiShape.plusInset,
              right: many
                  ? UiShape.plusInset
                  : UiShape.plusInset + UiShape.plusSize + 12,
              bottom: UiShape.plusInset,
              child: many
                  ? ManyBar(selectedTransactions.value)
                  : _FindBar(
                      filter.chips(ledger).length + (filter.hasPeriod ? 1 : 0)),
            ),
          ]);
        },
      );

  /// The days on the left; the search, the totals and the filters always open
  /// on the right, or above the days when there is no room.
  Widget _wide(TransactionFilter filter, Ledger ledger, bool many) =>
      LayoutBuilder(builder: (context, box) {
        final both = box.maxWidth >= 800;
        Widget body(DateTime? month) =>
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                  child: _Days(month: month, top: both ? _Top.none : _Top.all)),
              if (both)
                SizedBox(
                  width: 356,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(right: 16, bottom: 100),
                    child: Column(children: [
                      _find(ledger),
                      _Totals(month: month),
                      FilterBox(filter),
                    ]),
                  ),
                ),
            ]);
        return Stack(children: [
          if (filter.hasPeriod)
            Column(children: [
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: _PeriodHead(filter.period(ledger))),
              Expanded(child: body(null)),
            ])
          else
            WideMonth(builder: (context, month) => body(month)),
          if (many)
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: ManyBar(selectedTransactions.value)),
              ),
            ),
        ]);
      });
}

Widget _find(Ledger ledger) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
      child: _FindBar(
          transactionFilter.chips(ledger).length +
              (transactionFilter.hasPeriod ? 1 : 0),
          flat: true),
    );

class _PeriodHead extends StatelessWidget {
  const _PeriodHead(this.period);

  final String period;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, uiTopInset(context) - 4, 12, 10),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                    header: true,
                    child: Text('ui-range'.tr(), style: UiText.title)),
                Text(period, style: UiText.small),
              ],
            ),
          ),
          UiRound(Icons.close_rounded,
              label: 'ui-to-month'.tr(),
              onTap: () => transactionFilter.change(
                  () => transactionFilter.from = transactionFilter.to = null)),
        ]),
      );
}

class _FindBar extends StatelessWidget {
  const _FindBar(this.count, {this.flat = false});

  final int count;

  /// Part of a wide page and not over the list.
  final bool flat;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(flat ? 30 : 18),
          boxShadow: [
            if (!flat)
              const BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 16,
                  offset: Offset(0, 5))
          ],
        ),
        child: SizedBox(
          height: 60,
          child: Row(children: [
            Expanded(
              child: UiPress(
                onTap: () => UiGo.search(context),
                child: Padding(
                  padding: const EdgeInsets.only(left: 18),
                  child: Row(children: [
                    const Icon(Icons.search_rounded, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('ui-find'.tr(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              UiText.style(17, color: const Color(0xff555555))),
                    ),
                  ]),
                ),
              ),
            ),
            UiPress(
              onTap: () => showFilters(context, transactionFilter),
              label: count == 0
                  ? 'ui-filters'.tr()
                  : '${'ui-filters'.tr()}: $count',
              child: FilterIcon(count),
            ),
          ]),
        ),
      );
}

class FilterIcon extends StatelessWidget {
  const FilterIcon(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 60,
        child: Center(
          child: Badge(
            isLabelVisible: count > 0,
            label: Text('$count'),
            backgroundColor: Colors.black,
            textColor: Colors.white,
            child: const Icon(Icons.tune_rounded, size: 24),
          ),
        ),
      );
}

/// What stands over the days: the totals, those with the search, or nothing
/// when both are beside them.
enum _Top { totals, all, none }

/// Spent and received in a month or the chosen period. A tap filters.
class _Totals extends StatelessWidget {
  const _Totals({this.month});

  final DateTime? month;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context), filter = transactionFilter;
    double total(bool income) => month != null
        ? ledger.totalIn(month!, income: income)
        : ledger.recorded
            .where((t) =>
                t.paid &&
                t.income == income &&
                filter.inPeriod(t.dateCreated) &&
                !ledger.isCorrection(t))
            .fold(0.0, (sum, t) => sum + ledger.inMain(t))
            .abs();
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Row(children: [
        for (final (i, (kind, color)) in const [
          (RecordKind.expense, UiColors.peach),
          (RecordKind.income, UiColors.mint),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: SumTile(
              TransactionFilter.kindName(kind),
              ledger.money(total(kind == RecordKind.income)),
              color: color,
              selected: filter.kind == kind,
              faded: filter.kind != null &&
                  filter.kind != kind &&
                  filter.kind != RecordKind.transfer,
              onTap: () =>
                  filter.setKind(ledger, filter.kind == kind ? null : kind),
            ),
          ),
        ],
      ]),
    );
  }
}

/// One month, or the chosen period, day by day.
class _Days extends StatelessWidget {
  const _Days({this.month, this.top = _Top.totals});

  final DateTime? month;
  final _Top top;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context), filter = transactionFilter;
    bool here(Transaction t) => month == null
        ? filter.inPeriod(t.dateCreated)
        : DateUtils.isSameMonth(t.dateCreated, month);
    final recorded = ledger.recorded.where(here).toList();
    final chips = filter.chips(ledger);
    final due = ledger.due.where(here).toList();
    final skipped = [
      for (final t in ledger.transactions)
        if (t.skipPaid && here(t) && filter.matches(ledger, t)) t
    ];
    final List<Widget> rows;
    final plain = chips.isEmpty && filter.kind == null;
    if (filter.status == PaymentStatus.unpaid) {
      rows = [
        ...dueBox(context, [
          for (final t in due)
            if (filter.matches(ledger, t)) t
        ])
      ];
    } else if (filter.status == PaymentStatus.skipped) {
      rows = skippedBox(context, skipped);
    } else {
      rows = dayBoxes(
        context,
        recorded.where((t) => filter.matches(ledger, t)),
        onTap: (t) => selectedTransactions.value.isEmpty && !_choosing
            ? UiGo.transaction(context, t)
            : toggleSelected(t.transactionPk),
        onLongPress: (t) => toggleSelected(t.transactionPk),
        selected: selectedTransactions.value,
      );
    }
    final dueSum = due.fold(0.0,
        (sum, t) => ledger.isPlainTransfer(t) ? sum : sum + ledger.inMain(t));
    final top = [
      if (this.top == _Top.all) _find(ledger),
      if (this.top != _Top.none) _Totals(month: month),
      FilterChips(chips),
      if (due.isNotEmpty && plain)
        UiBox(children: [
          UiRow(
            leading:
                const UiIconDisc(asset: 'calendar.png', color: UiColors.lilac),
            title: 'ui-upcoming'.tr(),
            subtitle: uiCount('ui-payments-month', due.length),
            trailing:
                Text(ledger.money(dueSum, plus: true), style: UiText.bodyBold),
            onTap: () => UiGo.scheduled(context),
          ),
        ]),
      if (rows.isEmpty)
        UiNothing(
          chips.isEmpty && month != null && recorded.isEmpty
              ? 'ui-month-nothing'.tr(args: [
                  lowerFirst('${ledger.monthName(month!)} ${month!.year}')
                ])
              : 'ui-not-found'.tr(),
          picture: chips.isEmpty && recorded.isEmpty ? 'empty' : 'no-search',
        ),
    ];
    return ListView.builder(
      key: PageStorageKey('days $month'),
      padding: UiPlace.of(context) == UiPlace.page
          ? EdgeInsets.fromLTRB(16, 0, this.top == _Top.none ? 0 : 16, 100)
          : const EdgeInsets.only(bottom: 92),
      itemCount: top.length + rows.length,
      itemBuilder: (context, i) =>
          i < top.length ? top[i] : rows[i - top.length],
    );
  }
}

/// Ctrl or Cmd with a click chooses, like a long press.
bool get _choosing =>
    HardwareKeyboard.instance.isControlPressed ||
    HardwareKeyboard.instance.isMetaPressed;

/// A box per day with its own total. Transfers do not count in it. With
/// [currency] everything shown is in it already.
List<Widget> dayBoxes(
  BuildContext context,
  Iterable<Transaction> transactions, {
  required void Function(Transaction) onTap,
  void Function(Transaction)? onLongPress,
  Set<String> selected = const {},
  String Function(Transaction)? detail,
  String? currency,
}) {
  final ledger = Ledger.of(context);
  final days = <DateTime, List<Transaction>>{};
  for (final t in transactions) {
    (days[DateUtils.dateOnly(t.dateCreated)] ??= []).add(t);
  }
  return [
    for (final MapEntry(key: day, value: rows) in days.entries)
      UiBox(
        key: ValueKey(day),
        title: ledger.dayOf(day),
        trailing: () {
          final counted = rows.where((t) => t.paid && !ledger.isCorrection(t));
          return counted.isEmpty
              ? null
              : ledger.money(
                  counted.fold(
                      0.0,
                      (sum, t) =>
                          sum +
                          (currency == null ? ledger.inMain(t) : t.amount)),
                  currency: currency,
                  plus: true);
        }(),
        children: [
          for (final t in rows)
            TransactionRow(
              t,
              key: ValueKey(t.transactionPk),
              detail:
                  detail?.call(t) ?? ledger.walletsByPk[t.walletFk]?.name ?? '',
              selected: selected.contains(t.transactionPk),
              fresh: freshTransactions.value.contains(t.transactionPk),
              inMain: currency == null,
              onTap: () => onTap(t),
              onLongPress: onLongPress == null ? null : () => onLongPress(t),
            ),
        ],
      ),
  ];
}

List<Widget> dueBox(BuildContext context, List<Transaction> due) => [
      if (due.isNotEmpty)
        UiBox(title: 'ui-status-unpaid'.tr(), children: [
          for (final t in due)
            DueRow(t,
                onTap: () => UiGo.due(context, t),
                onPay: () => UiGo.pay(context, t)),
        ])
    ];

/// Payments that were skipped, with the way back.
List<Widget> skippedBox(BuildContext context, List<Transaction> skipped) {
  if (skipped.isEmpty) return const [];
  final ledger = Ledger.of(context);
  return [
    UiBox(title: 'ui-status-skipped'.tr(), children: [
      for (final t in skipped)
        UiRow(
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
    ])
  ];
}

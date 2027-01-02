import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/ui/envelopes/envelope_deck.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart' show BigSum;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// Which sides are shown as a list and not as a deck: income, expenses.
final envelopeLists = ValueNotifier<Set<bool>>(const {});

/// Where today stands in the month, for the mark on a scale. Null for a month
/// that is over or has not begun.
double? todayMark(Ledger ledger, DateTime month) =>
    envelopePeriodStart(ledger.now) == envelopePeriodStart(month)
        ? ledger.now.day / DateUtils.getDaysInMonth(month.year, month.month)
        : null;

class UiEnvelopes extends StatelessWidget {
  const UiEnvelopes({super.key});

  @override
  Widget build(BuildContext context) => MonthPager(
      builder: (context, month) => ValueListenableBuilder(
          valueListenable: envelopeLists,
          builder: (context, lists, _) => _Month(month, lists)));
}

class _Month extends StatelessWidget {
  const _Month(this.month, this.lists);

  final DateTime month;
  final Set<bool> lists;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    return ListView(
      key: PageStorageKey('envelopes ${month.year}-${month.month}'),
      padding: const EdgeInsets.only(bottom: 100),
      children: [
        _left(context, ledger),
        for (final income in [false, true]) _side(context, ledger, income),
        _flow(context, ledger),
      ],
    );
  }

  double _planned(Ledger ledger, {required bool income}) =>
      ledger.plan.totalPlanned(income: income, periodStart: month);

  Widget _left(BuildContext context, Ledger ledger) {
    final plan = _planned(ledger, income: false);
    final spent = ledger.totalIn(month, income: false), left = plan - spent;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: RayCard(
        tone: UiTone.of(UiColors.dark),
        strength: 0,
        height: plan > 0 ? 176 : 124,
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: Colors.white),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                          (plan == 0
                                  ? 'ui-spent'
                                  : left < 0
                                      ? 'ui-overspent'
                                      : 'ui-left-in-envelopes')
                              .tr(),
                          style: UiText.style(16,
                              height: 1.35, color: const Color(0xccffffff))),
                      BigSum(ledger.money(plan == 0 ? spent : left.abs()),
                          color: Colors.white),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                UiRound(Icons.category_rounded,
                    label: 'ui-categories'.tr(),
                    color: UiColors.mint,
                    onTap: () => UiGo.categories(context)),
              ]),
              if (plan > 0)
                _Scale('ui-spent'.tr(), spent, plan,
                    color: Colors.white,
                    track: const Color(0x38ffffff),
                    mark: todayMark(ledger, month)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _side(BuildContext context, Ledger ledger, bool income) {
    final shown = ledger.envelopesIn(month, income: income);
    final list = lists.contains(income);
    final name = (income ? 'ui-income' : 'ui-expenses').tr();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 8, 6),
          child: Row(children: [
            Expanded(
              child: Semantics(
                  header: true, child: Text(name, style: UiText.section)),
            ),
            if (shown.isNotEmpty)
              UiPress(
                label: (list ? 'ui-as-deck' : 'ui-as-list').tr(args: [name]),
                radius: 24,
                onTap: () => envelopeLists.value =
                    list ? ({...lists}..remove(income)) : {...lists, income},
                child: SizedBox.square(
                  dimension: 48,
                  child: Icon(
                      list
                          ? Icons.unfold_less_rounded
                          : Icons.unfold_more_rounded,
                      size: 26),
                ),
              )
            else
              const SizedBox(height: 48),
          ]),
        ),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: NewRow('ui-new-category'.tr(),
                onTap: () => UiGo.newCategory(context, income: income)),
          )
        else if (list)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(children: [
              for (final c in shown)
                EnvelopeLine(
                  c,
                  month,
                  key: ValueKey(c.categoryPk),
                  onTap: () => UiGo.envelope(context, c, month),
                  onPlan: () => UiGo.plan(context, c, month),
                ),
            ]),
          )
        else
          // The air for the shadows of the cards is already in the deck.
          Transform.translate(
            offset: const Offset(0, -6),
            child: EnvelopeDeck(shown, month, income: income),
          ),
      ],
    );
  }

  Widget _flow(BuildContext context, Ledger ledger) {
    final ahead = month.isAfter(envelopePeriodStart(ledger.now));
    final (income, expense) = (
      ledger.totalIn(month, income: true),
      ledger.totalIn(month, income: false)
    );
    final (toCome, toSpend) =
        (_planned(ledger, income: true), _planned(ledger, income: false));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Semantics(
              header: true,
              child: Text('ui-cash-flow'.tr(), style: UiText.section)),
        ),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 8),
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 24),
          decoration: BoxDecoration(
            color: UiColors.lilac,
            borderRadius: BorderRadius.circular(UiShape.cardRadius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text((ahead ? 'ui-by-plan' : 'ui-in-month').tr(),
                  style: UiText.style(16,
                      height: 1.35, color: const Color(0xcc000000))),
              BigSum(ledger.money(ahead ? toCome - toSpend : income - expense,
                  plus: true)),
              const SizedBox(height: 18),
              _Scale('ui-income'.tr(), income, toCome),
              const SizedBox(height: 18),
              _Scale('ui-expenses'.tr(), expense, toSpend),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Spent 2 507 € … of 2 990 €" over a thin scale.
class _Scale extends StatelessWidget {
  const _Scale(this.name, this.value, this.plan,
      {this.color = Colors.black,
      this.track = const Color(0x24000000),
      this.mark});

  final String name;
  final double value, plan;
  final Color color, track;
  final double? mark;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final style = UiText.style(15, height: 1.35, color: color);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 10,
          children: [
            Text('$name ${ledger.money(value)}', style: style),
            if (plan > 0)
              Text('ui-of'.tr(args: [ledger.money(plan)]), style: style),
          ],
        ),
        const SizedBox(height: 9),
        UiLine(plan > 0 ? value / plan : 0,
            color: color, track: track, mark: mark),
      ],
    );
  }
}

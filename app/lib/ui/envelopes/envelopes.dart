import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/ui/envelopes/envelope_deck.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart' show BigSum;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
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
  Widget build(BuildContext context) {
    Widget month(BuildContext context, DateTime month) =>
        ValueListenableBuilder(
            valueListenable: envelopeLists,
            builder: (context, lists, _) => _Month(month, lists));
    return UiPlace.of(context) == UiPlace.page
        ? WideMonth(actions: [
            UiRound(Icons.category_rounded,
                label: 'ui-categories'.tr(),
                onTap: () => UiGo.categories(context)),
          ], builder: month)
        : MonthPager(builder: month);
  }
}

class _Month extends StatelessWidget {
  const _Month(this.month, this.lists);

  final DateTime month;
  final Set<bool> lists;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    if (UiPlace.of(context) == UiPlace.page) return _wide(context, ledger);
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

  Widget _wide(BuildContext context, Ledger ledger) => LayoutBuilder(
        builder: (context, box) {
          final cards = [
            _left(context, ledger, wide: true),
            _flowCard(ledger, wide: true),
          ];
          return ListView(
            key: PageStorageKey('envelopes ${month.year}-${month.month}'),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
            children: [
              if (box.maxWidth >= 640)
                Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [for (final c in cards) Expanded(child: c)])
              else ...[cards[0], const SizedBox(height: 12), cards[1]],
              for (final income in [false, true])
                _side(context, ledger, income),
            ],
          );
        },
      );

  /// Both cards at the top of a wide page are this high.
  static const _top = 214.0;

  double _planned(Ledger ledger, {required bool income}) =>
      ledger.plan.totalPlanned(income: income, periodStart: month);

  Widget _left(BuildContext context, Ledger ledger, {bool wide = false}) {
    final plan = _planned(ledger, income: false);
    final spent = ledger.totalIn(month, income: false), left = plan - spent;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: RayCard(
        tone: UiTone.of(UiColors.dark),
        strength: 0,
        height: wide
            ? _top
            : plan > 0
                ? 176
                : 124,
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
                if (!wide) ...[
                  const SizedBox(width: 10),
                  UiRound(Icons.category_rounded,
                      label: 'ui-categories'.tr(),
                      color: UiColors.mint,
                      onTap: () => UiGo.categories(context)),
                ],
              ]),
              if (plan > 0)
                _scale(ledger, 'ui-spent'.tr(), spent, plan,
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
          UiMasonry(children: [
            for (final c in shown)
              Padding(
                key: ValueKey(c.categoryPk),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: EnvelopeLine(
                  c,
                  month,
                  onTap: () => UiGo.envelope(context, c, month),
                  onPlan: () => UiGo.plan(context, c, month),
                ),
              ),
          ])
        else if (UiPlace.of(context) == UiPlace.page)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: EnvelopeGrid(shown, month),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Semantics(
              header: true,
              child: Text('ui-cash-flow'.tr(), style: UiText.section)),
        ),
        _flowCard(ledger),
      ],
    );
  }

  Widget _flowCard(Ledger ledger, {bool wide = false}) {
    final ahead = month.isAfter(envelopePeriodStart(ledger.now));
    final (income, expense) = (
      ledger.totalIn(month, income: true),
      ledger.totalIn(month, income: false)
    );
    final (toCome, toSpend) =
        (_planned(ledger, income: true), _planned(ledger, income: false));
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: wide
          ? const EdgeInsets.fromLTRB(18, 18, 18, 16)
          : const EdgeInsets.fromLTRB(20, 22, 20, 24),
      constraints: BoxConstraints(minHeight: wide ? _top : 0),
      decoration: BoxDecoration(
        color: UiColors.lilac,
        borderRadius: BorderRadius.circular(UiShape.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
              (ahead
                      ? 'ui-by-plan'
                      : wide
                          ? 'ui-cash-flow'
                          : 'ui-in-month')
                  .tr(),
              style: UiText.style(16,
                  height: 1.35, color: const Color(0xcc000000))),
          BigSum(ledger.money(ahead ? toCome - toSpend : income - expense,
              plus: true)),
          SizedBox(height: wide ? 12 : 18),
          _scale(ledger, 'ui-income'.tr(), income, toCome),
          SizedBox(height: wide ? 12 : 18),
          _scale(ledger, 'ui-expenses'.tr(), expense, toSpend),
        ],
      ),
    );
  }
}

Widget _scale(Ledger ledger, String name, double value, double plan,
        {Color color = Colors.black,
        Color track = const Color(0x24000000),
        double? mark}) =>
    ScaleText('$name ${ledger.money(value)}',
        plan > 0 ? 'ui-of'.tr(args: [ledger.money(plan)]) : '',
        value: plan > 0 ? value / plan : 0,
        color: color,
        track: track,
        mark: mark);

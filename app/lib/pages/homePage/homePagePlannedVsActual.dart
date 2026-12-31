import 'package:cashew_selfhosted/colors.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/functions.dart';
import 'package:cashew_selfhosted/pages/envelopesPage.dart';
import 'package:cashew_selfhosted/pages/transactionFilters.dart';
import 'package:cashew_selfhosted/pages/transactionsSearchPage.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/budgetContainer.dart'
    show BudgetProgress;
import 'package:cashew_selfhosted/widgets/envelopePlanBuilder.dart';
import 'package:cashew_selfhosted/widgets/labelledAmountRow.dart';
import 'package:cashew_selfhosted/widgets/openContainerNavigation.dart';
import 'package:cashew_selfhosted/widgets/tappable.dart';
import 'package:cashew_selfhosted/widgets/textWidgets.dart';
import 'package:cashew_selfhosted/widgets/util/keepAliveClientMixin.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

// One month's cash flow, recorded against planned, in one card:
//   planned = the envelopes set for that month (struct/categoryEnvelopes.dart)
//   actual  = income and expenses recorded in that calendar month
//
// Read the way an envelope card is: the actual figure in bold, the planned one
// faint beside it, a bar for how far along it is. Two cards tagged Planned and
// Actual left the reader to make that comparison across them.
//
// Income and expenses are two separate figures rather than pre-netted into one:
// testers couldn't tell what a single "planned minus actual" number meant. The
// subtraction still appears, but as a quieter line underneath.
//
// "Actual" deliberately queries with an explicit forcedDateTimeRange rather than
// following AllSpendingSummary's customisable period-cycle settings - this
// widget is always one whole calendar month, because that is the only period an
// envelope has.
class HomePagePlannedVsActual extends StatelessWidget {
  const HomePagePlannedVsActual({this.month, this.plan, super.key});

  /// The month to summarise. Null means the current one, which is what the home
  /// page wants; the envelopes page passes whichever month it is showing.
  final DateTime? month;

  /// An already-built plan to read the planned figures from. The envelopes page
  /// passes the one it built for the rest of the screen, so this card does not
  /// open a second pair of queries for the same two answers. Null on the home
  /// page, where this card stands alone and fetches its own.
  final EnvelopePlan? plan;

  @override
  Widget build(BuildContext context) {
    final AllWallets allWallets = Provider.of<AllWallets>(context);
    final DateTime periodStart = envelopePeriodStart(month ?? DateTime.now());
    final DateTimeRange thisMonth = envelopeMonthRange(periodStart);

    Stream<TotalWithCount?> watchActual({required bool income}) =>
        database.watchTotalWithCountOfWallet(
          isIncome: income,
          allWallets: allWallets,
          onlyIncomeAndExpense: true,
          forcedDateTimeRange: thisMonth,
        );

    Widget cardFor(EnvelopePlan plan) => StreamBuilder<TotalWithCount?>(
          stream: watchActual(income: true),
          builder: (context, incomeSnapshot) => StreamBuilder<TotalWithCount?>(
            stream: watchActual(income: false),
            builder: (context, expenseSnapshot) => _CashFlowCard(
              income: incomeSnapshot.data?.total ?? 0,
              // Expense amounts are stored signed negative (see
              // determineBudgetPolarity), so negate rather than take the
              // absolute value: a month whose refunds outweigh its spending
              // should read as a negative expense, not flip to a positive one.
              expenses: -(expenseSnapshot.data?.total ?? 0),
              plannedIncome:
                  plan.totalPlanned(income: true, periodStart: periodStart),
              plannedExpenses:
                  plan.totalPlanned(income: false, periodStart: periodStart),
              // One step deeper each time: the home page leads to the plan
              // behind the totals, the plan to the transactions behind it.
              openPage: this.plan == null
                  ? EnvelopesPage(backButton: true)
                  : TransactionsSearchPage(
                      initialFilters:
                          SearchFilters().copyWith(dateTimeRange: thisMonth),
                    ),
            ),
          ),
        );

    return KeepAliveClientMixin(
      child: Padding(
        padding:
            const EdgeInsetsDirectional.only(bottom: 13, start: 13, end: 13),
        child: plan != null
            ? cardFor(plan!)
            : EnvelopePlanBuilder(builder: (context, plan) => cardFor(plan)),
      ),
    );
  }
}

class _CashFlowCard extends StatelessWidget {
  const _CashFlowCard({
    required this.income,
    required this.expenses,
    required this.plannedIncome,
    required this.plannedExpenses,
    required this.openPage,
  });

  final double income;
  final double expenses;
  final double plannedIncome;
  final double plannedExpenses;
  final Widget openPage;

  @override
  Widget build(BuildContext context) {
    final AllWallets allWallets = Provider.of<AllWallets>(context);
    final Color fillColor = getColor(context, "lightDarkAccentHeavyLight");
    final Color black = getColor(context, "black");
    final double net = income - expenses;
    final bool hasPlan = plannedIncome != 0 || plannedExpenses != 0;
    const double borderRadius = 20;

    // Type sizes, spacing and surface are those of the goal, loan and envelope
    // cards.
    return Container(
      decoration:
          BoxDecoration(boxShadow: boxShadowCheck(boxShadowGeneral(context))),
      child: OpenContainerNavigation(
        closedColor: fillColor,
        openPage: openPage,
        borderRadius: borderRadius,
        button: (openContainer) {
          return Tappable(
            color: fillColor,
            borderRadius: borderRadius,
            onTap: () {
              openContainer();
            },
            child: Padding(
              padding: const EdgeInsetsDirectional.only(
                  start: 30, end: 20, top: 18, bottom: 23),
              child: LayoutBuilder(builder: (context, constraints) {
                final Widget incomeSide = _CashFlowSide(
                  label: "income".tr(),
                  amount: income,
                  planned: plannedIncome,
                  color: getColor(context, "incomeAmount"),
                );
                final Widget expenseSide = _CashFlowSide(
                  label: "expenses".tr(),
                  amount: expenses,
                  planned: plannedExpenses,
                  color: getColor(context, "expenseAmount"),
                );
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextFont(
                                text: "monthly-cash-flow".tr(),
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                maxLines: 1,
                                autoSizeText: true,
                                minFontSize: 17,
                              ),
                              // Doubles as the key to the "a / b" figures below.
                              if (hasPlan)
                                TextFont(
                                  text: "actual".tr() +
                                      " / " +
                                      "planned".tr().toLowerCase(),
                                  fontSize: 15,
                                  textColor: black.withOpacity(0.65),
                                  maxLines: 1,
                                ),
                            ],
                          ),
                        ),
                        SizedBox(width: 5),
                        Container(
                          width: 50,
                          height: 50,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color:
                                Theme.of(context).colorScheme.secondaryContainer,
                          ),
                          child: Icon(
                            appStateSettings["outlinedIcons"]
                                ? Icons.swap_vert_outlined
                                : Icons.swap_vert_rounded,
                            size: 28,
                            color: Theme.of(context)
                                .colorScheme
                                .onSecondaryContainer,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(height: 4),
                    if (constraints.maxWidth < 500) ...[
                      incomeSide,
                      SizedBox(height: 12),
                      expenseSide,
                    ] else
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: incomeSide),
                          SizedBox(width: 40),
                          Expanded(child: expenseSide),
                        ],
                      ),
                    SizedBox(height: 12),
                    // A balance, not a direction: it only takes on colour when
                    // it goes negative and there is something to flag.
                    LabelledAmountRow(
                      label: "net-total".tr(),
                      amount: convertToMoney(allWallets, net),
                      amountColor:
                          net < 0 ? getColor(context, "expenseAmount") : null,
                      target: hasPlan
                          ? convertToMoney(
                              allWallets, plannedIncome - plannedExpenses)
                          : null,
                      fontSize: 18,
                    ),
                  ],
                );
              }),
            ),
          );
        },
      ),
    );
  }
}

class _CashFlowSide extends StatelessWidget {
  const _CashFlowSide({
    required this.label,
    required this.amount,
    required this.planned,
    required this.color,
  });

  final String label;
  final double amount;
  final double planned;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final AllWallets allWallets = Provider.of<AllWallets>(context);
    return Column(
      children: [
        LabelledAmountRow(
          label: label,
          amount: convertToMoney(allWallets, amount),
          amountColor: color,
          target: planned > 0 ? convertToMoney(allWallets, planned) : null,
        ),
        // Nothing planned means nothing to measure against, and an empty bar
        // would read as "0% of the plan".
        if (planned > 0) ...[
          SizedBox(height: 8),
          BudgetProgress(
            color: color,
            percent: amount / planned * 100,
            yourPercent: 0,
            ghostPercent: 0,
            todayPercent: -1,
            showToday: false,
            padding: EdgeInsetsDirectional.zero,
            enableShake: false,
            backgroundColor: appStateSettings["materialYou"] == false
                ? null
                : Theme.of(context).colorScheme.secondaryContainer,
          ),
        ],
      ],
    );
  }
}

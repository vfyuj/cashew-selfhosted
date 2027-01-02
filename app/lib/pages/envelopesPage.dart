import 'package:cashew_selfhosted/colors.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/functions.dart';
import 'package:cashew_selfhosted/pages/addCategoryPage.dart';
import 'package:cashew_selfhosted/pages/editCategoriesPage.dart';
import 'package:cashew_selfhosted/pages/envelopeDetailsPage.dart';
import 'package:cashew_selfhosted/pages/homePage/homePagePlannedVsActual.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/budgetContainer.dart'
    show BudgetProgress;
import 'package:cashew_selfhosted/widgets/categoryIcon.dart';
import 'package:cashew_selfhosted/widgets/envelopePlanBuilder.dart';
import 'package:cashew_selfhosted/widgets/framework/pageFramework.dart';
import 'package:cashew_selfhosted/widgets/framework/popupFramework.dart';
import 'package:cashew_selfhosted/widgets/labelledAmountRow.dart';
import 'package:cashew_selfhosted/widgets/navigationSidebar.dart';
import 'package:cashew_selfhosted/widgets/openBottomSheet.dart';
import 'package:cashew_selfhosted/widgets/openPopup.dart';
import 'package:cashew_selfhosted/widgets/selectAmount.dart';
import 'package:cashew_selfhosted/widgets/settingsContainers.dart';
import 'package:cashew_selfhosted/widgets/sliverStickyLabelDivider.dart';
import 'package:cashew_selfhosted/widgets/tappable.dart';
import 'package:cashew_selfhosted/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sliver_tools/sliver_tools.dart';

// The plan for one month, one row per main category.
//
// Envelopes are not budgets and this page is deliberately not the budgets page:
// no cycles, no filters, no wallets, no added-transactions-only. One amount per
// category per month, and whether it counts as income or expense comes from the
// category itself.
//
// There is no list of envelopes to create or delete either: an envelope appears
// the moment a category does and disappears with it. So the button in the corner
// opens the categories, which is also where their order is changed.
class EnvelopesPage extends StatefulWidget {
  const EnvelopesPage({required this.backButton, Key? key}) : super(key: key);
  final bool backButton;

  @override
  State<EnvelopesPage> createState() => EnvelopesPageState();
}

class EnvelopesPageState extends State<EnvelopesPage> {
  GlobalKey<PageFrameworkState> pageState = GlobalKey();

  DateTime selectedMonth = envelopePeriodStart(DateTime.now());

  void scrollToTop() {
    pageState.currentState?.scrollToTop();
  }

  // The total type is a setting, not a query, so nothing else tells this page
  // to redraw when it changes. updateSettings calls this through pagesNeedingRefresh: [4] (struct/settings.dart).
  void refreshState() {
    setState(() {});
  }

  void changeMonth(int delta) {
    setState(() {
      selectedMonth =
          DateTime(selectedMonth.year, selectedMonth.month + delta, 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      key: pageState,
      dragDownToDismiss: true,
      title: "envelopes".tr(),
      backButton: widget.backButton,
      horizontalPaddingConstrained: enableDoubleColumn(context) == false,
      actions: [
        IconButton(
          padding: EdgeInsetsDirectional.all(15),
          tooltip: "edit-categories".tr(),
          onPressed: () {
            pushRoute(context, EditCategoriesPage());
          },
          icon: Icon(
            appStateSettings["outlinedIcons"]
                ? Icons.category_outlined
                : Icons.category_rounded,
            color: Theme.of(context).colorScheme.onSecondaryContainer,
          ),
        ),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: MonthSelector(
            month: selectedMonth,
            onChangeMonth: changeMonth,
          ),
        ),
        // One plan for the whole page. Each builder holds two live queries, and
        // three of them side by side meant six subscriptions and three
        // independently-timed rebuilds for one screen's worth of the same two
        // answers.
        EnvelopePlanBuilder(
          builder: (context, plan) {
            return MultiSliver(
              children: [
                SliverToBoxAdapter(
                  child:
                      HomePagePlannedVsActual(month: selectedMonth, plan: plan),
                ),
                EnvelopeSection(
                    month: selectedMonth, income: false, plan: plan),
                EnvelopeSection(month: selectedMonth, income: true, plan: plan),
              ],
            );
          },
        ),
        SliverToBoxAdapter(child: SizedBox(height: 50)),
      ],
    );
  }
}

// Which month the page is showing, with a way back and forward. There is no
// upper bound: planning next month before it starts is the point of an
// envelope, and a month with no rows of its own simply shows what the last one
// it does have carried forward.
class MonthSelector extends StatelessWidget {
  const MonthSelector({
    required this.month,
    required this.onChangeMonth,
    super.key,
  });

  final DateTime month;
  final Function(int delta) onChangeMonth;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsetsDirectional.only(
        top: 10,
        bottom: 5,
        start: getHorizontalPaddingConstrained(context) + 13,
        end: getHorizontalPaddingConstrained(context) + 13,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: "previous".tr(),
            onPressed: () => onChangeMonth(-1),
            icon: Icon(appStateSettings["outlinedIcons"]
                ? Icons.chevron_left_outlined
                : Icons.chevron_left_rounded),
          ),
          Expanded(
            child: TextFont(
              text: getMonth(month, includeYear: true),
              fontSize: 20,
              fontWeight: FontWeight.bold,
              textAlign: TextAlign.center,
              maxLines: 1,
            ),
          ),
          IconButton(
            tooltip: "next".tr(),
            onPressed: () => onChangeMonth(1),
            icon: Icon(appStateSettings["outlinedIcons"]
                ? Icons.chevron_right_outlined
                : Icons.chevron_right_rounded),
          ),
        ],
      ),
    );
  }
}

// The words and the colour an envelope uses depend on which side of the ledger
// its category is on, and they are not symmetrical.
//
// Money going out is *spent in total*, and going past the plan is bad news:
// red, and named *overspent* rather than a bare "over", because the number
// beside it is what you went over BY, not what you spent. Money coming in is
// *received*, and going past the plan is the best thing that can happen to it --
// being paid more than you expected is not an overspend, so it reads green and
// says "above plan".
//
// The expense side also says "in total", because the two figures on a card
// answer different questions -- what is left of the plan, and what has gone out
// altogether -- and the second was being read as another slice of the first.
// The income side is left as it was: "received" was never ambiguous.
String envelopeActionWord(bool income) =>
    income ? "received".tr() : "spent-in-total".tr();

String envelopeStatusWord({required bool income, required bool beyondPlan}) {
  if (beyondPlan) return income ? "above-plan".tr() : "overspent".tr();
  return income ? "still-to-come".tr() : "remaining".tr();
}

Color envelopeStatusColor(BuildContext context,
    {required bool income, required bool beyondPlan}) {
  if (beyondPlan == false) return getColor(context, "textLight");
  return getColor(context, income ? "incomeAmount" : "expenseAmount");
}

/// Which of an envelope's two figures leads, and what each is called.
///
/// An envelope is described by two numbers -- what has moved and what is left --
/// and `showTotalSpentForEnvelope` decides which one is the big one, exactly as
/// `showTotalSpentForBudget` does for a budget. Both figures are always shown;
/// the setting only swaps their billing, so nobody loses a number by changing it.
///
/// One helper for the card and the detail page, so the two can never disagree
/// about which figure is being emphasised.
class EnvelopeHeadline {
  const EnvelopeHeadline({
    required this.amount,
    required this.word,
    required this.trailingAmount,
    required this.trailingWord,
    required this.color,
  });

  /// The figure to show large, and the word for it.
  final double amount;
  final String word;

  /// The other figure, for the quieter line beside it.
  final double trailingAmount;
  final String trailingWord;

  /// Colour for the whole phrase: quiet unless the envelope is past its plan.
  final Color color;
}

EnvelopeHeadline envelopeHeadline(
  BuildContext context, {
  required bool income,
  required double spent,
  required double? planned,
}) {
  final double remaining = (planned ?? 0) - spent;
  final bool beyondPlan = remaining < 0;
  final String spentWord = envelopeActionWord(income);
  final String remainingWord =
      envelopeStatusWord(income: income, beyondPlan: beyondPlan);
  // Only a category with a plan can be measured against one. Money moving in a
  // category nobody planned is just money moving -- there is no "remaining" to
  // lead with, whatever the setting says.
  final Color color = planned == null
      ? getColor(context, "textLight")
      : envelopeStatusColor(context, income: income, beyondPlan: beyondPlan);
  if (planned == null ||
      appStateSettings["showTotalSpentForEnvelope"] == true) {
    return EnvelopeHeadline(
      amount: spent,
      word: spentWord,
      trailingAmount: remaining.abs(),
      trailingWord: remainingWord,
      color: color,
    );
  }
  return EnvelopeHeadline(
    amount: remaining.abs(),
    word: remainingWord,
    trailingAmount: spent,
    trailingWord: spentWord,
    color: color,
  );
}

// One half of the plan: every main expense category, or every main income one.
//
// The rows come from the category list and nothing else, so this section can
// only be empty when the household genuinely has no categories on this side.
// What each row is *measured against* -- the amount planned, the amount spent --
// arrives from two further queries, and neither can take a row off the screen:
// a missing envelope reads as "no plan yet" and a missing total reads as zero.
class EnvelopeSection extends StatefulWidget {
  const EnvelopeSection({
    required this.month,
    required this.income,
    required this.plan,
    super.key,
  });

  final DateTime month;
  final bool income;

  /// Handed down from the page rather than fetched here, so both sections and
  /// the Planned vs Actual card above them read one snapshot.
  final EnvelopePlan plan;

  @override
  State<EnvelopeSection> createState() => _EnvelopeSectionState();
}

class _EnvelopeSectionState extends State<EnvelopeSection> {
  // Created once per month/account set rather than in build(), so scrolling and
  // typing an amount do not resubscribe a query that spans every wallet.
  Stream<List<CategoryWithTotal>>? _spent;
  AllWallets? _spentForWallets;
  DateTime? _spentForMonth;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final AllWallets allWallets = Provider.of<AllWallets>(context);
    if (_spent != null &&
        _spentForWallets == allWallets &&
        _spentForMonth == widget.month) return;
    _spentForWallets = allWallets;
    _spentForMonth = widget.month;
    // Guarded because this is the one query here with real machinery behind it
    // -- it spans every wallet and every transaction filter. If constructing it
    // ever throws, the section must still draw its rows; "spent" simply shows
    // as zero, which is visibly wrong rather than invisibly missing.
    final DateTimeRange range = envelopeMonthRange(widget.month);
    try {
      _spent = database.watchTotalSpentInEachCategoryInTimeRangeFromCategories(
        allWallets: allWallets,
        start: range.start,
        end: range.end,
        categoryFks: null,
        categoryFksExclude: null,
        budgetTransactionFilters: null,
        memberTransactionFilters: null,
        isIncome: widget.income,
      );
    } catch (e) {
      print("Error building the envelope spending query: " + e.toString());
      _spent = null;
    }
  }

  @override
  void didUpdateWidget(EnvelopeSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.month != widget.month) didChangeDependencies();
  }

  @override
  Widget build(BuildContext context) {
    final AllWallets allWallets = Provider.of<AllWallets>(context);
    final EnvelopePlan plan = widget.plan;
    return StreamBuilder<List<CategoryWithTotal>>(
      stream: _spent,
      builder: (context, spentSnapshot) {
        final Map<String, double> spentByCategoryPk = {
          for (CategoryWithTotal entry in spentSnapshot.data ?? [])
            // Expenses are stored signed negative (determineBudgetPolarity),
            // so flip them: a month whose refunds outweigh its spending
            // reads as negative spending rather than flipping to positive.
            entry.category.categoryPk:
                widget.income ? entry.total : -entry.total,
        };
        final List<TransactionCategory> categories = plan.categoriesFor(
          income: widget.income,
          periodStart: widget.month,
          usedCategoryPks: {
            for (final entry in spentByCategoryPk.entries)
              if (entry.value != 0) entry.key
          },
        );
        if (categories.isEmpty) return SliverToBoxAdapter();
        double planned = 0;
        for (TransactionCategory category in categories) {
          planned += plan.amountFor(category.categoryPk, widget.month) ?? 0;
        }

        Widget cardFor(TransactionCategory category) => EnvelopeEntry(
              key: ValueKey(category.categoryPk),
              category: category,
              month: widget.month,
              plan: plan,
              spent: spentByCategoryPk[category.categoryPk] ?? 0,
            );

        return SliverStickyLabelDivider(
          info: widget.income ? "income".tr() : "expense".tr(),
          extraInfo: convertToMoney(allWallets, planned),
          // The same grid and spacing as the goal and loan lists (ObjectiveList).
          sliver: SliverPadding(
            padding: const EdgeInsetsDirectional.symmetric(
                vertical: 7, horizontal: 13),
            sliver: enableDoubleColumn(context)
                ? SliverGrid(
                    gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: 500,
                      mainAxisExtent: 160,
                      mainAxisSpacing: 15,
                      crossAxisSpacing: 15,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => cardFor(categories[index]),
                      childCount: categories.length,
                    ),
                  )
                : SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) => Padding(
                        padding: const EdgeInsetsDirectional.only(bottom: 16),
                        child: cardFor(categories[index]),
                      ),
                      childCount: categories.length,
                    ),
                  ),
          ),
        );
      },
    );
  }
}

class EnvelopeEntry extends StatelessWidget {
  const EnvelopeEntry({
    required this.category,
    required this.month,
    required this.plan,
    required this.spent,
    this.margin = EdgeInsetsDirectional.zero,
    super.key,
  });

  final TransactionCategory category;
  final DateTime month;
  final EnvelopePlan plan;
  final double spent;

  /// Space around the card, for a parent that has no spacing of its own.
  final EdgeInsetsDirectional margin;

  @override
  Widget build(BuildContext context) {
    final AllWallets allWallets = Provider.of<AllWallets>(context);
    final double? amount = plan.amountFor(category.categoryPk, month);
    final double amountOrZero = amount ?? 0;
    final double percent = amountOrZero <= 0 ? 0 : (spent / amountOrZero) * 100;
    final EnvelopeHeadline headline = envelopeHeadline(context,
        income: category.income, spent: spent, planned: amount);

    final Color categoryColor = HexColor(category.colour,
        defaultColor: Theme.of(context).colorScheme.primary);
    final bool beyondPlan = amount != null && spent > amount;
    final bool archived = plan.isArchivedIn(category.categoryPk, month);
    final Color black = getColor(context, "black");
    const double borderRadius = 20;
    // Nothing planned and nothing moved: there is nothing to look at, so the
    // card gives up its colour and steps back behind the ones in use.
    final bool empty = amountOrZero == 0 && spent == 0;
    Widget fadeIfEmpty(Widget content) => empty
        ? Opacity(
            opacity: 0.5,
            child: ColorFiltered(
              colorFilter: ColorFilter.saturation(0),
              child: content,
            ),
          )
        : content;

    // Laid out like ObjectiveContainer (the goal and loan card) -- same type
    // sizes, spacing, icon and surface -- so the home page reads as one set.
    return Padding(
      padding: margin,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadiusDirectional.circular(borderRadius),
          boxShadow: boxShadowCheck(boxShadowGeneral(context)),
        ),
        child: Tappable(
          color: getColor(context, "lightDarkAccentHeavyLight"),
          borderRadius: borderRadius,
          // The card opens the category's month: what was spent, split by
          // subcategory, and the transactions behind it. Setting the amount is
          // the figure on the right, which has its own tap target.
          onTap: () {
            pushRoute(
              context,
              EnvelopeDetailsPage(category: category, month: month),
            );
          },
          onLongPress: () {
            pushRoute(
              context,
              AddCategoryPage(
                category: category,
                routesToPopAfterDelete: RoutesToPopAfterDelete.One,
              ),
            );
          },
          child: fadeIfEmpty(Padding(
            padding: const EdgeInsetsDirectional.only(
                start: 30, end: 20, top: 18, bottom: 23),
            child: Column(
              // Only matters on wide screens, where the home page row and the
              // envelopes grid both give every card a fixed height.
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextFont(
                            text: category.name,
                            fontSize: 24,
                            fontWeight: FontWeight.bold,
                            // One line, shrinking first: on the home page the
                            // tallest card sets the height of all of them, so
                            // one wrapped name would pad out every other card.
                            maxLines: 1,
                            autoSizeText: true,
                            minFontSize: 17,
                            overflow: TextOverflow.ellipsis,
                          ),
                          // The figure that does not lead; see envelopeHeadline.
                          // Without a plan there is only one figure.
                          if (amount != null)
                            TextFont(
                              text: convertToMoney(
                                      allWallets, headline.trailingAmount) +
                                  " " +
                                  headline.trailingWord.toLowerCase(),
                              fontSize: 15,
                              textColor: black.withOpacity(0.65),
                              maxLines: 1,
                            ),
                        ],
                      ),
                    ),
                    SizedBox(width: 5),
                    CategoryIcon(
                      category: category,
                      categoryPk: category.categoryPk,
                      size: 30,
                      sizePadding: 20,
                      borderRadius: 100,
                      margin: EdgeInsetsDirectional.zero,
                      canEditByLongPress: false,
                    ),
                  ],
                ),
                SizedBox(height: 4),
                LabelledAmountRow(
                  label: headline.word.capitalizeFirst,
                  amount: convertToMoney(allWallets, headline.amount),
                  amountColor: beyondPlan
                      ? envelopeStatusColor(context,
                          income: category.income, beyondPlan: true)
                      : null,
                  // An amount carried forward from an earlier month is still the
                  // plan for this one. Only a category with no plan at all
                  // invites setting one.
                  target: archived
                      ? null
                      : amount == null
                          ? "set-amount".tr()
                          : convertToMoney(allWallets, amount),
                  onTap: archived
                      ? null
                      : () => enterEnvelopeAmountPopup(
                          context, category, month, plan),
                ),
                SizedBox(height: 8),
                // No "today" marker here: its label needs 20px of empty space
                // above the bar. The detail page shows it.
                BudgetProgress(
                  color: categoryColor,
                  percent: percent,
                  yourPercent: 0,
                  ghostPercent: 0,
                  todayPercent: -1,
                  showToday: false,
                  padding: EdgeInsetsDirectional.zero,
                  backgroundColor: appStateSettings["materialYou"] == false
                      ? null
                      : Theme.of(context).colorScheme.secondaryContainer,
                ),
              ],
            ),
          )),
        ),
      ),
    );
  }
}

/// Sets one category's plan for one month.
///
/// Written once, after the sheet closes, rather than on every keystroke:
/// SelectAmount reports each edit as it is typed and every write is a row the
/// sync feed then has to carry.
///
/// The number pad works in the amount **as stored**, in its own account's
/// currency - not the converted figure the card shows. Anything else would
/// re-round the plan through today's exchange rate every time the sheet was
/// opened and closed.
Future<void> enterEnvelopeAmountPopup(
  BuildContext context,
  TransactionCategory category,
  DateTime month,
  EnvelopePlan plan,
) async {
  final CategoryEnvelope? current =
      plan.resolvedEnvelopeFor(category.categoryPk, month);
  double amount = current?.amount ?? 0;
  // The account the plan is counted in. An amount already set keeps the account
  // it was set in, even when that is not the primary one today; a new one is
  // planned in the currency the pad is showing.
  String selectedWalletPk =
      current?.walletFk ?? appStateSettings["selectedWalletPk"];
  bool setFromPercent = false;
  // Only "Set amount" writes. Dismissing the sheet has to leave the plan
  // exactly as it was, and the amount alone cannot say which happened: a
  // category with no plan starts this function at 0, and 0 is also a perfectly
  // ordinary amount to type. Without this flag, opening the sheet on an
  // unplanned category and swiping it away stored a real "planned 0" row that
  // then carried forward into every later month.
  bool confirmed = false;

  await openBottomSheet(
    context,
    fullSnap: true,
    PopupFramework(
      title: category.name,
      subtitle: getMonth(month, includeYear: true),
      hasPadding: false,
      underTitleSpace: false,
      // Tapping the icon leaves the plan and opens the category itself -- its
      // name, colour, icon, subcategories. Same affordance as the category
      // limit popup, so it behaves the way it does everywhere else.
      icon: CategoryIcon(
        categoryPk: category.categoryPk,
        size: 35,
        borderRadius: 500,
        margin: EdgeInsetsDirectional.zero,
        canEditByLongPress: false,
        onTap: () {
          popRoute(context);
          pushRoute(
            context,
            AddCategoryPage(
              category: category,
              routesToPopAfterDelete: RoutesToPopAfterDelete.One,
            ),
          );
        },
      ),
      child: SelectAmount(
        onlyShowCurrencyIcon: true,
        allowZero: true,
        amountPassed: amount == 0 ? "" : amount.toString(),
        setSelectedAmount: (double selectedAmount, _) {
          amount = selectedAmount.abs();
        },
        // Only for a household that actually keeps more than one currency; with
        // one, there is nothing to pick and the picker is hidden entirely. Same
        // arrangement as a budget's per-category limit.
        enableWalletPicker: true,
        hideWalletPickerIfOneCurrency: true,
        selectedWalletPk: selectedWalletPk,
        walletPkForCurrency: selectedWalletPk,
        setSelectedWalletPk: (String walletPkPassed) {
          selectedWalletPk = walletPkPassed;
        },
        next: () async {
          confirmed = true;
          popRoute(context);
        },
        nextLabel: "set-amount".tr(),
        padding: EdgeInsetsDirectional.symmetric(horizontal: 18),
        // Income is planned as a number, never as a share of itself.
        extraWidgetAboveNumbers: category.income
            ? null
            : Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                    horizontal: 18, vertical: 5),
                child: SettingsContainer(
                  isOutlined: true,
                  isWideOutlined: true,
                  iconScale: 1,
                  title: "set-as-percent-of-planned-income".tr(),
                  icon: appStateSettings["outlinedIcons"]
                      ? Icons.percent_outlined
                      : Icons.percent_rounded,
                  onTap: () {
                    setFromPercent = true;
                    popRoute(context);
                  },
                ),
              ),
      ),
    ),
  );

  if (setFromPercent) {
    await _setAmountFromPercentOfPlannedIncome(context, category, month, plan);
    return;
  }
  if (confirmed == false) return;
  // Unchanged in both halves: the same number in the same currency. Changing
  // only the account is a real change - it is what the amount means.
  if (amount == current?.amount && selectedWalletPk == current?.walletFk) {
    return;
  }
  await database.createOrUpdateCategoryEnvelope(newCategoryEnvelope(
    categoryPk: category.categoryPk,
    periodStart: month,
    amount: amount,
    walletPk: selectedWalletPk,
  ));
}

/// "% of planned income" is a one shot convenience, not a stored setting: the
/// percentage is resolved against this month's planned income and the plain
/// amount it comes to is what gets saved, indistinguishable from a number typed
/// by hand.
Future<void> _setAmountFromPercentOfPlannedIncome(
  BuildContext context,
  TransactionCategory category,
  DateTime month,
  EnvelopePlan plan,
) async {
  final AllWallets allWallets = Provider.of<AllWallets>(context, listen: false);
  final double plannedIncome =
      plan.totalPlanned(income: true, periodStart: month);
  if (plannedIncome <= 0) {
    openPopup(
      context,
      title: "no-planned-income".tr(),
      description: "no-planned-income-description".tr(),
      icon: appStateSettings["outlinedIcons"]
          ? Icons.info_outlined
          : Icons.info_rounded,
      onSubmit: () {
        popRoute(context);
      },
      onSubmitLabel: "ok".tr(),
    );
    return;
  }

  double selectedPercent = 0;
  // Same reason as the amount sheet above: dismissing must not write. A
  // percentage that was never typed is 0, and writing that turned a swipe-away
  // into "this category is planned at nothing this month".
  bool confirmed = false;
  await openBottomSheet(
    context,
    PopupFramework(
      title: "set-as-percent-of-planned-income".tr(),
      subtitle: "planned-income".tr() +
          ": " +
          convertToMoney(allWallets, plannedIncome),
      child: SelectAmountValue(
        amountPassed: "",
        allowZero: true,
        suffix: "%",
        setSelectedAmount: (double amount, _) {
          selectedPercent = amount.abs() > 100 ? 100 : amount.abs();
        },
        next: () async {
          confirmed = true;
          popRoute(context);
        },
        nextLabel: "set-amount".tr(),
      ),
    ),
  );

  if (confirmed == false) return;
  final double newAmount = selectedPercent / 100 * plannedIncome;
  if (newAmount == plan.amountFor(category.categoryPk, month)) return;
  await database.createOrUpdateCategoryEnvelope(newCategoryEnvelope(
    categoryPk: category.categoryPk,
    periodStart: month,
    amount: newAmount,
    // A share of the planned income, and that total is in the primary currency
    // like everything else the plan hands out - so this amount is too,
    // whichever account the category was planned in before.
    walletPk: appStateSettings["selectedWalletPk"],
  ));
}

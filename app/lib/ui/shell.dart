import 'dart:math';

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/ui/accounts/account_form.dart';
import 'package:cashew_selfhosted/ui/accounts/account_page.dart';
import 'package:cashew_selfhosted/ui/accounts/account_wide.dart';
import 'package:cashew_selfhosted/ui/accounts/accounts_page.dart';
import 'package:cashew_selfhosted/ui/categories/categories_page.dart';
import 'package:cashew_selfhosted/ui/categories/category_form.dart';
import 'package:cashew_selfhosted/ui/envelopes/envelope_page.dart';
import 'package:cashew_selfhosted/ui/envelopes/envelopes.dart';
import 'package:cashew_selfhosted/ui/envelopes/plan.dart';
import 'package:cashew_selfhosted/ui/goals/goal_form.dart';
import 'package:cashew_selfhosted/ui/goals/goals.dart';
import 'package:cashew_selfhosted/ui/home/home.dart';
import 'package:cashew_selfhosted/ui/home/wide_home.dart';
import 'package:cashew_selfhosted/ui/loans/loan_form.dart';
import 'package:cashew_selfhosted/ui/loans/loan_page.dart';
import 'package:cashew_selfhosted/ui/loans/loans.dart';
import 'package:cashew_selfhosted/ui/loans/payment_page.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/more/about.dart';
import 'package:cashew_selfhosted/ui/more/backups.dart';
import 'package:cashew_selfhosted/ui/more/csv.dart';
import 'package:cashew_selfhosted/ui/more/currencies.dart';
import 'package:cashew_selfhosted/ui/more/log.dart';
import 'package:cashew_selfhosted/ui/more/me.dart';
import 'package:cashew_selfhosted/ui/more/more.dart';
import 'package:cashew_selfhosted/ui/more/people.dart';
import 'package:cashew_selfhosted/ui/more/settings.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart' show Regularity;
import 'package:cashew_selfhosted/ui/reports/reports.dart';
import 'package:cashew_selfhosted/ui/scheduled/due_actions.dart';
import 'package:cashew_selfhosted/ui/scheduled/scheduled.dart';
import 'package:cashew_selfhosted/ui/side_nav.dart';
import 'package:cashew_selfhosted/ui/split/split.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/ui/transactions/many.dart';
import 'package:cashew_selfhosted/ui/transactions/search.dart';
import 'package:cashew_selfhosted/ui/transactions/transactions.dart';
import 'package:cashew_selfhosted/widgets/navigationFramework.dart'
    show runAppStartup;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

final uiShellKey = GlobalKey<UiShellState>();

/// Where every tap leads.
abstract final class UiGo {
  static void tab(BuildContext context, int index) =>
      uiShellKey.currentState?.open(index);

  static void account(BuildContext context, TransactionWallet account) =>
      _section(context, UiSection.accounts, () => AccountPage(account.walletPk),
          account: account.walletPk);
  static void accounts(BuildContext context) =>
      _section(context, UiSection.accounts, () => const AccountsPage());
  static void editAccount(BuildContext context, TransactionWallet account) =>
      layer(context, AccountForm(account: account));
  static void categories(BuildContext context, {bool income = false}) =>
      _section(
          context, UiSection.categories, () => CategoriesPage(income: income));
  static void category(BuildContext context, TransactionCategory c) =>
      layer(context, CategoryForm(category: c, income: c.income));
  static void transaction(BuildContext context, Transaction t) {
    final ledger = Ledger.read(context);
    if (ledger.isLoanRecord(t)) {
      layer(context,
          LoanPaymentPage(t.objectiveLoanFk!, record: t, fromLoan: false));
    } else if (ledger.isCorrection(t) && ledger.pairOf(t) == null) {
      askAboutCorrection(context, t);
    } else {
      layer(context, RecordPage.edit(t));
    }
  }

  static void newTransaction(BuildContext context, {String? account}) =>
      layer(context, RecordPage(account: account));

  /// A transfer starting with the choice of accounts.
  static Future<void> transferFrom(BuildContext context, String account) =>
      layer(context, RecordPage.between(account: account));
  static void search(BuildContext context) =>
      layer(context, const SearchPage());
  static void scheduled(BuildContext context) =>
      _section(context, UiSection.scheduled, () => const ScheduledPage());
  static void newScheduled(BuildContext context, {bool subscription = false}) =>
      layer(
          context,
          RecordPage(
              regularity: subscription
                  ? Regularity.subscription
                  : Regularity.repeating));
  static void newAccount(BuildContext context) =>
      layer(context, const AccountForm());
  static void newCategory(BuildContext context, {required bool income}) =>
      layer(context, CategoryForm(income: income));

  /// What the long press of "plus" offers.
  static void addMenu(BuildContext context) => showUiSheet<void>(
        context,
        title: 'ui-add'.tr(),
        builder: (sheet) => UiGrid(children: [
          for (final (name, icon, color, go) in [
            ('ui-transaction', 'groceries', UiColors.mint, newTransaction),
            ('ui-account', 'wallet', UiColors.lilac, newAccount),
            ('ui-loan', 'dollar-coin', UiColors.peach, newLoan),
          ])
            UiTile(
              name: name.tr(),
              color: color,
              picture: UiPicture(asset: '$icon.png', size: 38),
              onTap: () {
                Navigator.pop(sheet);
                go(context);
              },
            ),
        ]),
      );
  static void envelope(
          BuildContext context, TransactionCategory c, DateTime month) =>
      layer(context, EnvelopePage(c.categoryPk, month));
  static void plan(
          BuildContext context, TransactionCategory c, DateTime month) =>
      askPlan(context, c, month);
  static void due(BuildContext context, Transaction t) =>
      showDueMenu(context, t);
  static void pay(BuildContext context, Transaction t) => askPay(context, t);
  static void loans(BuildContext context, {bool lent = false}) =>
      _section(context, UiSection.loans, () => LoansPage(lent: lent));
  static void loan(BuildContext context, String key) =>
      layer(context, LoanPage(key));
  static void loanPayment(BuildContext context, String key,
          {Transaction? record}) =>
      layer(context, LoanPaymentPage(key, record: record));
  static void newLoan(BuildContext context, {bool lent = false}) =>
      layer(context, LoanForm(lent: lent));
  static void editLoan(BuildContext context, Objective loan) =>
      layer(context, LoanForm(loan: loan));
  static void reports(BuildContext context) =>
      _section(context, UiSection.reports, () => const ReportsPage());
  static void split(BuildContext context) =>
      _section(context, UiSection.split, () => const SplitPage());
  static void goals(BuildContext context) =>
      _section(context, UiSection.goals, () => const GoalsPage());
  static void goal(BuildContext context, String pk) =>
      layer(context, GoalPage(pk));
  static void goalForm(BuildContext context, [Objective? goal]) =>
      layer(context, GoalForm(goal: goal));

  static void me(BuildContext context) => layer(context, const MePage());
  static void settings(BuildContext context) =>
      _section(context, UiSection.settings, () => const UiSettings());
  static void people(BuildContext context) =>
      layer(context, const PeoplePage());
  static void backups(BuildContext context) =>
      layer(context, const BackupsPage());
  static void csv(BuildContext context) => layer(context, const CsvPage());
  static void log(BuildContext context) => layer(context, const LogPage());
  static void currencies(BuildContext context) =>
      layer(context, const CurrenciesPage());
  static void about(BuildContext context) => layer(context, const AboutPage());

  /// What a notification or a home screen shortcut asks for.
  static void outside(String target, [BuildContext? from]) {
    final context = from ?? uiShellKey.currentContext;
    if (context == null) return;
    final ledger = Ledger.read(context);
    switch (target) {
      case 'addTransaction':
        newTransaction(context);
      case 'transferTransaction':
        ledger.accounts.length > 1
            ? transferFrom(context, ledger.mainWalletPk)
            : newTransaction(context);
      case 'upcomingTransaction':
        // A single payment opens right away, several open the list.
        final soon = ledger.due
            .where((t) =>
                t.dateCreated.isBefore(DateUtils.addDaysToDate(ledger.now, 2)))
            .toList();
        soon.length == 1 && !ledger.isOverdue(soon.single)
            ? pay(context, soon.single)
            : scheduled(context);
    }
  }

  /// Opens with the account that was used for this goal before.
  static void towardsGoal(BuildContext context, Objective goal) {
    final ledger = Ledger.read(context);
    final last = ledger.transactions
        .where((t) => t.objectiveFk == goal.objectivePk)
        .firstOrNull
        ?.walletFk;
    layer(
        context,
        RecordPage(
            goal: goal,
            to: goal.income && last != ledger.mainWalletPk ? last : null));
  }

  /// A place of its own in a wide window, a layer on a phone.
  static void _section(
      BuildContext context, UiSection section, Widget Function() page,
      {String? account}) {
    final shell = uiShellKey.currentState;
    shell != null && shell.wide
        ? shell.show(section, account: account)
        : layer(context, page());
  }

  static Future<void> layer(BuildContext context, Widget page) async {
    final navigator = Navigator.of(context), route = uiLayerRoute((_) => page);
    // Beside an open layer the page is still in use, and what is pressed there
    // takes the place of that layer.
    final fromPage = UiPlace.of(context) == UiPlace.page ||
        context == uiShellKey.currentContext;
    if (fromPage && uiShellKey.currentState!.wide && navigator.canPop()) {
      if (!await UiUnsaved.leave(() => askToDrop(context))) return;
      await navigator.pushAndRemoveUntil(route, (route) => route.isFirst);
    } else {
      await navigator.push(route);
    }
  }
}

/// The four destinations on the black base.
class UiShell extends StatefulWidget {
  UiShell({this.startup = runAppStartup}) : super(key: uiShellKey);

  /// Work that waits for the household's data: notifications, copies, news.
  final void Function(BuildContext) startup;

  @override
  State<UiShell> createState() => UiShellState();
}

class UiShellState extends State<UiShell> {
  UiSection section = UiSection.home;

  /// The account whose page is open in place of the list of accounts.
  String? account;

  /// The navigation is on the left and layers open beside the page.
  bool wide = false;
  final _seen = {0};

  /// The place in the bar of a phone.
  int get tab => min(section.index, UiSection.more.index);

  @override
  void initState() {
    super.initState();
    widget.startup(context);
  }

  void open(int index) => show(UiSection.values[index]);

  Future<void> show(UiSection next, {String? account}) async {
    final navigator = Navigator.of(context);
    if (wide && navigator.canPop()) {
      if (!await UiUnsaved.leave(() => askToDrop(context))) return;
      navigator.popUntil((route) => route.isFirst);
    }
    if (!mounted) return;
    if (next != UiSection.transactions) selectedTransactions.value = const {};
    setState(() {
      section = next;
      this.account = account;
      _seen.add(tab);
    });
  }

  /// The system's back: false when there is nothing to go back from.
  bool back() {
    if (selectedTransactions.value.isNotEmpty) {
      selectedTransactions.value = const {};
    } else if (account != null && wide) {
      show(section);
    } else if (section != UiSection.home) {
      open(0);
    } else {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final leaving =
        ModalRoute.of(context)?.secondaryAnimation ?? kAlwaysDismissedAnimation;
    final frame = UiFrame.of(context);
    wide = frame.wide;
    return Theme(
      data: uiTheme(),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: (wide ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
            .copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: Colors.black,
                systemNavigationBarIconBrightness: Brightness.light),
        child: Scaffold(
          backgroundColor: UiColors.base,
          resizeToAvoidBottomInset: false,
          body: wide
              ? Row(children: [
                  SizedBox(
                    width: frame.nav,
                    child: UiSideNav(
                      section:
                          section == UiSection.more ? UiSection.home : section,
                      words: frame.words,
                      onSection: show,
                      onMe: () => UiGo.me(context),
                    ),
                  ),
                  Expanded(
                    child: _WidePage(
                        frame: frame,
                        leaving: leaving,
                        // A context of its own: the page is what is pressed.
                        child: _page()),
                  ),
                ])
              : UiBase(
                  leaving: leaving,
                  page: _tabs(context),
                  bottom: UiNav(index: tab, onChanged: open),
                ),
        ),
      ),
    );
  }

  Widget _plus(BuildContext context, {String? account}) =>
      ValueListenableBuilder(
        valueListenable: selectedTransactions,
        // The bar of actions takes its place.
        builder: (context, selected, plus) =>
            Visibility(visible: selected.isEmpty, child: plus!),
        child: UiPlus(
          label: 'add-transaction'.tr(),
          onTap: () => UiGo.newTransaction(context, account: account),
          onLongPress: () => UiGo.addMenu(context),
        ),
      );

  Widget _tabs(BuildContext context) => Stack(children: [
        IndexedStack(index: tab, sizing: StackFit.expand, children: [
          const UiHome(),
          for (final (i, page) in [
            const UiTransactions(),
            const UiEnvelopes(),
            const UiMore(),
          ].indexed)
            // Built on the first visit, then kept with its scroll place.
            _seen.contains(i + 1) ? page : const SizedBox.shrink(),
        ]),
        if (tab < 3)
          Positioned(
            right: UiShape.plusInset,
            bottom: UiShape.plusInset,
            child: _plus(context),
          ),
      ]);

  Widget _page() {
    final account = this.account;
    final page = switch (section) {
      UiSection.home || UiSection.more => const WideHome(),
      UiSection.transactions => const UiTransactions(),
      UiSection.envelopes => const UiEnvelopes(),
      UiSection.accounts =>
        account == null ? const AccountsPage() : WideAccount(account),
      UiSection.loans => const LoansPage(),
      UiSection.scheduled => const ScheduledPage(),
      UiSection.goals => const GoalsPage(),
      UiSection.reports => const ReportsPage(),
      UiSection.split => const SplitPage(),
      UiSection.categories => const CategoriesPage(),
      UiSection.settings => const UiSettings(),
    };
    return Builder(
      builder: (context) => Stack(children: [
        Positioned.fill(
            child:
                KeyedSubtree(key: ValueKey((section, account)), child: page)),
        if (section.index <= UiSection.more.index ||
            account != null &&
                !Ledger.of(context).archivedWallets.contains(account))
          Positioned(
              right: 22, bottom: 22, child: _plus(context, account: account)),
      ]),
    );
  }
}

/// The page between the navigation and the layers. It gives way to a layer, or
/// fades when there is no room for both.
class _WidePage extends StatelessWidget {
  const _WidePage(
      {required this.frame, required this.leaving, required this.child});

  final UiFrame frame;
  final Animation<double> leaving;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    final page = ClipRRect(
      borderRadius: BorderRadius.circular(36),
      child: ColoredBox(
        color: UiColors.page,
        child: UiPlaceScope(UiPlace.page, child: child),
      ),
    );
    final eased = MediaQuery.disableAnimationsOf(context)
        ? leaving.drive(CurveTween(curve: const Threshold(.01)))
        : CurvedAnimation(
            parent: leaving,
            curve: UiMotion.curve,
            reverseCurve: UiMotion.curve.flipped);
    return AnimatedBuilder(
      animation: eased,
      child: page,
      builder: (context, page) => Padding(
        padding: EdgeInsets.fromLTRB(
            0,
            safe.top + 10,
            frame.cramped ? 10 : 10 + (frame.side - 10) * eased.value,
            safe.bottom + 10),
        child: Opacity(
            opacity: frame.cramped ? 1 - eased.value.clamp(0, 1) : 1,
            child: page),
      ),
    );
  }
}

class UiNav extends StatelessWidget {
  const UiNav({super.key, required this.index, required this.onChanged});

  final int index;
  final ValueChanged<int> onChanged;

  static const items = [
    ('ui-home', Icons.home_rounded),
    ('ui-transactions', Icons.payments_rounded),
    ('ui-envelopes', Icons.mail_rounded),
    ('ui-more', Icons.more_horiz_rounded),
  ];

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Container(
        constraints: BoxConstraints(
            minHeight: inset + 62 > UiShape.navHeight
                ? inset + 62
                : UiShape.navHeight),
        padding: EdgeInsets.fromLTRB(14, 8, 14, inset),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (i, (name, icon)) in items.indexed)
            Expanded(
              child: UiPress(
                selected: i == index,
                radius: 16,
                onTap: () => onChanged(i),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  AnimatedContainer(
                    duration: UiMotion.of(context, UiMotion.quick),
                    width: 64,
                    height: 32,
                    decoration: BoxDecoration(
                        color: i == index
                            ? UiColors.mint
                            : UiColors.mint.withValues(alpha: 0),
                        borderRadius: BorderRadius.circular(16)),
                    child: Icon(icon,
                        size: 24,
                        color: i == index
                            ? Colors.black
                            : const Color(0xffd9d9d9)),
                  ),
                  const SizedBox(height: 3),
                  Text(name.tr(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.style(12,
                          height: 1.3,
                          bold: i == index,
                          color: i == index
                              ? Colors.white
                              : const Color(0xffa6a6a6))),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

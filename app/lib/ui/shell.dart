import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/functions.dart' show pushRoute;
import 'package:cashew_selfhosted/pages/addObjectivePage.dart';
import 'package:cashew_selfhosted/pages/creditDebtTransactionsPage.dart';
import 'package:cashew_selfhosted/pages/envelopeDetailsPage.dart';
import 'package:cashew_selfhosted/pages/envelopesPage.dart';
import 'package:cashew_selfhosted/pages/settingsPage.dart';
import 'package:cashew_selfhosted/pages/upcomingOverdueTransactionsPage.dart';
import 'package:cashew_selfhosted/struct/upcomingTransactionsFunctions.dart';
import 'package:cashew_selfhosted/ui/accounts/account_form.dart';
import 'package:cashew_selfhosted/ui/accounts/account_page.dart';
import 'package:cashew_selfhosted/ui/accounts/accounts_page.dart';
import 'package:cashew_selfhosted/ui/categories/categories_page.dart';
import 'package:cashew_selfhosted/ui/categories/category_form.dart';
import 'package:cashew_selfhosted/ui/home/home.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/ui/transactions/many.dart';
import 'package:cashew_selfhosted/ui/transactions/search.dart';
import 'package:cashew_selfhosted/ui/transactions/transactions.dart';
import 'package:cashew_selfhosted/widgets/navigationFramework.dart'
    show navigatorKey, runAppStartup;
import 'package:cashew_selfhosted/widgets/openPopup.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

final uiShellKey = GlobalKey<UiShellState>();

/// Where every tap leads. Sections that are not rebuilt yet open the old pages
/// from here, so a screen never knows which of the two it got.
abstract final class UiGo {
  static void tab(BuildContext context, int index) =>
      uiShellKey.currentState?.open(index);

  static void account(BuildContext context, TransactionWallet account) =>
      _layer(context, AccountPage(account.walletPk));
  static void accounts(BuildContext context) =>
      _layer(context, const AccountsPage());
  static void editAccount(BuildContext context, TransactionWallet account) =>
      _layer(context, AccountForm(account: account));
  static void categories(BuildContext context, {bool income = false}) =>
      _layer(context, CategoriesPage(income: income));
  static void category(BuildContext context, TransactionCategory c) =>
      _layer(context, CategoryForm(category: c, income: c.income));
  static void transaction(BuildContext context, Transaction t) {
    final ledger = Ledger.read(context);
    if (ledger.isCorrection(t) && ledger.pairOf(t) == null) {
      askAboutCorrection(context, t);
    } else {
      _layer(context, RecordPage.edit(t));
    }
  }

  static void newTransaction(BuildContext context, {String? account}) =>
      _layer(context, RecordPage(account: account));

  /// A transfer starting with the choice of accounts.
  static Future<void> transferFrom(BuildContext context, String account) =>
      _layer(context, RecordPage.between(account: account));
  static void search(BuildContext context) =>
      _layer(context, const SearchPage());
  static void scheduled(BuildContext context) =>
      _old(const UpcomingOverdueTransactions(overdueTransactions: null));
  static void newAccount(BuildContext context) =>
      _layer(context, const AccountForm());
  static void newCategory(BuildContext context, {required bool income}) =>
      _layer(context, CategoryForm(income: income));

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
      _old(EnvelopeDetailsPage(category: c, month: month));
  static void plan(
          BuildContext context, TransactionCategory c, DateTime month) =>
      enterEnvelopeAmountPopup(
          navigatorKey.currentContext!, c, month, Ledger.read(context).plan);
  static void due(BuildContext context, Transaction t) =>
      transaction(context, t);
  static void pay(BuildContext context, Transaction t) =>
      openPayPopup(navigatorKey.currentContext!, t);
  static void loans(BuildContext context, {required bool lent}) =>
      _old(CreditDebtTransactions(isCredit: lent));
  static void newLoan(BuildContext context) => _old(AddObjectivePage(
      objectiveType: ObjectiveType.loan,
      routesToPopAfterDelete: RoutesToPopAfterDelete.One));

  static Future<void> _layer(BuildContext context, Widget page) =>
      Navigator.of(context).push(uiLayerRoute((_) => page));
  static void _old(Widget page) => pushRoute(navigatorKey.currentContext, page);
}

/// The four destinations on the black base.
class UiShell extends StatefulWidget {
  UiShell() : super(key: uiShellKey);

  @override
  State<UiShell> createState() => UiShellState();
}

class UiShellState extends State<UiShell> {
  int tab = 0;
  final _seen = {0};

  @override
  void initState() {
    super.initState();
    runAppStartup(context);
  }

  void open(int index) {
    if (index != 1) selectedTransactions.value = const {};
    setState(() => _seen.add(tab = index));
  }

  /// The system's back: false when there is nothing to go back from.
  bool back() {
    if (selectedTransactions.value.isNotEmpty) {
      selectedTransactions.value = const {};
    } else if (tab != 0) {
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
    final old = Theme.of(context);
    return Theme(
      data: uiTheme(),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.black,
            systemNavigationBarIconBrightness: Brightness.light),
        child: Scaffold(
          backgroundColor: UiColors.base,
          resizeToAvoidBottomInset: false,
          body: UiBase(
            leaving: leaving,
            page: Stack(children: [
              IndexedStack(index: tab, sizing: StackFit.expand, children: [
                const UiHome(),
                for (final (i, page) in [
                  const UiTransactions(),
                  Theme(
                      data: old, child: const EnvelopesPage(backButton: false)),
                  Theme(data: old, child: const MoreActionsPage()),
                ].indexed)
                  // Built on the first visit, then kept with its scroll place.
                  _seen.contains(i + 1) ? page : const SizedBox.shrink(),
              ]),
              if (tab < 3)
                Positioned(
                  right: UiShape.plusInset,
                  bottom: UiShape.plusInset,
                  child: ValueListenableBuilder(
                    valueListenable: selectedTransactions,
                    // The bar of actions takes its place.
                    builder: (context, selected, plus) => Visibility(
                        visible: tab != 1 || selected.isEmpty, child: plus!),
                    child: UiPlus(
                      label: 'add-transaction'.tr(),
                      onTap: () => UiGo.newTransaction(context),
                      onLongPress: () => UiGo.addMenu(context),
                    ),
                  ),
                ),
            ]),
            bottom: UiNav(index: tab, onChanged: open),
          ),
        ),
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

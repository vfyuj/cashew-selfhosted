import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/functions.dart' show pushRoute;
import 'package:cashew_selfhosted/pages/addObjectivePage.dart';
import 'package:cashew_selfhosted/pages/addTransactionPage.dart';
import 'package:cashew_selfhosted/pages/creditDebtTransactionsPage.dart';
import 'package:cashew_selfhosted/pages/editWalletsPage.dart';
import 'package:cashew_selfhosted/pages/envelopeDetailsPage.dart';
import 'package:cashew_selfhosted/pages/envelopesPage.dart';
import 'package:cashew_selfhosted/pages/settingsPage.dart';
import 'package:cashew_selfhosted/pages/transactionsListPage.dart';
import 'package:cashew_selfhosted/pages/walletTransactionsPage.dart';
import 'package:cashew_selfhosted/struct/upcomingTransactionsFunctions.dart';
import 'package:cashew_selfhosted/ui/home/home.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/widgets/navigationFramework.dart'
    show AddMoreThingsPopup, navigatorKey, runAppStartup;
import 'package:cashew_selfhosted/widgets/openBottomSheet.dart';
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
      _old(WalletTransactionsPage(wallet: account));
  static void accounts(BuildContext context) => _old(EditWalletsPage());
  static void transaction(BuildContext context, Transaction t) =>
      _old(AddTransactionPage(
          transaction: t, routesToPopAfterDelete: RoutesToPopAfterDelete.One));
  static void newTransaction(BuildContext context) =>
      _old(AddTransactionPage(
          routesToPopAfterDelete: RoutesToPopAfterDelete.None));
  static void addMenu(BuildContext context) =>
      openBottomSheet(navigatorKey.currentContext!, const AddMoreThingsPopup());
  static void envelope(
          BuildContext context, TransactionCategory c, DateTime month) =>
      _old(EnvelopeDetailsPage(category: c, month: month));
  static void plan(
          BuildContext context, TransactionCategory c, DateTime month) =>
      enterEnvelopeAmountPopup(
          navigatorKey.currentContext!, c, month, Ledger.read(context).plan);
  static void due(BuildContext context, Transaction t) => transaction(context, t);
  static void pay(BuildContext context, Transaction t) =>
      openPayPopup(navigatorKey.currentContext!, t);
  static void loans(BuildContext context, {required bool lent}) =>
      _old(CreditDebtTransactions(isCredit: lent));
  static void newLoan(BuildContext context) => _old(AddObjectivePage(
      objectiveType: ObjectiveType.loan,
      routesToPopAfterDelete: RoutesToPopAfterDelete.One));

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

  void open(int index) => setState(() => _seen.add(tab = index));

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
                  const TransactionsListPage(),
                  const EnvelopesPage(backButton: false),
                  const MoreActionsPage(),
                ].indexed)
                  // Built on the first visit, then kept with its scroll place.
                  _seen.contains(i + 1)
                      ? Theme(data: old, child: page)
                      : const SizedBox.shrink(),
              ]),
              if (tab < 3)
                Positioned(
                  right: UiShape.plusInset,
                  bottom: UiShape.plusInset,
                  child: UiPlus(
                    label: 'add-transaction'.tr(),
                    onTap: () => UiGo.newTransaction(context),
                    onLongPress: () => UiGo.addMenu(context),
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

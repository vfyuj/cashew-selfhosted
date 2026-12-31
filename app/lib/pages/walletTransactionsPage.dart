import 'package:cashew_selfhosted/colors.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/functions.dart';
import 'package:cashew_selfhosted/pages/addTransactionPage.dart';
import 'package:cashew_selfhosted/pages/addWalletPage.dart';
import 'package:cashew_selfhosted/pages/transactionFilters.dart';
import 'package:cashew_selfhosted/pages/transactionsSearchPage.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/defaultPreferences.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/dropdownSelect.dart';
import 'package:cashew_selfhosted/widgets/fab.dart';
import 'package:cashew_selfhosted/widgets/fadeIn.dart';
import 'package:cashew_selfhosted/widgets/framework/pageFramework.dart';
import 'package:cashew_selfhosted/widgets/navigationSidebar.dart';
import 'package:cashew_selfhosted/widgets/openBottomSheet.dart';
import 'package:cashew_selfhosted/widgets/openPopup.dart';
import 'package:cashew_selfhosted/widgets/selectedTransactionsAppBar.dart';
import 'package:cashew_selfhosted/widgets/transactionEntries.dart';
import 'package:cashew_selfhosted/widgets/transactionEntry/transactionEntry.dart';
import 'package:cashew_selfhosted/widgets/transactionsAmountBox.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sliver_tools/sliver_tools.dart';

class WatchedWalletTransactionsPage extends StatelessWidget {
  const WatchedWalletTransactionsPage({required this.walletPk, super.key});
  final String walletPk;
  @override
  Widget build(BuildContext context) {
    return StreamBuilder<TransactionWallet>(
      stream: database.getWallet(walletPk),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          Color? accentColor = HexColor(snapshot.data?.colour);
          return CustomColorTheme(
            accentColor: snapshot.data?.colour == null ? null : accentColor,
            child: WalletTransactionsPage(wallet: snapshot.data!),
          );
        }
        return SizedBox.shrink();
      },
    );
  }
}

/// One account: its balance, pinned, above every transaction in it.
///
/// Built for checking the account against a bank statement, so the balance has
/// to stay on screen while the list scrolls. Periods, totals and charts live on
/// [WalletDetailsPage], which covers all accounts.
class WalletTransactionsPage extends StatelessWidget {
  const WalletTransactionsPage({required this.wallet, super.key});
  final TransactionWallet wallet;

  @override
  Widget build(BuildContext context) {
    String listID = wallet.walletPk + " Wallet Summary";
    return WillPopScope(
      onWillPop: () async {
        if ((globalSelectedID.value[listID] ?? []).length > 0) {
          globalSelectedID.value[listID] = [];
          globalSelectedID.notifyListeners();
          return false;
        } else {
          return true;
        }
      },
      child: PageFramework(
        scrollToTopButton: true,
        scrollToBottomButton: true,
        listID: listID,
        dragDownToDismiss: true,
        backgroundColor: Theme.of(context).colorScheme.background,
        title: wallet.name,
        capitalizeTitle: false,
        floatingActionButton: AnimateFABDelayed(
          fab: AddFAB(
            tooltip: "add-transaction".tr(),
            openPage: AddTransactionPage(
              routesToPopAfterDelete: RoutesToPopAfterDelete.One,
            ),
          ),
        ),
        actions: [
          CustomPopupMenuButton(
            showButtons: enableDoubleColumn(context),
            // Small headers (always the case on iOS) would otherwise move
            // search into the overflow menu
            forceKeepOutFirst: true,
            items: [
              DropdownItemMenu(
                id: "search-transactions",
                label: "search-transactions".tr(),
                icon: appStateSettings["outlinedIcons"]
                    ? Icons.search_outlined
                    : Icons.search_rounded,
                action: () {
                  pushRoute(
                    context,
                    TransactionsSearchPage(
                      initialFilters:
                          SearchFilters(walletPks: [wallet.walletPk]),
                    ),
                  );
                },
              ),
              DropdownItemMenu(
                id: "edit-account",
                label: "edit-account".tr(),
                icon: appStateSettings["outlinedIcons"]
                    ? Icons.edit_outlined
                    : Icons.edit_rounded,
                action: () {
                  pushRoute(
                    context,
                    AddWalletPage(
                      wallet: wallet,
                      routesToPopAfterDelete: RoutesToPopAfterDelete.All,
                    ),
                  );
                },
              ),
              DropdownItemMenu(
                id: "correct-total-balance",
                label: "correct-total-balance".tr(),
                icon: appStateSettings["outlinedIcons"]
                    ? Icons.library_add_outlined
                    : Icons.library_add_rounded,
                action: () {
                  openBottomSheet(
                    context,
                    fullSnap: true,
                    CorrectBalancePopup(wallet: wallet),
                  );
                },
              ),
              DropdownItemMenu(
                id: "transfer-balance",
                label: "transfer-balance".tr(),
                icon: appStateSettings["outlinedIcons"]
                    ? Icons.compare_arrows_outlined
                    : Icons.compare_arrows_rounded,
                action: () {
                  openBottomSheet(
                    context,
                    fullSnap: true,
                    TransferBalancePopup(
                        wallet: wallet, allowEditWallet: false),
                  );
                },
              ),
            ],
          ),
        ],
        slivers: [
          SliverPinnedHeader(
            child: Container(
              // Opaque, the transactions scroll underneath
              color: Theme.of(context).colorScheme.background,
              padding: EdgeInsetsDirectional.symmetric(
                horizontal: getHorizontalPaddingConstrained(context) + 13,
                vertical: 8,
              ),
              child: TransactionsAmountBox(
                label: "account-total".tr(),
                getTextColor: (double amount) => getNetTotalColor(
                    context, amount,
                    decimals: wallet.decimals),
                absolute: false,
                currencyKey: Provider.of<AllWallets>(context)
                    .indexedByPk[appStateSettings["selectedWalletPk"]]
                    ?.currency,
                totalWithCountStream: database.watchTotalWithCountOfWallet(
                  isIncome: null,
                  allWallets: Provider.of<AllWallets>(context),
                  searchFilters: SearchFilters(walletPks: [wallet.walletPk]),
                ),
                textColor: getColor(context, "black"),
              ),
            ),
          ),
          TransactionEntries(
            null,
            null,
            renderType:
                appStateSettings["appAnimations"] != AppAnimations.all.index
                    ? TransactionEntriesRenderType.sliversNotSticky
                    : TransactionEntriesRenderType.slivers,
            listID: listID,
            futurePastDividerColor: Colors.transparent,
            noResultsMessage: "no-transactions-found".tr(),
            searchFilters: SearchFilters(walletPks: [wallet.walletPk]),
          ),
          SliverToBoxAdapter(child: SizedBox(height: 50)),
        ],
        selectedTransactionsAppBar: SelectedTransactionsAppBar(pageID: listID),
      ),
    );
  }
}

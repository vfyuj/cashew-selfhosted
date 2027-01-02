import 'package:cashew_selfhosted/colors.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/functions.dart';
import 'package:cashew_selfhosted/pages/addButton.dart';
import 'package:cashew_selfhosted/pages/addObjectivePage.dart';
import 'package:cashew_selfhosted/pages/addTransactionPage.dart';
import 'package:cashew_selfhosted/pages/editObjectivesPage.dart';
import 'package:cashew_selfhosted/pages/objectivesListPage.dart';
import 'package:cashew_selfhosted/pages/upcomingOverdueTransactionsPage.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/animatedExpanded.dart';
import 'package:cashew_selfhosted/widgets/button.dart';
import 'package:cashew_selfhosted/widgets/fab.dart';
import 'package:cashew_selfhosted/widgets/openBottomSheet.dart';
import 'package:cashew_selfhosted/widgets/openPopup.dart';
import 'package:cashew_selfhosted/widgets/selectedTransactionsAppBar.dart';
import 'package:cashew_selfhosted/widgets/fadeIn.dart';
import 'package:cashew_selfhosted/widgets/framework/pageFramework.dart';
import 'package:cashew_selfhosted/widgets/slidingSelectorIncomeExpense.dart';
import 'package:cashew_selfhosted/widgets/transactionEntry/transactionEntry.dart';
import 'package:cashew_selfhosted/widgets/viewAllTransactionsButton.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:implicitly_animated_reorderable_list/implicitly_animated_reorderable_list.dart';
import 'package:implicitly_animated_reorderable_list/transitions.dart';
import 'package:cashew_selfhosted/widgets/textInput.dart';

class CreditDebtTransactions extends StatefulWidget {
  const CreditDebtTransactions({required this.isCredit, super.key});
  final bool? isCredit;

  @override
  State<CreditDebtTransactions> createState() => CreditDebtTransactionsState();
}

class CreditDebtTransactionsState extends State<CreditDebtTransactions> {
  String pageId = "CreditDebt";
  late bool? isCredit = widget.isCredit;
  String? searchValue;
  bool showClosed = false;
  FocusNode _searchFocusNode = FocusNode();
  GlobalKey<PageFrameworkState> pageState = GlobalKey();

  void scrollToTop() {
    pageState.currentState?.scrollToTop();
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    super.dispose();
  }

  AddObjectivePage addLoanPage() => AddObjectivePage(
        routesToPopAfterDelete: RoutesToPopAfterDelete.None,
        objectiveType: ObjectiveType.loan,
        selectedIncome: isCredit ?? true,
      );

  Widget closedLoansButton() => SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsetsDirectional.symmetric(vertical: 10),
          child: Center(
            child: LowKeyButton(
              onTap: () => setState(() => showClosed = !showClosed),
              text: showClosed
                  ? "hide-closed-loans".tr()
                  : "show-closed-loans".tr(),
            ),
          ),
        ),
      );

  /// Every loan, open or closed. Some have a page of their own, others are a
  /// single transaction; the reader sees one list.
  List<Widget> loanList({required bool closed}) => [
        ObjectiveListDifferenceLoan(
            searchFor: searchValue, closedLoans: closed),
        ObjectiveList(
          showExamplesIfEmpty: false,
          objectiveType: ObjectiveType.loan,
          showAddButton: false,
          searchFor: searchValue,
          isIncome: isCredit,
          closedLoans: closed,
        ),
        singleTransactionLoans(closed: closed),
      ];

  Widget singleTransactionLoans({required bool closed}) {
    return StreamBuilder<List<Transaction>>(
      stream: database.watchAllCreditDebtTransactions(isCredit, searchValue,
          closed: closed),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return SliverImplicitlyAnimatedList<Transaction>(
            spawnIsolate: false,
            items: snapshot.data!,
            areItemsTheSame: (a, b) => a.transactionPk == b.transactionPk,
            insertDuration: Duration(milliseconds: 500),
            removeDuration: Duration(milliseconds: 500),
            updateDuration: Duration(milliseconds: 500),
            itemBuilder: (BuildContext context, Animation<double> animation,
                Transaction item, int index) {
              return SizeFadeTransition(
                sizeFraction: 0.7,
                key: ValueKey(item.transactionPk),
                curve: Curves.easeInOut,
                animation: animation,
                child: TransactionEntry(
                  openPage: AddTransactionPage(
                    transaction: item,
                    routesToPopAfterDelete: RoutesToPopAfterDelete.One,
                  ),
                  transaction: item,
                  listID: "CreditDebt",
                  key: ValueKey(item.transactionPk),
                  transactionAfter:
                      nullIfIndexOutOfRange(snapshot.data!, index + 1),
                  transactionBefore:
                      nullIfIndexOutOfRange(snapshot.data!, index - 1),
                ),
              );
            },
          );
        } else {
          return SliverToBoxAdapter();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    List<Widget> loanInfoAppBar = [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsetsDirectional.only(bottom: 8.0),
          child: CenteredAmountAndNumTransactions(
            totalWithCountStream: database.watchTotalWithCountOfCreditDebt(
              allWallets: Provider.of<AllWallets>(context),
              isCredit: isCredit,
              searchString: searchValue,
            ),
            totalWithCountStream2:
                database.watchTotalWithCountOfCreditDebtLoansOffset(
              allWallets: Provider.of<AllWallets>(context),
              isCredit: isCredit,
              searchString: searchValue,
            ),
            showIncomeArrow: false,
            getInitialText: (totalAmount) {
              if (totalAmount < 0) {
                return "you-get".tr();
              } else if (totalAmount > 0) {
                return "you-owe".tr();
              } else {
                return null;
              }
            },
            getTextColor: (totalAmount) {
              return isCredit == null
                  ? totalAmount == 0
                      ? getColor(context, "black")
                      : totalAmount < 0
                          ? getColor(context, "unPaidUpcoming")
                          : getColor(context, "unPaidOverdue")
                  : isCredit == true
                      ? getColor(context, "unPaidUpcoming")
                      : getColor(context, "unPaidOverdue");
            },
            textColor: Colors.black,
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(
              horizontal: getHorizontalPaddingConstrained(context)),
          child: Row(
            children: [
              SizedBox(width: 13),
              Flexible(
                child: AnimatedSize(
                  clipBehavior: Clip.none,
                  duration: Duration(milliseconds: 500),
                  child: SlidingSelectorIncomeExpense(
                    useHorizontalPaddingConstrained: false,
                    initialIndex: isCredit == null
                        ? 0
                        : isCredit == true
                            ? 1
                            : 2,
                    onSelected: (int index) {
                      if (index == 1)
                        isCredit = null;
                      else if (index == 2)
                        isCredit = true;
                      else if (index == 3) isCredit = false;
                      setState(() {});
                    },
                    options: ["all", "lent", "borrowed"],
                    customPadding: EdgeInsetsDirectional.zero,
                  ),
                ),
              ),
              AnimatedSizeSwitcher(
                child: searchValue == null
                    ? Padding(
                        padding: const EdgeInsetsDirectional.only(start: 7.0),
                        child: ButtonIcon(
                          key: ValueKey(1),
                          onTap: () {
                            setState(() {
                              searchValue = "";
                            });
                            _searchFocusNode.requestFocus();
                          },
                          icon: Icons.search,
                        ),
                      )
                    : Container(
                        key: ValueKey(2),
                      ),
              ),
              SizedBox(width: 13),
            ],
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(
              horizontal: getHorizontalPaddingConstrained(context)),
          child: AnimatedExpanded(
            expand: searchValue != null,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(top: 8),
              child: TextInput(
                labelText: "search-loans-placeholder".tr(),
                icon: appStateSettings["outlinedIcons"]
                    ? Icons.search_outlined
                    : Icons.search_rounded,
                focusNode: _searchFocusNode,
                onSubmitted: (value) {
                  setState(() {
                    searchValue = value == "" ? null : value;
                  });
                },
                onChanged: (value) {
                  setState(() {
                    searchValue = value == "" ? null : value;
                  });
                },
                autoFocus: false,
              ),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(height: 10),
      ),
    ];

    return WillPopScope(
      onWillPop: () async {
        if ((globalSelectedID.value[pageId] ?? []).length > 0) {
          globalSelectedID.value[pageId] = [];
          globalSelectedID.notifyListeners();
          return false;
        } else {
          return true;
        }
      },
      child: PageFramework(
        key: pageState,
        resizeToAvoidBottomInset: true,
        floatingActionButton: AnimateFABDelayed(
          fab: AddFAB(tooltip: "add-loan".tr(), openPage: addLoanPage()),
        ),
        actions: [
          IconButton(
            padding: EdgeInsetsDirectional.all(15),
            tooltip: "edit-loans".tr(),
            onPressed: () => pushRoute(
              context,
              EditObjectivesPage(objectiveType: ObjectiveType.loan),
            ),
            icon: Icon(
              appStateSettings["outlinedIcons"]
                  ? Icons.edit_outlined
                  : Icons.edit_rounded,
              color: Theme.of(context).colorScheme.onSecondaryContainer,
            ),
          ),
        ],
        listID: pageId,
        title: "loans".tr(),
        dragDownToDismiss: true,
        slivers: [
          ...loanInfoAppBar,
          ...loanList(closed: false),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsetsDirectional.symmetric(
                  horizontal: 13, vertical: 7),
              child: AddButton(
                onTap: () {},
                openPage: addLoanPage(),
                width: null,
                height: 100,
              ),
            ),
          ),
          closedLoansButton(),
          if (showClosed) ...loanList(closed: true),
          SliverToBoxAdapter(child: SizedBox(height: 75)),
        ],
        selectedTransactionsAppBar: SelectedTransactionsAppBar(
          pageID: pageId,
          enableSettleAllButton: true,
        ),
      ),
    );
  }
}

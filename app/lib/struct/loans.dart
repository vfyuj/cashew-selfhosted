import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/functions.dart';
import 'package:cashew_selfhosted/pages/addTransactionPage.dart';
import 'package:cashew_selfhosted/pages/objectivesListPage.dart';
import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/globalSnackbar.dart';
import 'package:cashew_selfhosted/widgets/openPopup.dart';
import 'package:cashew_selfhosted/widgets/openSnackbar.dart';
import 'package:cashew_selfhosted/widgets/transactionEntry/transactionLabel.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// What is still owed on one loan with a page of its own, in the primary currency.
///
/// [net] is the sum of its paid transactions as stored: money lent out is
/// negative, money borrowed is positive, and repayments are the opposite.
/// [offset] is the loan's own starting adjustment.
class LoanBalance {
  LoanBalance({
    required this.objective,
    required double net,
    required double offset,
    required this.hasTransactions,
    required int decimals,
  }) : remaining = double.parse((offset + (objective.income ? -net : net))
            .toStringAsFixed(decimals));

  final Objective objective;
  final bool hasTransactions;

  /// Zero or less once it is paid off. A running tab ([getIsDifferenceOnlyLoan])
  /// can go below zero: it is then owed the other way round.
  final double remaining;

  bool get isSettled =>
      hasTransactions &&
      (getIsDifferenceOnlyLoan(objective) ? remaining == 0 : remaining <= 0);

  /// Nothing left to do with it: paid off, or closed by hand.
  bool get isClosed => objective.archived || isSettled;

  /// Whether the payment that settles it is money coming in.
  bool get settlesAsIncome =>
      remaining >= 0 ? objective.income : !objective.income;
}

/// Opens a new transaction for everything still owed, filled in like the last
/// payment was. Saving it closes the loan.
Future<void> payOffLoan(BuildContext context, LoanBalance balance) async {
  final AllWallets allWallets = Provider.of<AllWallets>(context, listen: false);
  final Objective objective = balance.objective;
  final bool income = balance.settlesAsIncome;
  final List<Transaction> recorded =
      await database.getLoanTransactions(objective.objectivePk);
  final Transaction? lastPayment =
      recorded.where((t) => t.income == income).firstOrNull;
  final TransactionWallet? wallet = allWallets.indexedByPk[
      (lastPayment ?? recorded.firstOrNull)?.walletFk ?? objective.walletFk];
  final Map<String, DateTime> archived = await database.getArchivedCategories();
  Future<TransactionCategory?> usable(String? pk) async =>
      pk == null || archived.containsKey(pk)
          ? null
          : await database.getCategoryInstanceOrNull(pk);
  final TransactionCategory? category = await usable(lastPayment?.categoryFk);
  final TransactionCategory? subCategory =
      category == null ? null : await usable(lastPayment?.subCategoryFk);
  final double amount = double.parse((balance.remaining.abs() /
          amountRatioToPrimaryCurrency(allWallets, wallet?.currency))
      .toStringAsFixed(wallet?.decimals ?? 2));
  if (!context.mounted) return;
  await pushRoute(
    context,
    AddTransactionPage(
      selectedObjective: objective,
      selectedIncome: income,
      selectedAmount: income ? amount : -amount,
      selectedWallet: wallet,
      selectedCategory: category,
      selectedSubCategory: subCategory,
      startInitialAddTransactionSequence: false,
      routesToPopAfterDelete: RoutesToPopAfterDelete.One,
    ),
  );
  // The amount and account can be changed before saving, so look at what was
  // recorded rather than assuming the loan is now paid.
  final LoanBalance? after = (await database
      .watchLoanBalances(allWallets)
      .first)[objective.objectivePk];
  // A running tab stays open for next time; being settled already hides it.
  if (after != null &&
      after.isSettled &&
      getIsDifferenceOnlyLoan(objective) == false) {
    await closeLoan(after.objective);
  }
}

/// Takes a loan out of the lists and off the home page. Nothing is recorded, so
/// account balances stay as they are, and it can be reopened.
Future<void> closeLoan(Objective loan) async {
  await database
      .createOrUpdateObjective(loan.copyWith(archived: true, pinned: false));
  openSnackbar(SnackbarMessage(
    title: "loan-closed".tr(),
    description: loan.name,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.check_circle_outlined
        : Icons.check_circle_rounded,
  ));
}

Future<void> reopenLoan(Objective loan) =>
    database.createOrUpdateObjective(loan.copyWith(archived: false));

Future<void> forgiveLoanPopup(BuildContext context, LoanBalance balance) async {
  final AllWallets allWallets = Provider.of<AllWallets>(context, listen: false);
  if (await _confirmForgiving(
    context,
    subtitle: balance.objective.name +
        ": " +
        convertToMoney(allWallets, balance.remaining.abs()),
    description: "forgive-loan-description".tr(),
  )) await closeLoan(balance.objective);
}

/// For a loan kept as a single transaction. Its money did move and is not coming
/// back, so it becomes an ordinary expense (or income, when it was borrowed) and
/// account balances do not change.
Future<void> forgiveOneTimeLoanPopup(
    BuildContext context, Transaction transaction) async {
  if (await _confirmForgiving(
    context,
    subtitle: await getTransactionLabel(transaction),
    description: "forgive-one-time-loan-description".tr(),
  ))
    await database.createOrUpdateTransaction(
        transaction.copyWith(type: const Value(null), paid: true));
}

Future<bool> _confirmForgiving(BuildContext context,
    {required String subtitle, required String description}) async {
  final dynamic result = await openPopup(
    context,
    title: "forgive-loan-question".tr(),
    subtitle: subtitle,
    description: description,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.volunteer_activism_outlined
        : Icons.volunteer_activism_rounded,
    onCancelLabel: "cancel".tr(),
    onCancel: () => popRoute(context, false),
    onSubmitLabel: "forgive-loan".tr(),
    onSubmit: () => popRoute(context, true),
  );
  return result == true;
}

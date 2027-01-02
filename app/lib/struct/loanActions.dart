import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:drift/drift.dart';

// What the interface does to loans and goals, which share one table. As in
// ledgerActions.dart, every function is a single command.

/// Writes a new loan or goal, or a changed one. A new one goes last.
Future<void> saveObjective(Objective objective, {required bool isNew}) =>
    database.transaction(() async {
      final order = isNew
          ? (await (database.select(database.objectives)
                    ..where((o) => o.type.equalsValue(objective.type)))
                  .get())
              .length
          : objective.order;
      await database.createOrUpdateObjective(objective.copyWith(order: order));
    });

/// A new loan and the money that moved with it: out of the account when it was
/// lent, into it when it was borrowed. [sum] is in the account's currency.
Future<void> addLoan({
  required Objective loan,
  required String recordPk,
  required String walletPk,
  required double sum,
  required String correctionName,
}) =>
    database.transaction(() async {
      await ensureCorrectionCategory(correctionName);
      await saveObjective(loan, isNew: true);
      await database.createOrUpdateTransaction(Transaction(
        transactionPk: recordPk,
        name: '',
        amount: loan.income ? -sum : sum,
        note: '',
        categoryFk: '0',
        walletFk: walletPk,
        dateCreated: loan.dateCreated,
        income: !loan.income,
        paid: true,
        skipPaid: false,
        objectiveLoanFk: loan.objectivePk,
      ));
    });

/// A loan kept as one transaction becomes a loan with payments, under the same
/// key. No balance moves: the transaction stays as the record of the loan.
Future<void> splitSingleLoan(Transaction single,
    {required String name}) async {
  final category = await database.getCategoryInstanceOrNull(single.categoryFk);
  await saveObjective(
    Objective(
      objectivePk: single.transactionPk,
      type: ObjectiveType.loan,
      name: name,
      amount: 0,
      order: 0,
      colour: category?.colour,
      iconName: category?.iconName,
      emojiIconName: category?.emojiIconName,
      dateCreated: single.dateCreated,
      income: !single.income,
      pinned: false,
      archived: false,
      walletFk: single.walletFk,
    ),
    isNew: true,
  );
  await database.createOrUpdateTransaction(single.copyWith(
      type: const Value(null),
      paid: true,
      objectiveLoanFk: Value(single.transactionPk)));
}

/// Closes a loan with something left on it, or opens it again. Balances stay.
Future<void> closeObjective(String objectivePk, {required bool closed}) =>
    database.transaction(() async {
      final now = await database.getObjectiveInstance(objectivePk);
      await database.createOrUpdateObjective(now.copyWith(archived: closed));
    });

/// Deletes a loan with the payments recorded only for it. A transaction that
/// has a category of its own stays and just leaves the loan. Returns files
/// that nothing needs any more.
Future<List<String>> deleteLoan(Objective loan) =>
    database.transaction(() async {
      final own = await (database.select(database.transactions)
            ..where((t) =>
                t.objectiveLoanFk.equals(loan.objectivePk) &
                t.categoryFk.equals('0') &
                t.pairedTransactionFk.isNull()))
          .get();
      final files = [
        for (final t in own) ...await setAttachments(t.transactionPk, const [])
      ];
      await deleteWithSides(own);
      await database.deleteObjective(
          null, await database.getObjectiveInstance(loan.objectivePk));
      return files;
    });

/// Transactions of a goal stay, only the goal goes.
Future<void> deleteGoal(Objective goal) => database.transaction(() async =>
    database.deleteObjective(
        null, await database.getObjectiveInstance(goal.objectivePk)));

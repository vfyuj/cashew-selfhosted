import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/trash.dart';
import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:drift/drift.dart';

// What the interface does to several rows at once. Every function is a single
// command: it either happens whole or throws a WriteFailure and leaves nothing.

/// The other side of a transfer. Only the stored link counts, never the time
/// and not the category: a side may count as spending in one.
Future<Transaction?> otherSide(Transaction transaction) async {
  return (database.select(database.transactions)
        ..where((t) =>
            t.pairedTransactionFk.equals(transaction.transactionPk) |
            t.transactionPk.equals(transaction.pairedTransactionFk ?? ''))
        ..limit(1))
      .getSingleOrNull();
}

Future<List<Transaction>> _sides(Transaction transaction) async {
  final other = await otherSide(transaction);
  return [transaction, if (other != null) other];
}

bool isRepeating(Transaction t) =>
    t.type == TransactionSpecialType.repetitive ||
    t.type == TransactionSpecialType.subscription;

/// Planned and not settled yet: paid, skipped and lent money are not.
bool isDue(Transaction t) =>
    !t.paid &&
    !t.skipPaid &&
    (isRepeating(t) || t.type == TransactionSpecialType.upcoming);

/// When a repeating payment comes next, or null after its last day.
DateTime? nextOccurrence(Transaction t) {
  final every = t.periodLength ?? 0;
  if (every <= 0) return null;
  final d = t.dateCreated;
  DateTime at(int years, int months, int days) => DateTime(d.year + years,
      d.month + months, d.day + days, d.hour, d.minute, d.second);
  final next = switch (t.reoccurrence) {
    RepeatUnit.yearly => at(every, 0, 0),
    RepeatUnit.monthly => at(0, every, 0),
    RepeatUnit.weekly => at(0, 0, every * 7),
    RepeatUnit.daily => at(0, 0, every),
    _ => null,
  };
  if (next == null || (t.endDate?.isBefore(next) ?? false)) return null;
  return next;
}

Future<double> _convert(double amount, String from, String to) async {
  if (from == to) return amount;
  final currency = {
    for (final w in await database.getAllWallets()) w.walletPk: w.currency
  };
  final a = currency[from], b = currency[to];
  if (a == null || b == null || a == b) return amount;
  return amount * (amountRatioFromToCurrency(a, b) ?? 1);
}

/// A repeating payment into a goal ends by itself once the goal is full.
Future<bool> _goalIsFull(Transaction t) async {
  if (t.objectiveFk == null || t.endDate != null) return false;
  final goal = await database.getObjectiveInstance(t.objectiveFk!);
  double total = 0;
  for (final row in await (database.select(database.transactions)
        ..where((x) => x.objectiveFk.equals(goal.objectivePk) & x.paid))
      .get()) {
    total += await _convert(row.amount, row.walletFk, goal.walletFk);
  }
  return total.abs() >= goal.amount.abs();
}

/// Settles [sides] and plans the next occurrence of a repeating payment.
///
/// A payment that was undone keeps createdAnotherFutureTransaction, because its
/// successor already exists. Settling it again must not plan a second one.
Future<void> _settle(List<Transaction> sides,
    Future<Transaction> Function(Transaction) settled) async {
  for (final side in sides) {
    await database.createOrUpdateTransaction((await settled(side))
        .copyWith(createdAnotherFutureTransaction: const Value(true)));
  }
  final first = sides.first;
  if (!isRepeating(first) ||
      first.createdAnotherFutureTransaction == true ||
      await _goalIsFull(first)) return;
  for (final side in sides) {
    final date = nextOccurrence(side);
    if (date == null) return;
    await database.createOrUpdateTransaction(side.copyWith(
      transactionPk: nextPaymentKey(side.transactionPk),
      pairedTransactionFk: Value(side.pairedTransactionFk == null
          ? null
          : nextPaymentKey(side.pairedTransactionFk!)),
      dateCreated: date,
      createdAnotherFutureTransaction: const Value(false),
    ));
  }
}

/// Pays what is due, from [walletPk] if it is not the planned account.
Future<void> payDue(Transaction due, {String? walletPk, DateTime? on}) =>
    database.transaction(() async {
      await _settle(await _sides(due), (side) async {
        final wallet = side.transactionPk == due.transactionPk
            ? walletPk ?? side.walletFk
            : side.walletFk;
        return side.copyWith(
          paid: true,
          walletFk: wallet,
          amount: await _convert(side.amount, side.walletFk, wallet),
          dateCreated: on ?? DateTime.now(),
          originalDateDue: Value(side.dateCreated),
        );
      });
    });

/// The first of a repeating payment is paid already, so only the next one is
/// planned.
Future<void> startRepeating(Transaction first) =>
    database.transaction(() async => _settle([
          for (final side in await _sides(first)) side.copyWith(paid: false)
        ], (side) async => side.copyWith(paid: true)));

/// Puts a payment back with the day it was due. Later ones stay as they are.
Future<void> undoPayment(Transaction payment) => database.transaction(() async {
      for (final side in await _sides(payment)) {
        await database.createOrUpdateTransaction(side.copyWith(
          paid: false,
          dateCreated: side.originalDateDue ?? side.dateCreated,
          originalDateDue: const Value(null),
        ));
      }
    });

Future<void> skipDue(Transaction due) => database.transaction(() async =>
    _settle(await _sides(due), (side) async => side.copyWith(skipPaid: true)));

Future<void> returnSkipped(Transaction skipped) =>
    database.transaction(() async {
      for (final side in await _sides(skipped)) {
        await database
            .createOrUpdateTransaction(side.copyWith(skipPaid: false));
      }
    });

/// The same transactions again, as of [now]. A transfer is copied whole. Nothing
/// repeats in a copy, and files stay with the purchase they belong to.
Future<void> duplicateWithSides(Iterable<Transaction> chosen, DateTime now) =>
    database.transaction(() async {
      final seen = <String>{};
      for (final transaction in chosen) {
        final sides = await _sides(transaction);
        if (!sides.every((t) => seen.add(t.transactionPk))) continue;
        final keys = {for (final t in sides) t.transactionPk: uuid.v4()};
        // The side another one points at comes first.
        sides.sort((a, b) => a.pairedTransactionFk == null ? -1 : 1);
        for (final t in sides) {
          final planned = isRepeating(t) ||
              t.type == TransactionSpecialType.upcoming;
          await database.createOrUpdateTransaction(t.copyWith(
            transactionPk: keys[t.transactionPk],
            pairedTransactionFk: Value(keys[t.pairedTransactionFk]),
            dateCreated: now,
            originalDateDue: Value(now),
            type: planned ? const Value(null) : const Value.absent(),
            paid: true,
            skipPaid: false,
            createdAnotherFutureTransaction: const Value(false),
            periodLength: const Value(null),
            reoccurrence: const Value(null),
            endDate: const Value(null),
          ));
        }
      }
    });

/// Deletes transactions with the other side of every transfer among them.
Future<void> deleteWithSides(Iterable<Transaction> chosen) =>
    database.transaction(() async {
      final keys = <String>{};
      for (final transaction in chosen) {
        keys.addAll((await _sides(transaction)).map((t) => t.transactionPk));
      }
      await _delete(keys);
    });

/// Deletes one side of a transfer. The other one keeps its account's balance as
/// a correction. Neither points at the other any more, so bringing the deleted
/// one back later cannot tie it to something that has become an expense.
Future<void> deleteOneSide(Transaction side) => database.transaction(() async {
      for (final t in await _sides(side)) {
        if (t.pairedTransactionFk != null) {
          await database.createOrUpdateTransaction(
              t.copyWith(pairedTransactionFk: const Value(null)));
        }
      }
      await _delete({side.transactionPk});
    });

Future<void> _delete(Set<String> keys) => database.transaction(() async {
      final files = await (database.select(database.attachments)
            ..where((a) => a.transactionFk.isIn(keys)))
          .get();
      for (final key in keys) {
        removedAttachments[key] = [
          for (final f in files)
            if (f.transactionFk == key) f
        ];
      }
      await database.deleteTransactions(keys.toList());
    });

/// Brings deleted transactions back with everything that hung on them.
Future<void> restoreDeleted(Iterable<Transaction> deleted) =>
    database.transaction(() async {
      for (final transaction in deleted) {
        final key = transaction.transactionPk;
        await database.createOrUpdateTransaction(transaction);
        for (final file in removedAttachments[key] ?? const <Attachment>[]) {
          await database
              .into(database.attachments)
              .insertOnConflictUpdate(file);
        }
        await (database.delete(database.deletedTransactions)
              ..where((t) => t.transactionPk.equals(key)))
            .go();
      }
    }).then((_) {
      final keys = deleted.map((t) => t.transactionPk).toSet();
      recentlyDeleted.removeWhere((t) => keys.contains(t.transactionPk));
    });

/// Makes [files] the whole list of a transaction's attachments. Returns the
/// stored files nothing in the household needs any more.
Future<List<String>> setAttachments(
        String transactionPk, Iterable<String> files) =>
    database.transaction(() async {
      final wanted = files.toSet();
      final now = await (database.select(database.attachments)
            ..where((a) => a.transactionFk.equals(transactionPk)))
          .get();
      final dropped = now.where((a) => !wanted.contains(a.file)).toList();
      for (final attachment in dropped) {
        await database.delete(database.attachments).delete(attachment);
      }
      for (final file in wanted.difference({for (final a in now) a.file})) {
        await database.into(database.attachments).insert(Attachment(
            attachmentPk: '$transactionPk:$file',
            transactionFk: transactionPk,
            file: file,
            dateCreated: DateTime.now()));
      }
      return [for (final a in dropped) a.file];
    });

/// Removes stored files. The server keeps one that something still uses, and a
/// file left behind by a lost connection harms nobody.
Future<void> deleteUnusedFiles(Iterable<String> files) async {
  for (final file in files) {
    try {
      await deleteAttachmentFile(file);
    } catch (_) {}
  }
}

/// Payments planned from an archived account move to the main one, and
/// transfers planned to or from it stop.
Future<void> archiveWallet(String walletPk) => database.transaction(() async {
      final main = appStateSettings['selectedWalletPk'] as String;
      if (walletPk == main) throw StateError('the main account');
      final planned = await (database.select(database.transactions)
            ..where((t) => t.walletFk.equals(walletPk) & t.paid.not()))
          .get();
      for (final due in planned.where(isDue)) {
        final other = await otherSide(due);
        if (other != null) {
          await deleteWithSides([due]);
        } else {
          await database.createOrUpdateTransaction(due.copyWith(
            walletFk: main,
            amount: await _convert(due.amount, walletPk, main),
          ));
        }
      }
      await database.into(database.archivedWallets).insertOnConflictUpdate(
          ArchivedWallet(walletPk: walletPk, archivedAt: DateTime.now()));
    });

Future<void> unarchiveWallet(String walletPk) =>
    database.transaction(() => (database.delete(database.archivedWallets)
          ..where((w) => w.walletPk.equals(walletPk)))
        .go());

/// The hidden category of transfers and corrections.
Future<void> ensureCorrectionCategory(String name) async {
  if (await database.getCategoryInstanceOrNull('0') != null) return;
  await database.createOrUpdateCategory(TransactionCategory(
    categoryPk: '0',
    name: name,
    dateCreated: DateTime.now(),
    order: 0,
    income: false,
    iconName: 'charts.png',
  ));
}

/// Changes a balance by [difference] with a record of its own. The same
/// [key] never adds a second one.
Future<void> correctBalance(String walletPk, double difference,
        {required String categoryName, required String key}) =>
    database.transaction(() async {
      await ensureCorrectionCategory(categoryName);
      await database.createOrUpdateTransaction(Transaction(
        transactionPk: key,
        name: '',
        amount: difference,
        categoryFk: '0',
        walletFk: walletPk,
        dateCreated: DateTime.now(),
        income: difference > 0,
        paid: true,
        skipPaid: false,
      ));
    });

/// Points plans, goals and loans kept in [from]'s currency at [to].
Future<void> _moveSums(String from, String to) async {
  Future<double> sum(double amount) => _convert(amount, from, to);
  final now = Value(DateTime.now());
  final db = database;
  for (final e in await (db.select(db.categoryEnvelopes)
        ..where((t) => t.walletFk.equals(from)))
      .get()) {
    await db.createOrUpdateCategoryEnvelope(
        e.copyWith(walletFk: to, amount: await sum(e.amount)));
  }
  for (final o in await (db.select(db.objectives)
        ..where((t) => t.walletFk.equals(from)))
      .get()) {
    await db.createOrUpdateObjective(
        o.copyWith(walletFk: to, amount: await sum(o.amount)));
  }
  await (db.update(db.scannerTemplates)..where((t) => t.walletFk.equals(from)))
      .write(ScannerTemplatesCompanion(
          walletFk: Value(to), dateTimeModified: now));
}

Future<void> _dropWallet(String walletPk) async {
  await unarchiveWallet(walletPk);
  await (database.delete(database.wallets)
        ..where((w) => w.walletPk.equals(walletPk)))
      .go();
}

/// Moves everything from one account into another of the same currency.
Future<void> mergeWallets(String from, String to) =>
    database.transaction(() async {
      if (from == to) throw StateError('the same account');
      await (database.update(database.transactions)
            ..where((t) => t.walletFk.equals(from)))
          .write(TransactionsCompanion(
              walletFk: Value(to), dateTimeModified: Value(DateTime.now())));
      await _moveSums(from, to);
      await _dropWallet(from);
    });

/// Deletes an account with its transactions. What was planned in its currency
/// goes to [heir]. The other accounts keep their balances: their sides of
/// transfers stay as corrections. Returns the files of deleted transactions.
Future<List<String>> deleteWalletWithAll(String walletPk, String heir) =>
    database.transaction(() async {
      if (walletPk == heir) throw StateError('the same account');
      final db = database;
      final rows = await (db.select(db.transactions)
            ..where((t) => t.walletFk.equals(walletPk)))
          .get();
      final keys = [for (final t in rows) t.transactionPk];
      final files = await (db.select(db.attachments)
            ..where((a) => a.transactionFk.isIn(keys)))
          .get();
      for (final other in await (db.select(db.transactions)
            ..where((t) =>
                t.pairedTransactionFk.isIn(keys) &
                t.walletFk.equals(walletPk).not()))
          .get()) {
        await db.createOrUpdateTransaction(
            other.copyWith(pairedTransactionFk: const Value(null)));
      }
      await db.deleteTransactions(keys);
      await _moveSums(walletPk, heir);
      await _dropWallet(walletPk);
      return [for (final f in files) f.file];
    });

/// Writes the places that changed when categories are shown as [ordered].
Future<void> orderCategories(List<TransactionCategory> ordered) =>
    database.transaction(() async {
      for (final (i, c) in ordered.indexed) {
        if (c.order != i) {
          await database.createOrUpdateCategory(c.copyWith(order: i));
        }
      }
    });

/// Turns an expense category into income or back. Its money moves the other
/// way, except loans and transfers: there a category decides nothing.
Future<void> changeCategoryType(String categoryPk, {required bool income}) =>
    database.transaction(() async {
      final db = database;
      for (final c in await (db.select(db.categories)
            ..where((c) =>
                c.categoryPk.equals(categoryPk) |
                c.mainCategoryPk.equals(categoryPk)))
          .get()) {
        if (c.income != income) {
          await db.createOrUpdateCategory(c.copyWith(income: income));
        }
      }
      for (final t in await (db.select(db.transactions)
            ..where((t) => t.categoryFk.equals(categoryPk)))
          .get()) {
        if (isLoanRecord(t) || await otherSide(t) != null) continue;
        await db.createOrUpdateTransaction(
            t.copyWith(amount: -t.amount, income: !t.income));
      }
    });

bool isLoanRecord(Transaction t) =>
    t.objectiveLoanFk != null ||
    t.type == TransactionSpecialType.credit ||
    t.type == TransactionSpecialType.debt;

/// Deletes a category with its transactions, or a subcategory without them. A
/// side of a transfer stays as a plain transfer: its money did move.
/// Returns the files of deleted transactions.
Future<List<String>> deleteCategoryWithAll(TransactionCategory category) =>
    database.transaction(() async {
      final db = database;
      for (final t in await (db.select(db.transactions)
            ..where((t) => t.categoryFk.equals(category.categoryPk)))
          .get()) {
        if (await otherSide(t) == null) continue;
        await db.createOrUpdateTransaction(
            t.copyWith(categoryFk: '0', subCategoryFk: const Value(null)));
      }
      final files = await (db.select(db.attachments).join([
        innerJoin(
            db.transactions,
            db.transactions.transactionPk
                .equalsExp(db.attachments.transactionFk)),
      ])
            ..where(db.transactions.categoryFk.equals(category.categoryPk)))
          .get();
      await db.deleteCategory(category.categoryPk);
      return [for (final f in files) f.readTable(db.attachments).file];
    });

/// The key of the payment planned after [key]. It is the same on every device
/// and on the server, so two of them never plan the same payment twice.
String nextPaymentKey(String key) {
  final match = RegExp(r'::predict::(\d+)$').firstMatch(key);
  return match == null
      ? '$key::predict::1'
      : '${key.substring(0, match.start)}::predict::${int.parse(match[1]!) + 1}';
}

import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/trash.dart';
import 'package:drift/drift.dart';

export 'platform/shared.dart';

part 'tables.g.dart';

/// The version of the file format: what an export is written in, and the
/// newest file that can be read. Older files are converted while they are read
/// (struct/ledgerBackup.dart), never by a migration. See docs/app/database.md.
const int schemaVersionGlobal = 49;

const int NAME_LIMIT = 250;
const int TITLE_LIMIT = 1000;
const int COLOUR_LIMIT = 50;

/// The largest sum the server accepts.
const double AMOUNT_LIMIT = 999999999999;

// The order of these values is stored in files and on the server.

enum RepeatUnit { custom, daily, weekly, monthly, yearly }

enum TransactionSpecialType {
  upcoming,
  subscription,
  repetitive,

  /// Lent, in one transaction.
  credit,

  /// Borrowed, in one transaction.
  debt,
}

enum ObjectiveType {
  goal,

  /// Lent when it is income, borrowed otherwise.
  loan,
}

@DataClassName('TransactionWallet')
class Wallets extends Table {
  TextColumn get walletPk => text().clientDefault(() => uuid.v4())();
  TextColumn get name => text().withLength(max: NAME_LIMIT)();
  TextColumn get colour => text().withLength(max: COLOUR_LIMIT).nullable()();
  TextColumn get iconName => text().nullable()();
  DateTimeColumn get dateCreated =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get dateTimeModified => dateTime().nullable()();
  IntColumn get order => integer()();
  TextColumn get currency => text().nullable()();
  IntColumn get decimals => integer().withDefault(const Constant(2))();

  @override
  Set<Column> get primaryKey => {walletPk};
}

@DataClassName('Transaction')
class Transactions extends Table {
  TextColumn get transactionPk => text().clientDefault(() => uuid.v4())();

  /// The other side of a transfer, kept by one side only.
  TextColumn get pairedTransactionFk =>
      text().references(Transactions, #transactionPk).nullable()();
  TextColumn get name => text().withLength(max: TITLE_LIMIT)();
  RealColumn get amount => real()();
  TextColumn get categoryFk => text().references(Categories, #categoryPk)();
  TextColumn get subCategoryFk =>
      text().references(Categories, #categoryPk).nullable()();
  TextColumn get walletFk =>
      text().references(Wallets, #walletPk).withDefault(const Constant("0"))();
  DateTimeColumn get dateCreated =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get dateTimeModified => dateTime().nullable()();

  /// The day a payment was planned for. Paying it moves [dateCreated].
  DateTimeColumn get originalDateDue => dateTime().nullable()();
  BoolColumn get income => boolean().withDefault(const Constant(false))();
  IntColumn get periodLength => integer().nullable()();
  IntColumn get reoccurrence => intEnum<RepeatUnit>().nullable()();
  DateTimeColumn get endDate => dateTime().nullable()();
  IntColumn get type => intEnum<TransactionSpecialType>().nullable()();

  /// For lent and borrowed money it is the other way round: true until the
  /// money comes back, so that the balance counts it.
  BoolColumn get paid => boolean().withDefault(const Constant(false))();

  /// Undoing a payment and paying again must not plan the next one twice.
  BoolColumn get createdAnotherFutureTransaction =>
      boolean().withDefault(const Constant(false)).nullable()();
  BoolColumn get skipPaid => boolean().withDefault(const Constant(false))();
  TextColumn get objectiveFk =>
      text().references(Objectives, #objectivePk).nullable()();
  TextColumn get objectiveLoanFk =>
      text().references(Objectives, #objectivePk).nullable()();

  @override
  Set<Column> get primaryKey => {transactionPk};
}

@DataClassName('TransactionCategory')
class Categories extends Table {
  TextColumn get categoryPk => text().clientDefault(() => uuid.v4())();
  TextColumn get name => text().withLength(max: NAME_LIMIT)();
  TextColumn get colour => text().withLength(max: COLOUR_LIMIT).nullable()();
  TextColumn get iconName => text().nullable()();
  TextColumn get emojiIconName => text().nullable()();
  DateTimeColumn get dateCreated =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get dateTimeModified => dateTime().nullable()();
  IntColumn get order => integer()();
  BoolColumn get income => boolean().withDefault(const Constant(false))();

  /// Set for a subcategory only.
  TextColumn get mainCategoryPk =>
      text().references(Categories, #categoryPk).nullable()();

  @override
  Set<Column> get primaryKey => {categoryPk};
}

/// One category's plan for one month. A row exists only for a month whose sum
/// was set by hand; the months after it show the nearest earlier row (see
/// struct/categoryEnvelopes.dart). Nothing creates rows in the background.
///
/// Whether it is a plan to spend or to earn is not stored here. It is read from
/// [Categories.income], so the two can never disagree.
@DataClassName('CategoryEnvelope')
class CategoryEnvelopes extends Table {
  /// "<categoryPk>:<yyyy-MM>", so two devices that plan the same month write
  /// the same row.
  TextColumn get envelopePk => text()();
  TextColumn get categoryFk => text().references(Categories, #categoryPk)();

  /// The first day of a month, at midnight.
  DateTimeColumn get periodStart => dateTime()();
  RealColumn get amount => real()();
  DateTimeColumn get dateTimeModified => dateTime().nullable()();

  /// The account whose currency [amount] is in.
  TextColumn get walletFk =>
      text().references(Wallets, #walletPk).withDefault(const Constant("0"))();

  @override
  Set<Column> get primaryKey => {envelopePk};
}

/// One row means the category is archived: it keeps its transactions and past
/// plans and is only no longer offered.
@DataClassName('ArchivedCategory')
class ArchivedCategories extends Table {
  TextColumn get categoryPk => text().references(Categories, #categoryPk)();

  /// The first day of the first month it has no envelope in.
  DateTimeColumn get archivedFrom => dateTime()();

  @override
  Set<Column> get primaryKey => {categoryPk};
}

/// A file added to a transaction, by the name it is stored under on the server.
@DataClassName('Attachment')
class Attachments extends Table {
  /// "<transactionPk>:<file>", so the same file is never listed twice.
  TextColumn get attachmentPk => text()();
  TextColumn get transactionFk =>
      text().references(Transactions, #transactionPk)();
  TextColumn get file => text()();
  DateTimeColumn get dateCreated => dateTime()();

  @override
  Set<Column> get primaryKey => {attachmentPk};
}

/// One row means the account is archived: it keeps its transactions and balance
/// and is only no longer offered.
@DataClassName('ArchivedWallet')
class ArchivedWallets extends Table {
  TextColumn get walletPk => text().references(Wallets, #walletPk)();
  DateTimeColumn get archivedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {walletPk};
}

/// A profile's settings inside an exported file. One row, as JSON.
@DataClassName('AppSetting')
class AppSettings extends Table {
  IntColumn get settingsPk => integer().autoIncrement()();
  TextColumn get settingsJSON => text()();
  DateTimeColumn get dateUpdated =>
      dateTime().clientDefault(() => DateTime.now())();
}

/// How to read a notification of one bank (struct/notificationScanning.dart).
@DataClassName('ScannerTemplate')
class ScannerTemplates extends Table {
  TextColumn get scannerTemplatePk => text().clientDefault(() => uuid.v4())();
  DateTimeColumn get dateCreated =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get dateTimeModified => dateTime().nullable()();
  TextColumn get templateName => text().withLength(max: NAME_LIMIT)();
  TextColumn get contains => text().withLength(max: NAME_LIMIT)();
  TextColumn get titleTransactionBefore => text().withLength(max: NAME_LIMIT)();
  TextColumn get titleTransactionAfter => text().withLength(max: NAME_LIMIT)();
  TextColumn get amountTransactionBefore =>
      text().withLength(max: NAME_LIMIT)();
  TextColumn get amountTransactionAfter => text().withLength(max: NAME_LIMIT)();
  TextColumn get defaultCategoryFk =>
      text().references(Categories, #categoryPk)();

  /// "-1" means the main account, whichever it is.
  TextColumn get walletFk =>
      text().references(Wallets, #walletPk).withDefault(const Constant("0"))();
  BoolColumn get ignore => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {scannerTemplatePk};
}

/// A goal or a loan. Transactions point at it with [Transactions.objectiveFk]
/// or [Transactions.objectiveLoanFk].
@DataClassName('Objective')
class Objectives extends Table {
  TextColumn get objectivePk => text().clientDefault(() => uuid.v4())();
  IntColumn get type =>
      intEnum<ObjectiveType>().withDefault(const Constant(0))();
  TextColumn get name => text().withLength(max: NAME_LIMIT)();
  RealColumn get amount => real()();
  IntColumn get order => integer()();
  TextColumn get colour => text().withLength(max: COLOUR_LIMIT).nullable()();
  DateTimeColumn get dateCreated =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get endDate => dateTime().nullable()();
  DateTimeColumn get dateTimeModified => dateTime().nullable()();
  TextColumn get iconName => text().nullable()();
  TextColumn get emojiIconName => text().nullable()();
  BoolColumn get income => boolean().withDefault(const Constant(false))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
  TextColumn get walletFk =>
      text().references(Wallets, #walletPk).withDefault(const Constant("0"))();

  @override
  Set<Column> get primaryKey => {objectivePk};
}

/// When the transactions that can still be brought back were deleted. It lives
/// only in the app; the transactions themselves are in struct/trash.dart.
@DataClassName('DeletedTransaction')
class DeletedTransactions extends Table {
  TextColumn get transactionPk => text()();
  DateTimeColumn get deletedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {transactionPk};
}

class AllWallets {
  AllWallets({required this.list, required this.indexedByPk});

  final List<TransactionWallet> list;
  final Map<String, TransactionWallet> indexedByPk;
}

@DriftDatabase(tables: [
  Wallets,
  Transactions,
  Categories,
  AppSettings,
  ScannerTemplates,
  Objectives,
  CategoryEnvelopes,
  ArchivedCategories,
  Attachments,
  ArchivedWallets,
  DeletedTransactions,
])
class FinanceDatabase extends _$FinanceDatabase {
  FinanceDatabase(super.e);

  Map<String, double> serverBalances = {};

  @override
  int get schemaVersion => schemaVersionGlobal;

  // ---- Reading ----

  Future<List<TransactionWallet>> getAllWallets() =>
      (select(wallets)..orderBy([(w) => OrderingTerm.asc(w.order)])).get();

  /// Payments planned between two moments.
  Future<List<Transaction>> getAllUpcomingTransactions(
          {required DateTime startDate, required DateTime endDate}) =>
      (select(transactions)
            ..orderBy([(t) => OrderingTerm.asc(t.dateCreated)])
            ..where((t) =>
                t.skipPaid.equals(false) &
                t.paid.equals(false) &
                t.dateCreated.isBiggerThanValue(startDate) &
                t.dateCreated.isSmallerThanValue(endDate) &
                t.type.isInValues(const [
                  TransactionSpecialType.upcoming,
                  TransactionSpecialType.subscription,
                  TransactionSpecialType.repetitive,
                ])))
          .get();

  Future<List<ScannerTemplate>> getAllScannerTemplates() =>
      (select(scannerTemplates)
            ..orderBy([(s) => OrderingTerm.asc(s.dateCreated)]))
          .get();

  Future<List<CategoryEnvelope>> getAllCategoryEnvelopes() =>
      (select(categoryEnvelopes)
            ..orderBy([(e) => OrderingTerm.asc(e.periodStart)]))
          .get();

  /// Every archived category's key, with the first month it has no envelope in.
  Future<Map<String, DateTime>> getArchivedCategories() async => {
        for (final row in await select(archivedCategories).get())
          row.categoryPk: row.archivedFrom
      };

  Future<TransactionCategory> getCategoryInstance(String categoryPk) =>
      (select(categories)..where((c) => c.categoryPk.equals(categoryPk)))
          .getSingle();

  Future<TransactionCategory?> getCategoryInstanceOrNull(String categoryPk) =>
      (select(categories)..where((c) => c.categoryPk.equals(categoryPk)))
          .getSingleOrNull();

  Future<List<TransactionCategory>> getAllCategories(
          {bool includeSubCategories = false}) =>
      (select(categories)
            ..where((c) => includeSubCategories
                ? const Constant(true)
                : c.mainCategoryPk.isNull())
            ..orderBy([(c) => OrderingTerm.asc(c.order)]))
          .get();

  Future<List<TransactionCategory>> getAllSubCategoriesOfMainCategory(
          String mainCategoryPk) =>
      (select(categories)
            ..where((c) => c.mainCategoryPk.equals(mainCategoryPk))
            ..orderBy([(c) => OrderingTerm.asc(c.order)]))
          .get();

  Future<int> getAmountOfCategories() async =>
      (await getAllCategories()).length;

  Future<int> getAmountOfSubCategories(String mainCategoryPk) async =>
      (await getAllSubCategoriesOfMainCategory(mainCategoryPk)).length;

  Future<Objective> getObjectiveInstance(String objectivePk) =>
      (select(objectives)..where((o) => o.objectivePk.equals(objectivePk)))
          .getSingle();

  Future<Transaction> getTransactionFromPk(String transactionPk) =>
      (select(transactions)
            ..where((t) => t.transactionPk.equals(transactionPk)))
          .getSingle();

  Future<Transaction?> tryGetTransactionFromPk(String transactionPk) =>
      (select(transactions)
            ..where((t) => t.transactionPk.equals(transactionPk)))
          .getSingleOrNull();

  Future<List<Transaction>> getAllTransactionsFromCategory(String categoryPk) =>
      (select(transactions)..where((t) => t.categoryFk.equals(categoryPk)))
          .get();

  Future<List<Transaction>> _inSubcategory(String categoryPk) =>
      (select(transactions)..where((t) => t.subCategoryFk.equals(categoryPk)))
          .get();

  // ---- Accounts, goals and loans ----

  Future<int> createOrUpdateWallet(TransactionWallet wallet) =>
      into(wallets).insert(
          wallet
              .copyWith(
                  name: wallet.name.trim(),
                  dateTimeModified: Value(DateTime.now()))
              .toCompanion(true),
          mode: InsertMode.insertOrReplace);

  Future<int> createOrUpdateObjective(Objective objective) =>
      into(objectives).insert(
          objective
              .copyWith(
                  name: objective.name.trim(),
                  dateTimeModified: Value(DateTime.now()))
              .toCompanion(true),
          mode: InsertMode.insertOrReplace);

  /// Deletes a goal or a loan. Its transactions stay and no longer point at it.
  Future<void> deleteObjective(Objective objective) => transaction(() async {
        final pk = objective.objectivePk;
        final now = Value(DateTime.now());
        await (update(transactions)..where((t) => t.objectiveFk.equals(pk)))
            .write(TransactionsCompanion(
                objectiveFk: const Value(null), dateTimeModified: now));
        await (update(transactions)..where((t) => t.objectiveLoanFk.equals(pk)))
            .write(TransactionsCompanion(
                objectiveLoanFk: const Value(null), dateTimeModified: now));
        await (update(objectives)
              ..where((o) =>
                  o.type.equalsValue(objective.type) &
                  o.order.isBiggerOrEqualValue(objective.order)))
            .write(ObjectivesCompanion.custom(
                order: objectives.order - const Constant(1)));
        await (delete(objectives)..where((o) => o.objectivePk.equals(pk))).go();
      });

  // ---- Envelopes ----

  Future<int> createOrUpdateCategoryEnvelope(CategoryEnvelope envelope) =>
      into(categoryEnvelopes).insert(
          envelope
              .copyWith(dateTimeModified: Value(DateTime.now()))
              .toCompanion(true),
          mode: InsertMode.insertOrReplace);

  Future<void> deleteCategoryEnvelopesInCategory(String categoryPk) =>
      (delete(categoryEnvelopes)..where((e) => e.categoryFk.equals(categoryPk)))
          .go();

  // ---- Categories ----

  /// A subcategory always has the colour of its main category.
  Future<void> createOrUpdateCategory(TransactionCategory category) async {
    final now = Value(DateTime.now());
    final mainPk = category.mainCategoryPk;
    final main =
        mainPk == null ? null : await getCategoryInstanceOrNull(mainPk);
    await into(categories).insert(
        category
            .copyWith(
                name: category.name.trim(),
                colour: main == null
                    ? const Value.absent()
                    : Value(main.colour),
                dateTimeModified: now)
            .toCompanion(true),
        mode: InsertMode.insertOrReplace);
    if (mainPk != null) return;
    final colour = category.colour;
    await (update(categories)
          ..where((c) =>
              c.mainCategoryPk.equals(category.categoryPk) &
              (colour == null
                  ? c.colour.isNotNull()
                  : c.colour.isNull() | c.colour.equals(colour).not())))
        .write(CategoriesCompanion(
            colour: Value(colour), dateTimeModified: now));
  }

  /// Archives [category] from this month, or from the next one when it already
  /// has transactions this month: a month with spending keeps its plan.
  Future<void> archiveCategory(TransactionCategory category, {DateTime? now}) =>
      transaction(() async {
        if (category.categoryPk == balanceCorrectionCategoryPk)
          throw StateError("The balance correction category cannot be archived");
        final month = envelopePeriodStart(now ?? DateTime.now());
        final nextMonth = DateTime(month.year, month.month + 1, 1);
        final usedThisMonth = await (select(transactions)
              ..where((t) =>
                  (t.categoryFk.equals(category.categoryPk) |
                      t.subCategoryFk.equals(category.categoryPk)) &
                  t.dateCreated.isBiggerOrEqualValue(month) &
                  t.dateCreated.isSmallerThanValue(nextMonth))
              ..limit(1))
            .get();
        await into(archivedCategories).insertOnConflictUpdate(ArchivedCategory(
          categoryPk: category.categoryPk,
          archivedFrom: usedThisMonth.isEmpty ? month : nextMonth,
        ));
      });

  Future<void> unarchiveCategory(String categoryPk) =>
      (delete(archivedCategories)
            ..where((a) => a.categoryPk.equals(categoryPk)))
          .go();

  /// Closes the gap that a category leaves in the order of its siblings.
  Future<void> _closeGap(TransactionCategory category) => (update(categories)
        ..where((c) =>
            (category.mainCategoryPk == null
                ? c.mainCategoryPk.isNull()
                : c.mainCategoryPk.equals(category.mainCategoryPk!)) &
            c.order.isBiggerOrEqualValue(category.order)))
      .write(CategoriesCompanion.custom(
          order: categories.order - const Constant(1)));

  /// Deletes a category, its subcategories and everything recorded in them. A
  /// subcategory's transactions stay in the main category.
  Future<void> deleteCategory(String categoryPk) => transaction(() async {
        if (categoryPk == balanceCorrectionCategoryPk) {
          throw StateError("This category cannot be deleted");
        }
        final category = await getCategoryInstance(categoryPk);
        final children = await getAllSubCategoriesOfMainCategory(categoryPk);
        for (final key in [
          categoryPk,
          for (final child in children) child.categoryPk
        ]) {
          await deleteTransactions([
            for (final t in await getAllTransactionsFromCategory(key))
              t.transactionPk
          ]);
          await (update(transactions)
                ..where((t) => t.subCategoryFk.equals(key)))
              .write(TransactionsCompanion(
                  subCategoryFk: const Value(null),
                  dateTimeModified: Value(DateTime.now())));
          await deleteCategoryEnvelopesInCategory(key);
          await unarchiveCategory(key);
        }
        await _closeGap(category);
        await (delete(categories)
              ..where((c) =>
                  c.categoryPk.equals(categoryPk) |
                  c.mainCategoryPk.equals(categoryPk)))
            .go();
      });

  /// Adds the plans of [from] to those of [to]. Nothing happens when one of
  /// them is income and the other is not: such plans cannot be added up.
  Future<void> _foldEnvelopes(
      TransactionCategory from, TransactionCategory to) async {
    if (from.income != to.income ||
        !isEnvelopeEligible(from) ||
        !isEnvelopeEligible(to)) return;
    final all = await getAllCategoryEnvelopes();
    final currencies = {
      for (final wallet in await getAllWallets())
        wallet.walletPk: wallet.currency
    };
    final folded = foldEnvelopes(
      from: all.where((e) => e.categoryFk == from.categoryPk).toList(),
      to: all.where((e) => e.categoryFk == to.categoryPk).toList(),
      toCategoryPk: to.categoryPk,
      fromArchivedFrom: (await getArchivedCategories())[from.categoryPk],
      ratio: (fromWalletPk, toWalletPk) {
        final before = currencies[fromWalletPk];
        final after = currencies[toWalletPk];
        if (before == null || after == null || before == after) return 1;
        return amountRatioFromToCurrency(before, after) ?? 1;
      },
    );
    for (final envelope in folded) {
      await createOrUpdateCategoryEnvelope(envelope);
    }
    await deleteCategoryEnvelopesInCategory(from.categoryPk);
  }

  /// A transaction without a title is shown under its category's name, which it
  /// is about to lose.
  Transaction _keepingName(Transaction transaction, TransactionCategory from) =>
      transaction.name.trim() == ""
          ? transaction.copyWith(name: from.name)
          : transaction;

  Future<void> mergeAndDeleteSubCategory(
          TransactionCategory from, TransactionCategory to) =>
      transaction(() async {
        await updateBatchTransactionsOnly([
          for (final t in await _inSubcategory(from.categoryPk))
            _keepingName(t, from).copyWith(subCategoryFk: Value(to.categoryPk))
        ]);
        await deleteCategory(from.categoryPk);
      });

  Future<void> makeMainCategoryIntoSubcategory(
          TransactionCategory from, TransactionCategory to) =>
      transaction(() async {
        if (from.categoryPk == balanceCorrectionCategoryPk)
          throw StateError("The balance correction category cannot be moved");
        await updateBatchTransactionsOnly([
          for (final t in await getAllTransactionsFromCategory(from.categoryPk))
            _keepingName(t, from).copyWith(
                categoryFk: to.categoryPk,
                subCategoryFk: Value(from.categoryPk))
        ]);
        await _foldEnvelopes(from, to);
        await _closeGap(from);
        await createOrUpdateCategory(from.copyWith(
          mainCategoryPk: Value(to.categoryPk),
          order: await getAmountOfSubCategories(to.categoryPk),
        ));
      });

  Future<void> makeSubcategoryIntoMainCategory(TransactionCategory from) =>
      transaction(() async {
        await updateBatchTransactionsOnly([
          for (final t in await _inSubcategory(from.categoryPk))
            t.copyWith(
                categoryFk: from.categoryPk, subCategoryFk: const Value(null))
        ]);
        await _closeGap(from);
        await createOrUpdateCategory(from.copyWith(
          mainCategoryPk: const Value(null),
          order: await getAmountOfCategories(),
        ));
      });

  /// Moves everything from one main category into another, subcategories
  /// included.
  Future<void> mergeAndDeleteCategory(
          TransactionCategory from, TransactionCategory to) =>
      transaction(() async {
        if (from.categoryPk == balanceCorrectionCategoryPk)
          throw StateError("The balance correction category cannot be moved");
        await updateBatchTransactionsOnly([
          for (final t in await getAllTransactionsFromCategory(from.categoryPk))
            _keepingName(t, from).copyWith(categoryFk: to.categoryPk)
        ]);
        final order = await getAmountOfSubCategories(to.categoryPk);
        final moved = await getAllSubCategoriesOfMainCategory(from.categoryPk);
        for (final (i, sub) in moved.indexed) {
          await createOrUpdateCategory(sub.copyWith(
              mainCategoryPk: Value(to.categoryPk), order: order + i));
        }
        await _foldEnvelopes(from, to);
        await deleteCategory(from.categoryPk);
      });

  // ---- Transactions ----

  /// Writes a transaction the way the rest of the app expects to find it.
  Future<void> createOrUpdateTransaction(Transaction transaction) =>
      this.transaction(() async {
        if (!transaction.amount.isFinite) {
          throw ArgumentError.value(transaction.amount, 'amount');
        }
        transaction = transaction.copyWith(
          name: transaction.name.trim(),
          amount: transaction.amount
              .clamp(-AMOUNT_LIMIT, AMOUNT_LIMIT)
              .toDouble(),
          dateTimeModified: Value(DateTime.now()),
        );
        if (transaction.type == TransactionSpecialType.credit) {
          transaction = transaction.copyWith(
              income: false, amount: -transaction.amount.abs());
        } else if (transaction.type == TransactionSpecialType.debt) {
          transaction = transaction.copyWith(
              income: true, amount: transaction.amount.abs());
        }

        // The two sides of a transfer happen at the same moment. Money leaves
        // first, so that a list shows them in the order they make sense in.
        if (transaction.categoryFk == balanceCorrectionCategoryPk &&
            transaction.amount != 0) {
          transaction = transaction.copyWith(
              dateCreated: transaction.dateCreated.copyWith(
                  second: transaction.amount < 0 ? 30 : 31,
                  millisecond: 0,
                  microsecond: 0));
        }

        final category =
            await getCategoryInstanceOrNull(transaction.categoryFk);
        if (category == null) throw StateError("The category no longer exists");
        if (category.mainCategoryPk != null) {
          transaction = transaction.copyWith(
            categoryFk: category.mainCategoryPk,
            subCategoryFk: Value(category.categoryPk),
          );
        }
        if (transaction.subCategoryFk != null &&
            await getCategoryInstanceOrNull(transaction.subCategoryFk!) ==
                null) {
          transaction = transaction.copyWith(subCategoryFk: const Value(null));
        }

        // A payment of a loan is not a loan of its own, nor part of a goal.
        final single = transaction.type == TransactionSpecialType.credit ||
            transaction.type == TransactionSpecialType.debt;
        if (transaction.objectiveLoanFk != null) {
          transaction = transaction.copyWith(
            objectiveFk: const Value(null),
            type: single ? const Value(null) : const Value.absent(),
          );
        }
        await into(transactions).insert(transaction.toCompanion(true),
            mode: InsertMode.insertOrReplace);
      });

  Future<void> createBatchTransactionsOnly(
          List<TransactionsCompanion> rows) =>
      batch((batch) => batch.insertAll(transactions, rows));

  Future<void> updateBatchTransactionsOnly(List<Transaction> rows) {
    final now = Value(DateTime.now());
    return batch((batch) => batch.insertAll(
        transactions, [for (final row in rows) row.copyWith(dateTimeModified: now)],
        mode: InsertMode.insertOrReplace));
  }

  Future<void> deleteTransactions(List<String> transactionPks) =>
      transaction(() async {
        final rows = await (select(transactions)
              ..where((t) => t.transactionPk.isIn(transactionPks)))
            .get();
        final now = DateTime.now();
        for (final row in rows) {
          rememberDeleted(row);
          await into(deletedTransactions).insertOnConflictUpdate(
              DeletedTransaction(
                  transactionPk: row.transactionPk, deletedAt: now));
        }
        await (delete(transactions)
              ..where((t) => t.transactionPk.isIn(transactionPks)))
            .go();
      });
}

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart' as globals;
import 'package:cashew_selfhosted/struct/loans.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Archiving, merging and finishing loans against a real database: the three
/// ways a household retires something without losing what it recorded.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  TestWidgetsFlutterBinding.ensureInitialized();

  late FinanceDatabase db;
  final TransactionWallet wallet = TransactionWallet(
      walletPk: '0',
      name: 'Cash',
      dateCreated: DateTime(2026),
      order: 0,
      decimals: 2);
  final AllWallets wallets =
      AllWallets(list: [wallet], indexedByPk: {'0': wallet});

  Future<TransactionCategory> category(String pk,
      {bool income = false, int order = 0, String? main}) async {
    final TransactionCategory category = TransactionCategory(
      categoryPk: pk,
      name: 'Name of $pk',
      dateCreated: DateTime(2026),
      order: order,
      income: income,
      mainCategoryPk: main,
      methodAdded: MethodAdded.csv,
    );
    await db.createOrUpdateCategory(category);
    return category;
  }

  Future<void> transaction(String pk, String categoryPk,
      {String name = '',
      double amount = -10,
      DateTime? date,
      String? loan,
      TransactionSpecialType? type,
      bool paid = true}) async {
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          transactionPk: Value(pk),
          name: name,
          amount: amount,
          note: '',
          categoryFk: categoryPk,
          walletFk: const Value('0'),
          dateCreated: Value(date ?? DateTime(2026, 8, 5)),
          income: Value(amount > 0),
          paid: Value(paid),
          type: Value(type),
          objectiveLoanFk: Value(loan),
        ));
  }

  Future<Map<String, String>> names() async => {
        for (final t in await db.select(db.transactions).get())
          t.transactionPk: t.name
      };

  Future<void> envelope(String categoryPk, int month, double amount) =>
      db.createOrUpdateCategoryEnvelope(newCategoryEnvelope(
          categoryPk: categoryPk,
          periodStart: DateTime(2026, month),
          amount: amount,
          walletPk: '0'));

  Future<EnvelopePlan> plan() async => buildEnvelopePlan(
      await db.getAllCategories(), await db.getAllCategoryEnvelopes(),
      archivedFrom: await db.getArchivedCategories());

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    globals.sharedPreferences = await SharedPreferences.getInstance();
    appStateSettings['selectedWalletPk'] = '0';
    appStateSettings['longTermLoansDifferenceFeature'] = true;
    db = FinanceDatabase(NativeDatabase.memory());
    globals.database = db;
    addTearDown(db.close);
    await db.createOrUpdateWallet(wallet);
  });

  group('archiving', () {
    test('keeps past envelopes and stops new ones', () async {
      final food = await category('food');
      await envelope('food', 6, 100);
      await db.archiveCategory(food, now: DateTime(2026, 8, 20));
      final EnvelopePlan result = await plan();
      expect(result.amountFor('food', DateTime(2026, 7)), 100);
      expect(result.amountFor('food', DateTime(2026, 8)), isNull);
      expect(
          result.categoriesFor(income: false, periodStart: DateTime(2026, 7)),
          hasLength(1));
      expect(
          result.categoriesFor(income: false, periodStart: DateTime(2026, 8)),
          isEmpty);
      expect(
          result.categoriesFor(
              income: false,
              periodStart: DateTime(2026, 9),
              usedCategoryPks: {'food'}),
          hasLength(1),
          reason: 'money that still moved there must not go unseen');

      await db.unarchiveCategory('food');
      expect((await plan()).amountFor('food', DateTime(2026, 8)), 100);
    });

    test('a month already spent in keeps its envelope', () async {
      final food = await category('food');
      await transaction('a', 'food');
      await db.archiveCategory(food, now: DateTime(2026, 8, 20));
      expect(await db.getArchivedCategories(), {'food': DateTime(2026, 9)});
    });

    test('hides a category from pickers unless it is already selected',
        () async {
      final food = await category('food');
      await category('fun', order: 1);
      await db.archiveCategory(food);
      Future<List<String>> shown(List<String>? except) async =>
          (await db.watchAllCategories(hideArchivedExcept: except).first)
              .map((c) => c.categoryPk)
              .toList();
      expect(await shown([]), ['fun']);
      expect(await shown(['food']), ['food', 'fun']);
      expect(await shown(null), ['food', 'fun']);
    });

    test('deleting a category forgets that it was archived', () async {
      final food = await category('food');
      await db.archiveCategory(food);
      await db.deleteCategory('food', 0);
      expect(await db.getArchivedCategories(), isEmpty);
    });
  });

  group('moving a category', () {
    test('merging names unnamed transactions and adds up the plans', () async {
      final old = await category('old');
      final target = await category('target', order: 1);
      await transaction('unnamed', 'old');
      await transaction('named', 'old', name: 'Lunch');
      await transaction('other', 'target');
      await envelope('old', 6, 100);
      await envelope('target', 7, 50);
      await db.mergeAndDeleteCategory(old, target);
      expect(await names(),
          {'unnamed': 'Name of old', 'named': 'Lunch', 'other': ''});
      final EnvelopePlan result = await plan();
      expect(result.amountFor('target', DateTime(2026, 6)), 100);
      expect(result.amountFor('target', DateTime(2026, 7)), 150);
      expect((await db.getAllCategoryEnvelopes()).map((e) => e.categoryFk),
          everyElement('target'));
    });

    test('becoming a subcategory names them too', () async {
      final old = await category('old');
      final target = await category('target', order: 1);
      await transaction('unnamed', 'old');
      await db.makeMainCategoryIntoSubcategory(old, target);
      final moved = (await db.select(db.transactions).get()).single;
      expect(moved.name, 'Name of old');
      expect(moved.categoryFk, 'target');
      expect(moved.subCategoryFk, 'old');
    });

    test('merging subcategories names them too', () async {
      await category('main');
      final old = await category('old', main: 'main');
      final target = await category('target', main: 'main', order: 1);
      await transaction('unnamed', 'main');
      await (db.update(db.transactions))
          .write(const TransactionsCompanion(subCategoryFk: Value('old')));
      await db.mergeAndDeleteSubCategory(old, target);
      expect(await names(), {'unnamed': 'Name of old'});
    });

    test('an archived plan stops counting where it was archived', () async {
      final old = await category('old');
      final target = await category('target', order: 1);
      await envelope('old', 6, 100);
      await envelope('target', 6, 50);
      await db.archiveCategory(old, now: DateTime(2026, 8, 20));
      await db.mergeAndDeleteCategory(old, target);
      final EnvelopePlan result = await plan();
      expect(result.amountFor('target', DateTime(2026, 7)), 150);
      expect(result.amountFor('target', DateTime(2026, 8)), 50);
    });
  });

  group('loans', () {
    Future<LoanBalance> balance(String pk) async =>
        (await db.watchLoanBalances(wallets).first)[pk]!;

    Future<Objective> loan(String pk,
        {required bool lent, double amount = 0}) async {
      final Objective objective = Objective(
        objectivePk: pk,
        type: ObjectiveType.loan,
        name: pk,
        amount: amount,
        order: 0,
        dateCreated: DateTime(2026),
        income: lent,
        pinned: true,
        archived: false,
        walletFk: '0',
      );
      await db.into(db.objectives).insert(objective);
      return objective;
    }

    test('borrowed money is settled by an expense', () async {
      await category('debts');
      await loan('bank', lent: false);
      await transaction('in', 'debts', amount: 100, loan: 'bank');
      await transaction('back', 'debts', amount: -30, loan: 'bank');
      LoanBalance left = await balance('bank');
      expect(left.remaining, 70);
      expect(left.settlesAsIncome, isFalse);
      expect(left.isClosed, isFalse);
      await transaction('rest', 'debts', amount: -70, loan: 'bank');
      left = await balance('bank');
      expect(left.isClosed, isTrue);
    });

    test('lent money is settled by an income', () async {
      await category('debts');
      await loan('friend', lent: true);
      await transaction('out', 'debts', amount: -100, loan: 'friend');
      final LoanBalance left = await balance('friend');
      expect(left.remaining, 100);
      expect(left.settlesAsIncome, isTrue);
    });

    test('a loan with nothing recorded yet is not closed', () async {
      await loan('new', lent: false);
      expect((await balance('new')).isClosed, isFalse);
    });

    test('a running tab can be owed either way', () async {
      await category('debts');
      await loan('tab', lent: true, amount: -1);
      await transaction('out', 'debts', amount: -20, loan: 'tab');
      await transaction('in', 'debts', amount: 50, loan: 'tab');
      LoanBalance left = await balance('tab');
      expect(left.remaining, -30);
      expect(left.isClosed, isFalse);
      expect(left.settlesAsIncome, isFalse);
      await transaction('even', 'debts', amount: -30, loan: 'tab');
      left = await balance('tab');
      expect(left.isClosed, isTrue);
    });

    test('only the balance correction category cannot be deleted', () async {
      await category('debts');
      await category('oneTime', order: 1);
      await category('food', order: 2);
      await loan('bank', lent: false);
      await transaction('in', 'debts', amount: 100, loan: 'bank');
      await transaction('lent', 'oneTime', type: TransactionSpecialType.credit);
      expect(await db.hasLoanTransactions('debts'), isTrue);
      expect(await db.hasLoanTransactions('oneTime'), isTrue);
      expect(await db.hasLoanTransactions('food'), isFalse);
      await expectLater(
          db.deleteCategory(balanceCorrectionCategoryPk, 0), throwsStateError);
      await db.deleteCategory('debts', 0);
      expect((await db.getAllCategories()).map((c) => c.categoryPk),
          isNot(contains('debts')));
      expect(await names(), hasLength(1));
    });

    test('searching totals both ways a loan can be kept', () async {
      await category('debts');
      await loan('bank', lent: false);
      await loan('friend', lent: false);
      await transaction('in', 'debts', amount: 100, loan: 'bank');
      await transaction('in2', 'debts', amount: 40, loan: 'friend');
      await transaction('lunch', 'debts',
          amount: 7, name: 'bank lunch', type: TransactionSpecialType.debt);
      Future<double?> total(String? search) async =>
          (await db
                  .watchTotalWithCountOfCreditDebt(
                      allWallets: wallets,
                      isCredit: null,
                      searchString: search,
                      cycleSettingsExtension: null)
                  .first)
              ?.total;
      expect(await total(null), 147);
      expect(await total('bank'), 107);
      expect(await total('friend'), 40);
    });

    test('merging a loan category keeps the loan', () async {
      final debts = await category('debts');
      final target = await category('target', order: 1);
      await loan('bank', lent: false);
      await transaction('in', 'debts', amount: 100, loan: 'bank');
      await db.mergeAndDeleteCategory(debts, target);
      expect((await balance('bank')).remaining, 100);
      expect((await db.getAllCategories()).map((c) => c.categoryPk),
          isNot(contains('debts')));
    });

    test('settled single-transaction loans are listed apart from open ones', () async {
      await category('debts');
      await transaction('open', 'debts', type: TransactionSpecialType.credit);
      await transaction('done', 'debts',
          type: TransactionSpecialType.credit, paid: false);
      Future<List<String>> listed(bool closed) async => (await db
              .watchAllCreditDebtTransactions(null, null, closed: closed)
              .first)
          .map((t) => t.transactionPk)
          .toList();
      expect(await listed(false), ['open']);
      expect(await listed(true), ['done']);
    });
  });
}

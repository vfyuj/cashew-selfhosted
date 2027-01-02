import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart' as globals;
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Archiving, merging and deleting categories against a real database: a
/// household retires something without losing what it recorded.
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

  Future<TransactionCategory> category(String pk,
      {bool income = false, int order = 0, String? main}) async {
    final TransactionCategory category = TransactionCategory(
      categoryPk: pk,
      name: 'Name of $pk',
      dateCreated: DateTime(2026),
      order: order,
      income: income,
      mainCategoryPk: main,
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

    test('deleting a category forgets that it was archived', () async {
      final food = await category('food');
      await db.archiveCategory(food);
      await db.deleteCategory('food');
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

  test('a loan stays when its category is merged or deleted', () async {
    final debts = await category('debts');
    final target = await category('target', order: 1);
    await db.into(db.objectives).insert(Objective(
          objectivePk: 'bank',
          type: ObjectiveType.loan,
          name: 'Bank',
          amount: 0,
          order: 0,
          dateCreated: DateTime(2026),
          income: false,
          archived: false,
          walletFk: '0',
        ));
    await transaction('in', 'debts', amount: 100, loan: 'bank');
    await db.mergeAndDeleteCategory(debts, target);
    final moved = await db.getTransactionFromPk('in');
    expect((moved.categoryFk, moved.objectiveLoanFk), ('target', 'bank'));
    await db.deleteCategory('target');
    expect(await names(), isEmpty);
    expect((await db.getObjectiveInstance('bank')).name, 'Bank');
    await expectLater(
        db.deleteCategory(balanceCorrectionCategoryPk), throwsStateError);
  });

  test('deleting a goal closes the gap and lets its transactions go', () async {
    await category('food');
    for (final (i, pk) in ['a', 'b', 'c'].indexed) {
      await db.createOrUpdateObjective(Objective(
          objectivePk: pk,
          type: ObjectiveType.goal,
          name: pk,
          amount: 100,
          order: i,
          dateCreated: DateTime(2026),
          income: true,
          archived: false,
          walletFk: '0'));
    }
    await transaction('saved', 'food');
    await db.update(db.transactions).write(
        const TransactionsCompanion(objectiveFk: Value('b')));
    await db.deleteObjective(await db.getObjectiveInstance('b'));
    expect({for (final o in await db.select(db.objectives).get()) o.name: o.order},
        {'a': 0, 'c': 1});
    expect((await db.getTransactionFromPk('saved')).objectiveFk, null);
  });
}

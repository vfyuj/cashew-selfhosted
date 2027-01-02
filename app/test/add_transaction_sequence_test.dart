import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cashew_selfhosted/widgets/incomeExpenseTabSelector.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/pages/addTransactionPage.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart' as globals;
import 'package:cashew_selfhosted/struct/defaultPreferences.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/categoryIcon.dart';
import 'package:cashew_selfhosted/widgets/openPopup.dart';
import 'package:cashew_selfhosted/widgets/selectAmount.dart';
import 'package:cashew_selfhosted/widgets/selectCategory.dart';
import 'package:drift/native.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryTranslationsLoader extends AssetLoader {
  _MemoryTranslationsLoader(this.translations);

  final Map<String, dynamic> translations;

  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async =>
      translations;
}

class _MemoryFinanceDatabase extends FinanceDatabase {
  _MemoryFinanceDatabase(this.testCategories) : super(NativeDatabase.memory());

  final List<TransactionCategory> testCategories;

  /// Holds the lookup between the category and subcategory sheets open.
  Completer<void>? subCategoryLookupGate;

  @override
  Stream<List<TransactionCategory>> watchAllCategories({
    String? searchFor,
    List<String>? hideArchivedExcept,
    int? limit,
    int? offset,
    List<String>? mainCategoryPks,
    bool? selectedIncome,
  }) {
    List<TransactionCategory> filteredCategories =
        testCategories.where((category) {
      if (mainCategoryPks == null && category.mainCategoryPk != null) {
        return false;
      }
      if (mainCategoryPks != null &&
          !mainCategoryPks.contains(category.mainCategoryPk)) {
        return false;
      }
      if (selectedIncome != null && selectedIncome != category.income) {
        return false;
      }
      if (searchFor != null &&
          !category.name.toLowerCase().contains(searchFor.toLowerCase())) {
        return false;
      }
      return true;
    }).toList();
    return Stream.value(filteredCategories
        .skip(offset ?? 0)
        .take(limit ?? filteredCategories.length)
        .toList());
  }

  @override
  (Stream<TransactionCategory>, Future<TransactionCategory>) getCategory(
      String categoryPk) {
    TransactionCategory category = testCategories
        .firstWhere((category) => category.categoryPk == categoryPk);
    return (Stream.value(category), Future.value(category));
  }

  @override
  Future<int> getAmountOfSubCategories(String mainCategoryPk) async {
    await subCategoryLookupGate?.future;
    return testCategories
        .where((category) => category.mainCategoryPk == mainCategoryPk)
        .length;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MemoryFinanceDatabase database;
  late TransactionWallet wallet;
  late AllWallets allWallets;
  late Map<String, dynamic> translations;

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    translations = json.decode(
      File('assets/translations/generated/en.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    TransactionCategory category(String pk,
            {String? mainPk, bool income = false}) =>
        TransactionCategory(
          categoryPk: pk,
          name: pk,
          dateCreated: DateTime(2026, 1, 1),
          order: 0,
          income: income,
          methodAdded: MethodAdded.csv,
          mainCategoryPk: mainPk,
        );
    database = _MemoryFinanceDatabase([
      category('groceries'),
      category('transport'),
      category('taxi', mainPk: 'transport'),
      category('repayment', income: true),
    ]);
    globals.database = database;
    wallet = TransactionWallet(
      walletPk: '0',
      name: 'Cash',
      dateCreated: DateTime(2026, 1, 1),
      order: 0,
      currency: 'usd',
      decimals: 2,
    );
    allWallets = AllWallets(
      list: [wallet],
      indexedByPk: {wallet.walletPk: wallet},
    );
  });

  setUp(() async {
    appStateSettings = await getDefaultPreferences();
    globals.database = database;
    database.subCategoryLookupGate = null;
  });

  Future<void> settle(WidgetTester tester) async {
    for (int frame = 0; frame < 10; frame++) {
      await tester.pump(Duration(milliseconds: 100));
    }
    await tester.pump(Duration(seconds: 2));
  }

  Future<void> tapCategory(WidgetTester tester, String categoryPk) async {
    await tester.tap(find.descendant(
      of: find.byType(SelectCategory),
      matching: find.byWidgetPredicate((widget) =>
          widget is CategoryIcon && widget.categoryPk == categoryPk),
    ));
    await settle(tester);
  }

  Future<void> pumpAddTransactionPage(
    WidgetTester tester, {
    bool startInitialAddTransactionSequence = true,
    bool? selectedIncome,
  }) async {
    await tester.pumpWidget(
      Provider<AllWallets>.value(
        value: allWallets,
        child: EasyLocalization(
          saveLocale: false,
          supportedLocales: [const Locale('en')],
          path: 'assets/translations/generated',
          assetLoader: _MemoryTranslationsLoader(translations),
          useFallbackTranslations: true,
          fallbackLocale: const Locale('en'),
          child: Builder(
            builder: (context) => MaterialApp(
              localizationsDelegates: context.localizationDelegates,
              supportedLocales: context.supportedLocales,
              locale: context.locale,
              home: AddTransactionPage(
                selectedIncome: selectedIncome,
                startInitialAddTransactionSequence:
                    startInitialAddTransactionSequence,
                routesToPopAfterDelete: RoutesToPopAfterDelete.None,
              ),
            ),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> cleanUpWidgetTest(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration(seconds: 2));
    appStateSettings = {};
  }

  testWidgets('starts with category selection without focusing text input',
      (tester) async {
    try {
      await pumpAddTransactionPage(tester);

      expect(
          find.byType(SelectCategoryWithIncomeExpenseSelector), findsOneWidget);
      expect(find.byType(SelectTitle), findsNothing);
      expect(
        tester
            .widgetList<EditableText>(find.byType(EditableText))
            .where((input) => input.focusNode.hasFocus),
        isEmpty,
      );
    } finally {
      await cleanUpWidgetTest(tester);
    }
  });

  testWidgets('selecting a category advances to amount entry', (tester) async {
    try {
      await pumpAddTransactionPage(tester);

      await tapCategory(tester, 'groceries');

      expect(
          find.byType(SelectCategoryWithIncomeExpenseSelector), findsNothing);
      expect(find.byType(SelectAmount), findsOneWidget);
    } finally {
      await cleanUpWidgetTest(tester);
    }
  });

  testWidgets('a category with subcategories asks for one before the amount',
      (tester) async {
    try {
      await pumpAddTransactionPage(tester);

      await tapCategory(tester, 'transport');
      expect(find.byType(SelectAmount), findsNothing);

      await tapCategory(tester, 'taxi');
      expect(find.byType(SelectCategory), findsNothing);
      expect(find.byType(SelectAmount), findsOneWidget);
    } finally {
      await cleanUpWidgetTest(tester);
    }
  });

  testWidgets('dismissing the category menu leaves the form open',
      (tester) async {
    try {
      await pumpAddTransactionPage(tester);

      Navigator.of(tester
              .element(find.byType(SelectCategoryWithIncomeExpenseSelector)))
          .pop();
      await settle(tester);

      expect(
          find.byType(SelectCategoryWithIncomeExpenseSelector), findsNothing);
      expect(find.byType(SelectAmount), findsNothing);
      expect(find.byType(AddTransactionPage), findsOneWidget);
    } finally {
      await cleanUpWidgetTest(tester);
    }
  });

  testWidgets('closing the page mid-sequence opens nothing further',
      (tester) async {
    try {
      database.subCategoryLookupGate = Completer<void>();
      await pumpAddTransactionPage(tester);
      await tapCategory(tester, 'transport');

      await tester.pumpWidget(const SizedBox.shrink());
      database.subCategoryLookupGate!.complete();
      await settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(SelectAmount), findsNothing);
    } finally {
      await cleanUpWidgetTest(tester);
    }
  });

  bool isIncome(WidgetTester tester) => tester
      .widget<IncomeExpenseTabSelector>(
          find.byType(IncomeExpenseTabSelector).first)
      .initialTabIsIncome;

  testWidgets('a category sets the type while none was chosen', (tester) async {
    try {
      await pumpAddTransactionPage(tester);
      await tapCategory(tester, 'repayment');
      Navigator.of(tester.element(find.byType(SelectAmount))).pop();
      await settle(tester);
      expect(isIncome(tester), isTrue);
    } finally {
      await cleanUpWidgetTest(tester);
    }
  });

  testWidgets('a category never changes an expense that was chosen',
      (tester) async {
    // A repayment category marked as income used to save a payment as money
    // received.
    try {
      await pumpAddTransactionPage(tester, selectedIncome: false);
      await tapCategory(tester, 'repayment');
      Navigator.of(tester.element(find.byType(SelectAmount))).pop();
      await settle(tester);
      expect(isIncome(tester), isFalse);
    } finally {
      await cleanUpWidgetTest(tester);
    }
  });

  testWidgets('can disable the initial category selection', (tester) async {
    try {
      await pumpAddTransactionPage(
        tester,
        startInitialAddTransactionSequence: false,
      );

      expect(
          find.byType(SelectCategoryWithIncomeExpenseSelector), findsNothing);
      expect(find.byType(SelectAmount), findsNothing);
    } finally {
      await cleanUpWidgetTest(tester);
    }
  });
}

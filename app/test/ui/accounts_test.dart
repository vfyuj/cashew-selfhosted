import 'dart:convert';

import 'package:cashew_selfhosted/struct/csvImport.dart';
import 'package:cashew_selfhosted/ui/more/csv.dart';
import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/accounts/account_form.dart';
import 'package:cashew_selfhosted/ui/accounts/account_page.dart';
import 'package:cashew_selfhosted/ui/accounts/accounts_page.dart';
import 'package:cashew_selfhosted/ui/accounts/currency_picker.dart';
import 'package:cashew_selfhosted/ui/accounts/main_account.dart';
import 'package:cashew_selfhosted/ui/categories/categories_page.dart';
import 'package:cashew_selfhosted/ui/categories/category_form.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:drift/drift.dart' show ApplyInterceptor, Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_household.dart';
import 'support/demo_ledger.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(demoSettings);

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  group('the main account', () {
    const start = AccountPlaces(['a', 'b', 'c', 'd'], null);

    test('remembers its place and returns to it', () {
      final pinned = start.pin('c', sameCurrency: true);
      expect(pinned.order, ['c', 'a', 'b', 'd']);
      expect(pinned.unpin().order, start.order);
      expect(pinned.unpin().place, null);
      expect(start.unpin().order, start.order);
    });

    test('of the same currency leaves the second place to the old one', () {
      final next =
          start.pin('c', sameCurrency: true).pin('d', sameCurrency: true);
      expect(next.order, ['d', 'c', 'a', 'b']);
    });

    test('of another currency sends the old one to its own place', () {
      final next =
          start.pin('c', sameCurrency: true).pin('d', sameCurrency: false);
      expect(next.order, ['d', 'a', 'b', 'c']);
    });

    test('is whatever was dragged to the top', () {
      final next = start.pin('c', sameCurrency: true).move(2, 0);
      expect(next.order, ['b', 'c', 'a', 'd']);
      expect(next.place, null);
      expect(start.pin('c', sameCurrency: true).move(1, 3).place, 2);
    });
  });

  test('a balance below zero can be typed', () {
    var x = CalculatorInput.of(-12.5, signed: true);
    expect((x.text, x.value(), x.isExpression), ('−12,5', -12.5, false));
    x = const CalculatorInput('', signed: true).press('−').press('7');
    expect((x.text, x.value()), ('−7', -7));
    expect(x.press('×').press('2').value(), -14);
    expect(const CalculatorInput('').press('−').text, '');
  });

  test('a typed sum changes its sign', () {
    var x = const CalculatorInput('', signed: true).negated();
    expect((x.text, x.isNegative, x.value()), ('−', true, 0));
    x = x.press('5').press('0');
    expect((x.value(), x.negated().value()), (-50, 50));
    x = x.negated().press('+').press('5').negated();
    expect((x.text, x.press('0').value()), ('−55', -550));
  });

  testWidgets('a balance is fixed next to the old one', (tester) async {
    await showWithLedger(tester, const AccountPage('0'));
    await tester.tap(find.text('1\u00a0863\u00a0€'));
    await tester.pumpAndSettle();
    expect(find.text('0\u00a0€'), findsOneWidget);
    expect(find.text('−1\u00a0863\u00a0€'), findsOneWidget);
    await tapText(tester, '5');
    await tapText(tester, 'Отрицательная сумма');
    expect(find.text('−5\u00a0€'), findsOneWidget);
    expect(find.text('−1\u00a0868\u00a0€'), findsOneWidget);
    await shoot(tester, 'Исправить баланс');
    await tapText(tester, 'Отрицательная сумма');
    expect(find.text('5\u00a0€'), findsOneWidget);
    expect(find.text('−1\u00a0858\u00a0€'), findsOneWidget);
  });

  testWidgets('an account shrinks into its header', (tester) async {
    await showWithLedger(tester, const AccountPage('0'));
    expect(find.text('1\u00a0863\u00a0€'), findsOneWidget);
    expect(find.byTooltip('Основной счёт'), findsOneWidget);
    await shoot(tester, 'Страница счёта');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('1\u00a0863\u00a0€'), findsOneWidget);
    expect(find.byTooltip('Основной счёт'), findsNothing);
    await shoot(tester, 'Счёт при прокрутке');
  });

  testWidgets('the slider leads to a transfer and comes back', (tester) async {
    await showWithLedger(tester, const AccountPage('1'));
    final thumb = find.byIcon(Icons.arrow_forward_rounded);
    await tester.drag(thumb, const Offset(60, 0), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(RecordPage), findsNothing, reason: 'let go too early');
    final held = await tester.startGesture(tester.getCenter(thumb));
    await held.moveBy(const Offset(30, 0));
    await held.moveBy(const Offset(130, 0));
    await tester.pump();
    await shoot(tester, 'Слайдер перевода');
    await held.up();
    await tester.pumpAndSettle();
    expect(find.byType(RecordPage), findsOneWidget);
    expect(find.text('Между счетами'), findsOneWidget);
    await shoot(tester, 'Перевод со счёта');
    await tester.tap(find.byTooltip('Назад').last);
    await tester.pumpAndSettle();
    expect(find.byType(RecordPage), findsNothing);
    expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
  });

  testWidgets('the list, its actions and the form', (tester) async {
    await showWithLedger(tester, const AccountsPage());
    expect(find.byType(UiGrip), findsNWidgets(5));
    await shoot(tester, 'Все счета');
    await tester.tap(find.byIcon(Icons.more_vert_rounded).at(1));
    await tester.pumpAndSettle();
    await shoot(tester, 'Меню счёта');
    await tapText(tester, 'Удалить');
    expect(find.text('Всё равно удалить'), findsOneWidget);
    await shoot(tester, 'Удалить счёт');
    await showWithLedger(tester, const AccountForm());
    await shoot(tester, 'Новый счёт');
    await tapText(tester, 'Валюта');
    await shoot(tester, 'Выбор валюты');
    await tester.enterText(find.byType(TextField).last, 'yen');
    await tester.pumpAndSettle();
    expect(find.text(currencyName('jpy')), findsOneWidget);
    await tapText(tester, currencyName('jpy'));
    await tester.enterText(find.byType(TextField), 'Поездка');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    expect(find.text('Бросить начатое?'), findsOneWidget);
  });

  testWidgets('categories and the form of one', (tester) async {
    await showWithLedger(tester, const CategoriesPage());
    await shoot(tester, 'Категории');
    final ledger = demoLedger();
    for (final c in ledger.mainCategories(income: false)) {
      final row =
          find.ancestor(of: find.text(c.name), matching: find.byType(UiRow));
      final count =
          ledger.transactions.where((t) => t.categoryFk == c.categoryPk).length;
      expect(
          find.descendant(
              of: row, matching: find.textContaining(RegExp('^$count транз'))),
          findsOneWidget,
          reason: c.name);
    }
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    await shoot(tester, 'Меню категории');
    await tapText(tester, 'Удалить');
    await shoot(tester, 'Удалить категорию');
    final category = demoLedger().mainCategories(income: false).first;
    await showWithLedger(
        tester, CategoryForm(category: category, income: false));
    await shoot(tester, 'Форма категории');
    await tapText(tester, 'Супермаркет');
    await shoot(tester, 'Подкатегория в форме');
    await tapText(tester, 'В архив');
    expect(find.text('В архиве'), findsOneWidget);
  });

  group('saved as one command', () {
    late List<Changes> sent;
    late DemoHousehold demo;
    Future<void> open(WidgetTester tester) async {
      sent = [];
      demo = DemoHousehold(russian: true);
      await tester.runAsync(() async {
        final projection = OnlineProjection((c) async => sent.add(c));
        database = FinanceDatabase(memoryExecutor().interceptWith(projection));
        await demo.writeTo(database);
        await projection.install(database);
      });
      addTearDown(() => tester.runAsync(database.close));
    }

    Future<void> save(WidgetTester tester, String button) async {
      await tester.runAsync(() => tester.tap(find.text(button).last));
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(sent, hasLength(1));
      await tester.pump(const Duration(seconds: 6));
    }

    Map<String, dynamic> row(String table, [String? id]) =>
        sent.single.firstWhere((c) =>
                c['table'] == table && (id == null || c['id'] == id))['row']
            as Map<String, dynamic>;

    testWidgets('a table loads as one command', (tester) async {
      await open(tester);
      final table = CsvTable.read(utf8.encode('Дата;Сумма;Где;Что;Счёт\n'
          '03/04/2027;−12,50;Кафе;Круассан;Наличные\n'
          '03/05/2027;−4;Хобби;Краски;\n'
          'Итого;−16,50;;;\n'));
      await showWithLedger(tester, CsvPage(table: table), size: wide);
      for (final (sample, kind) in [
        ('03/04/2027', 'Дата'),
        ('−12,50', 'Сумма'),
        ('Кафе', 'Категория'),
        ('Круассан', 'Название'),
        ('Наличные', 'Счёт'),
      ]) {
        await tapText(tester, sample);
        await tester.tap(find.text(kind).last);
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('3 апреля'), findsOneWidget);
      await tapText(tester, 'Порядок в дате');
      await tapText(tester, 'Сначала месяц');
      expect(find.textContaining('4 марта'), findsOneWidget);
      expect(find.textContaining('Хобби'), findsOneWidget);
      await shoot(tester, 'Столбцы', folder: 'wide');
      await save(tester, 'Загрузить 2 транзакции');
      final rows = [
        for (final c in sent.single)
          if (c['table'] == 'transactions') c['row'] as Map<String, dynamic>
      ];
      expect(rows.map((r) => r['amount']), [-12.5, -4]);
      expect(row('categories')['name'], 'Хобби');
      expect(rows.last['category_fk'], row('categories')['category_pk']);
      expect(rows.first['wallet_fk'], isNot(rows.last['wallet_fk']));
      expect(sent.single.any((c) => c['table'] == 'wallets'), isFalse);
    });

    testWidgets('a new account with its balance', (tester) async {
      await open(tester);
      await showWithLedger(tester, const AccountForm());
      await tester.enterText(find.byType(TextField), 'Поездка');
      await tapText(tester, 'Сколько сейчас на счёте');
      await tapText(tester, '−');
      await tapText(tester, '8');
      await tapText(tester, 'Готово');
      await save(tester, 'Добавить счёт');
      expect(row('wallets')['name'], 'Поездка');
      expect(row('transactions')['amount'], -8);
      expect(row('transactions')['wallet_fk'], row('wallets')['wallet_pk']);
    });

    testWidgets('a category with a new subcategory', (tester) async {
      await open(tester);
      final category = demoLedger().mainCategories(income: false).first;
      await showWithLedger(
          tester, CategoryForm(category: category, income: false));
      await tester.enterText(find.byType(TextField).first, 'Еда');
      await tapText(tester, 'Добавить подкатегорию');
      await tester.enterText(find.byType(TextField).at(1), 'Сыр');
      await tester.pumpAndSettle();
      await tapText(tester, 'Готово');
      await save(tester, 'Сохранить');
      expect(row('categories', category.categoryPk)['name'], 'Еда');
      expect(
          sent.single.where((c) => c['table'] == 'categories'), hasLength(2));
    });
  });

  group('the database', () {
    late List<Changes> sent;
    setUp(() async {
      sent = [];
      final projection = OnlineProjection((c) async => sent.add(c));
      database = FinanceDatabase(memoryExecutor().interceptWith(projection));
      await DemoHousehold().writeTo(database);
      await projection.install(database);
    });
    tearDown(() => database.close());

    Future<double> balance(String pk) async =>
        (await database.select(database.transactions).get())
            .where((t) => t.walletFk == pk && t.paid)
            .fold<double>(0, (sum, t) => sum + t.amount);

    test('merging keeps the money', () async {
      final sum = await balance('0') + await balance('1');
      await mergeWallets('1', '0');
      expect(sent, hasLength(1));
      expect(await balance('0'), closeTo(sum, .001));
      expect((await database.getAllWallets()).map((w) => w.walletPk),
          isNot(contains('1')));
    });

    test('deleting leaves nothing pointing at the account', () async {
      final others = {
        for (final pk in ['1', '2', '3', '4']) pk: await balance(pk)
      };
      final plans = await database.getAllCategoryEnvelopes();
      await deleteWalletWithAll('0', '1');
      expect(sent, hasLength(1));
      for (final MapEntry(key: pk, value: was) in others.entries) {
        expect(await balance(pk), was);
      }
      final db = database;
      expect((await db.getAllCategoryEnvelopes()).length, plans.length);
      for (final fk in [
        ...(await db.getAllCategoryEnvelopes()).map((e) => e.walletFk),
        ...(await db.select(db.objectives).get()).map((o) => o.walletFk),
        ...(await db.select(db.transactions).get()).map((t) => t.walletFk),
      ]) {
        expect(fk, isNot('0'));
      }
      final keys = {
        for (final t in await db.select(db.transactions).get()) t.transactionPk
      };
      for (final t in await db.select(db.transactions).get()) {
        expect(
            t.pairedTransactionFk == null ||
                keys.contains(t.pairedTransactionFk),
            isTrue);
      }
    });

    test('a changed type turns the money, but not loans', () async {
      final db = database;
      final rows = await db.getAllTransactionsFromCategory('e0');
      final loan = rows.first;
      await db.createOrUpdateTransaction(
          loan.copyWith(type: const Value(TransactionSpecialType.credit)));
      await changeCategoryType('e0', income: true);
      for (final t in rows) {
        final now = await db.getTransactionFromPk(t.transactionPk);
        expect(now.amount,
            t.transactionPk == loan.transactionPk ? t.amount : -t.amount);
      }
      expect((await db.getCategoryInstance('e0')).income, isTrue);
    });

    test('order changes only what moved', () async {
      Future<List<TransactionCategory>> shown() async =>
          (await database.getAllCategories())
            ..sort((a, b) => a.order.compareTo(b.order));
      await orderCategories(await shown());
      final all = await shown();
      sent.clear();
      await orderCategories([all[1], all[0], ...all.skip(2)]);
      expect(sent.single, hasLength(2));
    });
  });

  for (final (name, size, scale, language) in [
    ('узкий экран', narrow, 1.0, 'ru'),
    ('крупный шрифт', phone, 1.6, 'ru'),
    ('немецкий', narrow, 1.3, 'de'),
  ]) {
    testWidgets('no overflow: $name', (tester) async {
      for (final (page, shot) in [
        (const AccountPage('3'), 'Счёт'),
        (const AccountsPage(), 'Счета'),
        (const AccountForm(), 'Форма счёта'),
        (const CategoriesPage(), 'Категории'),
        (
          CategoryForm(
              category: demoLedger().mainCategories(income: false).first,
              income: false),
          'Форма категории'
        ),
      ]) {
        await showWithLedger(tester, page,
            size: size, textScale: scale, language: language);
        expect(tester.takeException(), isNull, reason: shot);
        await shoot(tester, '$shot, $name');
      }
    });
  }

  testWidgets('one account without transactions', (tester) async {
    await showWithLedger(tester, const AccountPage('0'),
        ledger: demoLedger(empty: true));
    expect(find.byType(TransferSlider), findsNothing);
    await shoot(tester, 'Счёт без транзакций');
    await showWithLedger(tester, const AccountsPage(),
        ledger: demoLedger(empty: true));
    expect(find.byType(UiGrip), findsNothing);
  });
}

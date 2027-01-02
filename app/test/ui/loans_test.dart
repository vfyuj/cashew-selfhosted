import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/loanActions.dart';
import 'package:cashew_selfhosted/ui/goals/goal_form.dart';
import 'package:cashew_selfhosted/ui/goals/goals.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/loans/loan_form.dart';
import 'package:cashew_selfhosted/ui/loans/loan_page.dart';
import 'package:cashew_selfhosted/ui/loans/loans.dart';
import 'package:cashew_selfhosted/ui/loans/payment_page.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:cashew_selfhosted/ui/scheduled/scheduled.dart';
import 'package:cashew_selfhosted/ui/split/split.dart';
import 'package:drift/drift.dart' show ApplyInterceptor, Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_household.dart';
import 'support/demo_ledger.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(() {
    demoSettings();
    Bill.draft = Bill();
  });

  LoanLine line(Ledger ledger, String key) =>
      ledger.loans.firstWhere((l) => l.key == key);

  testWidgets('loans on both sides', (tester) async {
    await showWithLedger(tester, const LoansPage());
    final ledger = demoLedger();
    expect(line(ledger, 'l0').left, 180);
    expect(line(ledger, 'l1').left, 50, reason: 'in its own currency');
    expect(line(ledger, 'l2').left, 750);
    expect(line(ledger, 'l3').closed, true);
    await shoot(tester, 'Долги');
    await tester.tap(find.text('Тебе должны').last);
    await tester.pumpAndSettle();
    expect(find.text('Велосипед'), findsOneWidget);
    await shoot(tester, 'Долги тебе');
    await showWithLedger(tester, const LoanPage('l0'));
    await shoot(tester, 'Один долг');
    await showWithLedger(tester, const LoanForm());
    await shoot(tester, 'Новый долг');
    await showWithLedger(tester, const LoanPaymentPage('l2'));
    await shoot(tester, 'Платёж по долгу');
  });

  testWidgets('scheduled payments and subscriptions', (tester) async {
    await showWithLedger(tester, const ScheduledPage());
    expect(find.text('Просрочено'), findsOneWidget);
    await shoot(tester, 'Регулярные');
    await tester.tap(find.text('Страховка'));
    await tester.pumpAndSettle();
    await shoot(tester, 'Действия платежа');
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Оплатить').first);
    await tester.pumpAndSettle();
    await shoot(tester, 'Оплата');
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Подписки').last);
    await tester.pumpAndSettle();
    expect(find.text('Музыка'), findsOneWidget);
    expect(find.text('Страховка'), findsNothing);
    await shoot(tester, 'Подписки');
  });

  testWidgets('goals', (tester) async {
    await showWithLedger(tester, const GoalsPage());
    final goal = demoLedger().goals.single;
    expect((goal.done, goal.left), (180, 720));
    await shoot(tester, 'Цели');
    await showWithLedger(tester, const GoalPage('g0'));
    await shoot(tester, 'Одна цель');
    await showWithLedger(tester, const GoalForm());
    await shoot(tester, 'Новая цель');
  });

  test('a bill is divided without losing a cent', () {
    final bill = Bill()
      ..invite('Илья')
      ..invite('Мира');
    bill.items.add(BillItem('Пицца', 10, {0, 1, 2}));
    expect(bill.parts(2), {0: 3.34, 1: 3.33, 2: 3.33});
    bill.toggle(bill.items.single, 0);
    expect(bill.parts(2), {0: 0, 1: 5, 2: 5});
    bill.toggle(bill.items.single, 1);
    bill.toggle(bill.items.single, 2);
    expect(bill.items.single.sharedBy, {2}, reason: 'somebody pays');
    bill.leave(2);
    expect(bill.parts(2), {0: 10, 1: 0});
  });

  for (final (name, size, language, scale, empty) in [
    ('узкий', narrow, 'ru', 1.0, false),
    ('крупный', phone, 'ru', 1.6, false),
    ('немецкий', narrow, 'de', 1.0, false),
    ('пусто', phone, 'ru', 1.0, true),
  ]) {
    testWidgets('fits: $name', (tester) async {
      Bill.draft
        ..invite('Илья')
        ..items.add(BillItem('Пицца', 18, {0, 1}));
      if (empty) Bill.draft = Bill();
      for (final (title, page) in <(String, Widget)>[
        ('долги', const LoansPage(lent: true)),
        if (!empty) ('долг', const LoanPage('l2')),
        ('новый долг', const LoanForm()),
        if (!empty) ('платёж', const LoanPaymentPage('l0')),
        ('регулярные', const ScheduledPage()),
        ('цели', const GoalsPage()),
        if (!empty) ('цель', const GoalPage('g0')),
        ('новая цель', const GoalForm()),
        ('деление', const SplitPage()),
      ]) {
        await showWithLedger(tester, page,
            ledger: demoLedger(empty: empty),
            size: size,
            language: language,
            textScale: scale);
        await shoot(tester, '$title, $name', folder: 'stage8');
      }
    });
  }

  group('saved as one command', () {
    late List<Changes> sent;
    Future<void> open(WidgetTester tester) async {
      sent = [];
      await tester.runAsync(() async {
        final projection = OnlineProjection((c) async => sent.add(c));
        database = FinanceDatabase(memoryExecutor().interceptWith(projection));
        await DemoHousehold(russian: true).writeTo(database);
        await projection.install(database);
      });
      addTearDown(() => tester.runAsync(database.close));
    }

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
    }

    Future<void> press(WidgetTester tester, String text) async {
      await tester.runAsync(() => tester.tap(find.text(text.replaceAll(' €', '\u00a0€')).last));
      await tester.pumpAndSettle();
    }

    Iterable<Map<String, dynamic>> rows(String table) => sent.single
        .where((c) => c['table'] == table && c['row'] != null)
        .map((c) => c['row'] as Map<String, dynamic>);

    testWidgets('a new loan moves the money', (tester) async {
      await open(tester);
      await showWithLedger(tester, const LoanForm(lent: true));
      await tester.enterText(find.byType(TextField), 'Палатка');
      await press(tester, '0 €');
      await press(tester, '8');
      await press(tester, 'Готово');
      await press(tester, 'Добавить долг');
      await settle(tester);
      final loan = rows('objectives').single, t = rows('transactions').single;
      expect((loan['name'], loan['amount']), ('Палатка', 0));
      expect(t['amount'], -8);
      expect(t['objective_loan_fk'], loan['objective_pk']);
      expect(t['category_fk'], '0');
    });

    testWidgets('a payment cannot be more than is left', (tester) async {
      await open(tester);
      await showWithLedger(tester, const LoanPaymentPage('l0'));
      await press(tester, 'Записать');
      await settle(tester);
      final t = rows('transactions').single;
      expect((t['amount'], t['objective_loan_fk']), (180, 'l0'));
      expect(t['category_fk'], 'i1', reason: 'as its other payments');
    });

    testWidgets('a split bill', (tester) async {
      await open(tester);
      Bill.draft
        ..invite('Илья')
        ..invite('Мира')
        ..items.addAll([
          BillItem('Паста', 14, {1}),
          BillItem('Пицца', 18, {0, 2}),
          BillItem('Лимонад', 9, {0, 1, 2}),
        ]);
      await showWithLedger(tester, const SplitPage());
      await shoot(tester, 'Разделить счёт');
      await press(tester, 'Записать долги на 29 €');
      await settle(tester);
      expect(rows('objectives').map((o) => o['name']),
          ['Илья, счёт', 'Мира, счёт']);
      expect(rows('transactions').map((t) => t['amount']), [-17, -12]);
      expect(Bill.draft.items, isEmpty);
    });

    testWidgets('a goal, and money put aside for it', (tester) async {
      await open(tester);
      await showWithLedger(tester, const GoalForm());
      await tester.enterText(find.byType(TextField), 'Палатка');
      await press(tester, '0 €');
      await press(tester, '9');
      await press(tester, 'Готово');
      await press(tester, 'Добавить цель');
      await settle(tester);
      final goal = rows('objectives').single;
      expect((goal['name'], goal['amount'], goal['income']),
          ('Палатка', 9, 1));

      await showWithLedger(
          tester, RecordPage(goal: demoLedger().goals.single.goal));
      await shoot(tester, 'Отложить на цель');
      sent.clear();
      await press(tester, 'Дальше');
      await shoot(tester, 'Отложить на цель, форма');
      await press(tester, '5');
      await press(tester, 'Готово');
      await shoot(tester, 'Отложить на цель, сумма');
      await press(tester, 'Перевести');
      await settle(tester);
      expect({
        for (final t in rows('transactions')) t['amount']: t['objective_fk']
      }, {-5: null, 5: 'g0'});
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

    Future<double> money() async => (await database
            .select(database.transactions)
            .get())
        .where((t) => t.paid)
        .fold<double>(0, (sum, t) => sum + t.amount);

    Future<List<Transaction>> records(String pk) async => (await database
            .select(database.transactions)
            .get())
        .where((t) => t.objectiveLoanFk == pk)
        .toList();

    test('forgiving moves no money', () async {
      final was = await money();
      await closeObjective('l0', closed: true);
      expect(sent, hasLength(1));
      expect((await database.getObjectiveInstance('l0')).archived, true);
      expect(await money(), was);
    });

    test('deleting keeps payments that have a category', () async {
      final was = await money();
      await deleteLoan(await database.getObjectiveInstance('l0'));
      expect(sent, hasLength(1));
      expect(await records('l0'), isEmpty);
      expect(await money(), was);
    });

    test('deleting takes the loan\'s own payments along', () async {
      final was = await money();
      final loan = (await database.getObjectiveInstance('l0'))
          .copyWith(objectivePk: 'new', amount: 0);
      await addLoan(
          loan: loan,
          recordPk: 'r',
          walletPk: '0',
          sum: 40,
          correctionName: 'x');
      expect(await money(), closeTo(was - 40, .001));
      await deleteLoan(loan);
      expect(await records('new'), isEmpty);
      expect(await money(), closeTo(was, .001));
    });

    test('a single loan gets payments and keeps its balance', () async {
      final single = (await database.select(database.transactions).get())
          .first
          .copyWith(
              transactionPk: 'single',
              type: const Value(TransactionSpecialType.credit),
              amount: -30,
              income: false);
      await database.createOrUpdateTransaction(single);
      final was = await money();
      sent.clear();
      await database.transaction(
          () => splitSingleLoan(single, name: 'Палатка'));
      expect(sent, hasLength(1));
      expect(await money(), was);
      final loan = await database.getObjectiveInstance('single');
      expect((loan.income, loan.amount), (true, 0));
      expect((await records('single')).single.type, null);
    });

    test('a goal goes, its transactions stay', () async {
      final was = await money();
      await deleteGoal(await database.getObjectiveInstance('g0'));
      expect(sent, hasLength(1));
      expect(await money(), was);
      expect(
          (await database.select(database.transactions).get())
              .where((t) => t.objectiveFk == 'g0'),
          isEmpty);
    });
  });
}

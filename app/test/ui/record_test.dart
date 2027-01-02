import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_household.dart';
import 'support/demo_ledger.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(demoSettings);

  group('the draft', () {
    late List<Changes> sent;
    late DemoHousehold demo;

    setUp(() async {
      demo = DemoHousehold();
      sent = [];
      final projection = OnlineProjection((changes) async => sent.add(changes));
      database = FinanceDatabase(memoryExecutor().interceptWith(projection));
      addTearDown(database.close);
      await demo.writeTo(database);
      await projection.install(database);
    });

    Future<Ledger> ledger() async => Ledger(
          now: demoNow,
          locale: 'en',
          wallets: await database.select(database.wallets).get(),
          categories: await database.select(database.categories).get(),
          transactions: await database.select(database.transactions).get(),
          objectives: await database.select(database.objectives).get(),
          attachments: {
            for (final a in await database.select(database.attachments).get())
              a.transactionFk: [a]
          },
        );
    RecordDraft draft(RecordKind kind, String sum,
            {String from = '0', String? to, DateTime? on}) =>
        RecordDraft(
            kind: kind, walletPk: from, toWalletPk: to, date: on ?? demoNow)
          ..categoryPk = kind == RecordKind.transfer
              ? null
              : kind == RecordKind.income
                  ? 'i0'
                  : 'e1'
          ..input = CalculatorInput(sum);

    test('an expense is one command, and saving it twice adds no copy',
        () async {
      final before = await ledger();
      final form = draft(RecordKind.expense, '12,5+3')
        ..subcategoryPk = 'e1s1'
        ..title = '  Coffee — with Ben '
        ..files = ['2027-01-18-094100-receipt.jpg'];
      await form.save(before);
      expect(sent, hasLength(1));
      await form.save(await ledger());
      final after = await ledger();
      expect(after.transactions.length, before.transactions.length + 1);
      final row = after.transactions.firstWhere((t) => t.amount == -15.5);
      expect((row.name, row.amount, row.income, row.paid, row.type),
          ('Coffee — with Ben', -15.5, false, true, null));
      expect((row.categoryFk, row.subCategoryFk), ('e1', 'e1s1'));
      expect(after.attachments[row.transactionPk]!.single.file,
          '2027-01-18-094100-receipt.jpg');
      expect(after.balanceOf('0'), 1863 - 15.5);
    });

    test('a date ahead makes it upcoming and leaves the balance', () async {
      await draft(RecordKind.expense, '40', on: DateTime(2027, 1, 30))
          .save(await ledger());
      final after = await ledger();
      final row = after.transactions.firstWhere((t) => t.amount == -40 && !t.paid);
      expect(row.type, TransactionSpecialType.upcoming);
      expect(after.balanceOf('0'), 1863);
      expect(after.due, contains(row));
    });

    test('a repeating one is recorded today and planned once more', () async {
      final form = draft(RecordKind.expense, '9')
        ..regularity = Regularity.subscription
        ..every = const Every(2, BudgetReoccurence.weekly);
      final keys = await form.save(await ledger());
      await form.save(await ledger());
      final after = await ledger();
      final rows = after.transactions.where((t) => t.amount == -9 && t.categoryFk == 'e1').toList();
      expect(rows, hasLength(2));
      expect((rows[1].transactionPk, rows[1].paid), (keys.single, true));
      expect(rows[1].dateCreated, demoNow);
      expect((rows[0].paid, rows[0].dateCreated),
          (false, demoNow.add(const Duration(days: 14))));
      expect(after.balanceOf('0'), 1863 - 9);
    });

    test('a transfer moves money between currencies at either sum', () async {
      final now = await ledger();
      final form = draft(RecordKind.transfer, '100', to: '3');
      expect(form.sums(now).$2, closeTo(110, .001));
      form.setOtherSum(now, 108.37);
      expect(form.sums(now), (100, 108.37));
      form.typeIn(now, target: true);
      expect(form.input.text, '108,37');
      expect(form.sums(now), (100, 108.37));
      await form.save(now);
      final after = await ledger();
      expect(after.balanceOf('0'), 1763);
      expect(after.balanceOf('3'), closeTo(1358.37, .001));
      final side = after.transactions.firstWhere((t) => t.amount == -100);
      expect(after.pairOf(side)!.amount, 108.37);
      expect(after.titleOf(side), 'transfer');

      // Opened from either side it is the same form.
      for (final t in [side, after.pairOf(side)!]) {
        final again = RecordDraft.edit(after, t);
        expect((again.walletPk, again.toWalletPk), ('0', '3'));
        expect(again.sums(after), (100, 108.37));
        expect(again.isChanged, false);
      }
      final edit = RecordDraft.edit(after, side)
        ..input = const CalculatorInput('50');
      expect(edit.isChanged, true);
      await edit.save(after);
      final last = await ledger();
      expect(last.transactions.length, after.transactions.length);
      expect(last.balanceOf('0'), 1813);
    });

    test('choosing the same account on both sides swaps them', () async {
      final now = await ledger();
      final form = draft(RecordKind.transfer, '5', to: '1');
      form.setAccounts(now, to: '0');
      expect((form.walletPk, form.toWalletPk), ('1', '0'));
      form.setAccounts(now, from: '0');
      expect((form.walletPk, form.toWalletPk), ('0', '1'));
    });

    test('lending is a loan of its own or part of one', () async {
      await (draft(RecordKind.expense, '25')..isLoan = true)
          .save(await ledger());
      await (draft(RecordKind.income, '30')
            ..isLoan = true
            ..loanPk = 'l0')
          .save(await ledger());
      final after = await ledger();
      final own = after.transactions.firstWhere((t) => t.amount == -25);
      expect((own.type, own.paid), (TransactionSpecialType.credit, true));
      expect(after.loans.firstWhere((l) => l.single != null).left, 25);
      expect(
          after.loans.firstWhere((l) => l.loan?.objectivePk == 'l0').left, 150);
    });

    test('changing one keeps what the form does not show', () async {
      final before = await ledger();
      final goal = before.transactions.firstWhere((t) => t.objectiveFk == 'g0');
      final form = RecordDraft.edit(before, goal)..title = 'Lens';
      await form.save(before);
      final row = (await ledger()).transaction(goal.transactionPk)!;
      expect((row.name, row.objectiveFk, row.amount, row.walletFk),
          ('Lens', 'g0', goal.amount, goal.walletFk));
    });

    test('a planned payment stays planned when its date has passed', () async {
      final before = await ledger();
      final due = before.due.first;
      await (RecordDraft.edit(before, due)..input = const CalculatorInput('250'))
          .save(before);
      final row = (await ledger()).transaction(due.transactionPk)!;
      expect((row.paid, row.amount, row.type, row.reoccurrence),
          (false, -250, due.type, due.reoccurrence));
    });
  });

  test('word forms', () async {
    // Only the shape: the languages are checked on the screens below.
    expect(const Every(1, BudgetReoccurence.monthly).label, 'ui-every-monthly');
  });

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  testWidgets('from the category to the card', (tester) async {
    await showWithLedger(tester, const RecordPage());
    expect(tester.getSize(find.byType(UiTile).first).height, 104);
    await shoot(tester, 'Новая');
    await tapText(tester, 'Продукты');
    expect(find.text('Без подкатегории'), findsOneWidget);
    await shoot(tester, 'Подкатегория');
    await tapText(tester, 'Без подкатегории');
    expect(find.byType(UiKeypad), findsOneWidget);
    for (final key in ['1', '2', '+', '3']) {
      await tapText(tester, key);
    }
    expect(find.text('12+3'), findsOneWidget);
    expect(find.text('= 15\u00a0€'), findsOneWidget);
    await shoot(tester, 'Сумма');
    await tapText(tester, 'Готово');
    expect(find.text('15\u00a0€'), findsOneWidget);
    expect(find.text('1\u00a0848\u00a0€'), findsOneWidget);
    await shoot(tester, 'Форма');

    await tapText(tester, 'Один раз');
    await tapText(tester, 'Повторять');
    await tester.tap(find.byIcon(Icons.add_rounded).last);
    await tester.pumpAndSettle();
    expect(find.text('Раз в 2 месяца'), findsWidgets);
    await shoot(tester, 'Регулярность');
    await tapText(tester, 'Готово');
    await tapText(tester, 'Долг');
    expect(find.text('Велосипед'), findsOneWidget);
    expect(find.text('Ноутбук'), findsNothing, reason: 'repaid');
    await shoot(tester, 'Долг в форме');
    await tapText(tester, 'Готово');
    await tapText(tester, 'Сегодня');
    await shoot(tester, 'Дата');
    await tapText(tester, 'Готово');

    // Back to the categories, and a question before the sum is lost.
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Выбери категорию'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Бросить начатое?'), findsOneWidget);
  });

  testWidgets('a transfer', (tester) async {
    await showWithLedger(tester, const RecordPage());
    await tapText(tester, 'Перевод');
    await shoot(tester, 'Перевод');
    await tapText(tester, 'Наличные');
    await tapText(tester, 'Долларовый');
    await tapText(tester, 'Дальше');
    for (final key in ['5', '0']) {
      await tapText(tester, key);
    }
    expect(find.text('По курсу 1\u00a0€ = 1,1\u00a0\$'), findsOneWidget);
    await shoot(tester, 'Сумма перевода');
    await tapText(tester, 'Готово');
    expect(find.text('Общая карта → Долларовый'), findsOneWidget);
    await shoot(tester, 'Форма перевода');
  });

  testWidgets('changing a stored one', (tester) async {
    final ledger = demoLedger();
    await showWithLedger(
        tester,
        RecordPage.edit(
            ledger.transactions.firstWhere((t) => t.name == 'Рынок')));
    // The stored expense is not counted twice.
    expect(find.text('93\u00a0€'), findsOneWidget);
    expect(find.text('36,40\u00a0€'), findsOneWidget);
    await shoot(tester, 'Изменить');
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Отменить оплату'), findsNothing);
    await shoot(tester, 'Действия транзакции');
    await tapText(tester, 'Удалить');
    expect(find.textContaining('«Наличные» изменится на 36,40'), findsOneWidget);
  });

  group('when a save does not go through', () {
    Future<void> saveWith(WidgetTester tester, Object failure) async {
      await tester.runAsync(() async {
        final projection = OnlineProjection((_) async => throw failure);
        database = FinanceDatabase(memoryExecutor().interceptWith(projection));
        await DemoHousehold(russian: true).writeTo(database);
        await projection.install(database);
      });
      addTearDown(() => tester.runAsync(database.close));
      final ledger = demoLedger();
      await showWithLedger(
          tester, RecordPage.edit(ledger.transaction('t2')!),
          ledger: ledger);
      await tester.enterText(find.byType(TextField), 'Ярмарка');
      await tester.pump();
      // The database answers outside the test's own clock.
      await tester.runAsync(() => tester.tap(find.text('Сохранить')));
      await tester.pump();
      expect(find.text('Сохраняю…'), findsOneWidget);
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.text('Ярмарка'), findsWidgets, reason: 'nothing is lost');
    }

    testWidgets('no connection', (tester) async {
      await saveWith(tester, WriteNotSent());
      expect(find.text('Нет связи. Форма подождёт.'), findsOneWidget);
      await shoot(tester, 'Связь пропала в форме');
    });

    testWidgets('no answer', (tester) async {
      await saveWith(tester, WriteLost(Future.any([])));
      expect(find.text('Ответа нет. Проверяем, записалось ли…'), findsOneWidget);
      await shoot(tester, 'Ответ не пришёл');
    });

    testWidgets('someone was first', (tester) async {
      await saveWith(
          tester,
          WriteConflict([
            {
              'table': 'transactions',
              'id': 't2',
              'row': {
                'amount': -45.5,
                'name': 'Рынок',
                'category_fk': 'e0',
                'wallet_fk': '1',
                'date_created': DateTime(2027, 1, 17, 9)
                        .millisecondsSinceEpoch ~/
                    1000,
              }
            }
          ]));
      expect(find.text('−45,50\u00a0€'), findsOneWidget);
      expect(find.text('Оставить как сейчас'), findsOneWidget);
      await shoot(tester, 'Сейчас и у тебя');
    });
  });

  for (final (name, size, scale, language) in [
    ('узкий экран', narrow, 1.0, 'ru'),
    ('крупный шрифт', phone, 1.6, 'ru'),
    ('немецкий', narrow, 1.3, 'de'),
  ]) {
    testWidgets('no overflow: $name', (tester) async {
      await showWithLedger(tester, const RecordPage(),
          size: size, textScale: scale, language: language);
      await shoot(tester, 'Новая, $name');
      final ledger = demoLedger(russian: language == 'ru');
      await showWithLedger(tester, RecordPage.edit(ledger.transaction('t2')!),
          size: size, textScale: scale, language: language);
      await shoot(tester, 'Изменить, $name');
      await showWithLedger(tester, const RecordPage(account: '0', to: '3'),
          size: size, textScale: scale, language: language);
      await shoot(tester, 'Сумма перевода, $name');
      expect(tester.takeException(), isNull);
    });
  }
}

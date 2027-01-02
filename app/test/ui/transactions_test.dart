import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/ui/transactions/filter.dart';
import 'package:cashew_selfhosted/ui/transactions/many.dart';
import 'package:cashew_selfhosted/ui/transactions/search.dart';
import 'package:cashew_selfhosted/ui/transactions/transactions.dart';
import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_household.dart';
import 'support/demo_ledger.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(demoSettings);

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  test('a filter narrows by every field', () {
    final ledger = demoLedger(), filter = TransactionFilter();
    int count() =>
        ledger.transactions.where((t) => filter.matches(ledger, t)).length;
    final all = count();
    filter.setKind(ledger, RecordKind.transfer);
    expect(count(), lessThan(all));
    expect(ledger.transactions.where((t) => filter.matches(ledger, t)),
        everyElement(predicate<Transaction>(ledger.isCorrection)));
    filter
      ..reset()
      ..toggleCategory(ledger, 'e0');
    final groceries = count();
    filter.change(() => filter.subcategories.add('e0s1'));
    expect(count(), inExclusiveRange(0, groceries));
    filter.toggleCategory(ledger, 'e0');
    expect(filter.subcategories, isEmpty, reason: 'it went with its parent');
    filter
      ..reset()
      ..change(() => filter
        ..from = DateTime(2027, 1, 17)
        ..to = DateTime(2027, 1, 17));
    for (final t in ledger.transactions) {
      expect(filter.matches(ledger, t),
          DateUtils.isSameDay(t.dateCreated, DateTime(2027, 1, 17)));
    }
    filter
      ..reset()
      ..change(() => filter.status = PaymentStatus.unpaid);
    expect(ledger.transactions.where((t) => filter.matches(ledger, t)),
        everyElement(predicate<Transaction>((t) => !t.paid)));
  });

  testWidgets('a month by days', (tester) async {
    await showWithLedger(tester, const Scaffold(backgroundColor: UiColors.page, body: UiTransactions()));
    expect(find.text('Январь'), findsOneWidget);
    expect(find.text('1\u00a0947\u00a0€'), findsOneWidget);
    expect(find.text('2\u00a0562\u00a0€'), findsOneWidget);
    await shoot(tester, 'Транзакции');

    // A tile is a filter.
    await tapText(tester, 'Доходы');
    expect(find.text('Обед'), findsNothing);
    await tapText(tester, 'Доходы');

    await tester.drag(find.byType(PageView), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(shownMonth.value, monthIndex(DateTime(2026, 12)));
    await tapText(tester, 'Декабрь');
    await shoot(tester, 'Выбор месяца');
    await tapText(tester, 'Май');
    expect(shownMonth.value, monthIndex(DateTime(2026, 5)));
    expect(find.text('Нет транзакций за май 2026.'), findsOneWidget);
    await shoot(tester, 'Пустой месяц');
  });

  testWidgets('filters show as chips and a period replaces the months',
      (tester) async {
    await showWithLedger(tester, const Scaffold(backgroundColor: UiColors.page, body: UiTransactions()));
    await tester.tap(find.byIcon(Icons.tune_rounded));
    await tester.pumpAndSettle();
    await shoot(tester, 'Фильтры');
    transactionFilter.change(() => transactionFilter
      ..from = DateTime(2027, 1, 10)
      ..to = DateTime(2027, 1, 18)
      ..categories = {'e0'});
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Показать'), 300,
        scrollable: find.byType(Scrollable).last);
    await tapText(tester, 'Показать');
    expect(find.byType(MonthPager), findsNothing);
    expect(find.text('10 января – Сегодня'), findsOneWidget);
    await shoot(tester, 'Фильтры включены');
    await tester.tap(find.byTooltip('Вернуться к месяцу'));
    await tester.pumpAndSettle();
    expect(find.byType(MonthPager), findsOneWidget);
    expect(transactionFilter.categories, {'e0'});
  });

  testWidgets('search', (tester) async {
    await showWithLedger(tester, const SearchPage());
    await tester.enterText(find.byType(TextField), 'рынок');
    await tester.pumpAndSettle();
    expect(find.textContaining('Найдено: '), findsOneWidget);
    await shoot(tester, 'Поиск');
    await tester.enterText(find.byType(TextField), '36,4');
    await tester.pumpAndSettle();
    expect(find.text('Рынок'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.enterText(find.byType(TextField), 'ъъъ');
    await tester.pumpAndSettle();
    expect(find.text('Транзакции не найдены.'), findsOneWidget);
    await shoot(tester, 'Поиск без ответа');
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('36,4'), findsOneWidget, reason: 'remembered');
  });

  group('several at once', () {
    // Taps that lead to the database run outside the test's own clock.
    late List<Changes> sent;
    Future<void> open(WidgetTester tester, {String language = 'ru'}) async {
      sent = [];
      await tester.runAsync(() async {
        final projection = OnlineProjection((c) async => sent.add(c));
        database = FinanceDatabase(memoryExecutor().interceptWith(projection));
        await DemoHousehold(russian: true).writeTo(database);
        await projection.install(database);
      });
      addTearDown(() => tester.runAsync(database.close));
      await showWithLedger(tester, const Scaffold(backgroundColor: UiColors.page, body: UiTransactions()));
      await tester.longPress(find.byType(TransactionRow).at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(TransactionRow).at(1));
      await tester.pumpAndSettle();
      expect(selectedTransactions.value, hasLength(2));
    }

    Future<void> tapAndSave(WidgetTester tester, Finder button) async {
      await tester.runAsync(() => tester.tap(button));
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(selectedTransactions.value, isEmpty);
    }

    testWidgets('change', (tester) async {
      await open(tester);
      expect(find.text('2 на 27\u00a0€'), findsOneWidget);
      await shoot(tester, 'Выбор нескольких');
      await tester
          .runAsync(() => tester.tap(find.byIcon(Icons.edit_outlined)));
      await tester.pumpAndSettle();
      expect(find.text('Изменить 2 транзакции'), findsOneWidget);
      await shoot(tester, 'Изменить несколько');
      await tester.runAsync(() => tester.tap(find.text('Категория')));
      await tester.pumpAndSettle();
      await tapAndSave(tester, find.text('Подарки').last);
      expect(
          sent.single.map((c) => (c['row'] as Map)['category_fk']).toSet(),
          hasLength(1));
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('duplicate and delete', (tester) async {
      await open(tester);
      await tapAndSave(tester, find.byIcon(Icons.content_copy_rounded));
      expect(sent.single.where((c) => c['table'] == 'transactions'),
          hasLength(2));
      await tester.pump(const Duration(seconds: 6));
      await open(tester);
      await tester.runAsync(
          () => tester.tap(find.byIcon(Icons.delete_outline_rounded)));
      await tester.pumpAndSettle();
      expect(find.text('Удалить 2 транзакции?'), findsOneWidget);
      await tapAndSave(tester, find.text('Удалить').last);
      await tester.pump(const Duration(seconds: 6));
    });
  });

  test('a date ahead turns a record into a plan, keeping its time', () {
    final ledger = demoLedger();
    final t = ledger.transactions.firstWhere((t) => t.paid && t.type == null);
    final ahead = ManyBar.onDay(t, DateTime(2027, 2, 3), demoNow);
    expect((ahead.paid, ahead.type), (false, TransactionSpecialType.upcoming));
    expect(ahead.dateCreated.hour, t.dateCreated.hour);
    final back = ManyBar.onDay(t, DateTime(2027, 1, 2), demoNow);
    expect((back.paid, back.type), (true, null));
  });

  for (final (name, size, scale, language) in [
    ('узкий экран', narrow, 1.0, 'ru'),
    ('крупный шрифт', phone, 1.6, 'ru'),
    ('немецкий', narrow, 1.3, 'de'),
  ]) {
    testWidgets('no overflow: $name', (tester) async {
      await showWithLedger(tester, const Scaffold(backgroundColor: UiColors.page, body: UiTransactions()),
          size: size, textScale: scale, language: language);
      await shoot(tester, 'Транзакции, $name');
      selectedTransactions.value = {'t0', 't1'};
      await tester.pumpAndSettle();
      await shoot(tester, 'Выбор, $name');
      await showWithLedger(tester, const SearchPage(),
          size: size, textScale: scale, language: language);
      transactionFilter.change(
          () => transactionFilter.status = PaymentStatus.unpaid);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an empty household', (tester) async {
    await showWithLedger(tester, const Scaffold(backgroundColor: UiColors.page, body: UiTransactions()),
        ledger: demoLedger(empty: true));
    expect(find.byType(SumTile), findsNWidgets(2));
    expect(find.byType(UiNothing), findsOneWidget);
  });
}

import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/reports/category_report.dart';
import 'package:cashew_selfhosted/ui/reports/period.dart';
import 'package:cashew_selfhosted/ui/reports/reports.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_household.dart';
import 'support/demo_ledger.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(() {
    demoSettings();
    shownMonth.value = null;
  });

  final month = DateTime(demoNow.year, demoNow.month);

  testWidgets('categories add up to the month', (tester) async {
    await showWithLedger(tester, const ReportsPage());
    final ledger = demoLedger();
    expect(find.text(ledger.money(ledger.totalIn(month, income: false))),
        findsOneWidget);
    await shoot(tester, 'Отчёты');
    await tester.tap(find.text('Доходы'));
    await tester.pumpAndSettle();
    expect(find.text('Зарплата'), findsOneWidget);
    await tester.tap(find.text('Расходы'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ScaleLine).first);
    await tester.pumpAndSettle();
    expect(find.byType(CategoryReport), findsOneWidget);
    await shoot(tester, 'Категория в отчёте');
  });

  testWidgets('a month, a year and a range', (tester) async {
    await showWithLedger(tester, const ReportsPage());
    await tester.tap(find.byIcon(Icons.chevron_left_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Декабрь 2026'), findsOneWidget);
    await tester.tap(find.text('Год'));
    await tester.pumpAndSettle();
    expect(find.text('2026'), findsOneWidget);
    await tester.tap(find.text('Период'));
    await tester.pumpAndSettle();
    expect(find.text('До сегодня'), findsOneWidget);
    await shoot(tester, 'Отчёт за период');
  });

  testWidgets('flow and money', (tester) async {
    await showWithLedger(tester, const ReportsPage());
    await tester.tap(find.text('Поток').last);
    await tester.pumpAndSettle();
    await shoot(tester, 'Денежный поток');
    await tester.drag(
        find.text('Итог по месяцам'), const Offset(0, -600));
    await tester.pumpAndSettle();
    await shoot(tester, 'Поток ниже');
    await tester.tap(find.text('Деньги').last);
    await tester.pumpAndSettle();
    await shoot(tester, 'Всего денег');
  });

  test('a range includes its last day', () {
    final range =
        ReportPeriod.range(DateTime(2027, 1, 5), DateTime(2027, 1, 18, 9));
    expect(range.lastDay, DateTime(2027, 1, 18));
    expect(range.to, DateTime(2027, 1, 19));
  });

  for (final (name, size, language, scale, empty) in [
    ('узкий', narrow, 'ru', 1.0, false),
    ('крупный', phone, 'ru', 1.6, false),
    ('немецкий', narrow, 'de', 1.0, false),
    ('пусто', phone, 'ru', 1.0, true),
  ]) {
    testWidgets('fits: $name', (tester) async {
      await showWithLedger(tester, const ReportsPage(),
          ledger: demoLedger(empty: empty),
          size: size,
          language: language,
          textScale: scale);
      await shoot(tester, 'отчёт, $name', folder: 'stage8');
      await tester.tap(
          find.text(language == 'de' ? 'Fluss' : 'Поток').last);
      await tester.pumpAndSettle();
      await shoot(tester, 'поток, $name', folder: 'stage8');
    });
  }
}

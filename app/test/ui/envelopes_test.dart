import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/ui/envelopes/envelope_deck.dart';
import 'package:cashew_selfhosted/ui/envelopes/envelope_page.dart';
import 'package:cashew_selfhosted/ui/envelopes/envelopes.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_household.dart';
import 'support/demo_ledger.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(() {
    demoSettings();
    envelopeLists.value = const {};
    EnvelopeDeck.places
      ..[false] = 0
      ..[true] = 0;
  });

  const page = Material(color: Color(0xfff2f2f2), child: UiEnvelopes());
  final month = DateTime(demoNow.year, demoNow.month);
  TransactionCategory first() =>
      demoLedger().mainCategories(income: false).first;

  testWidgets('the totals agree with the cards', (tester) async {
    await showWithLedger(tester, page);
    final ledger = demoLedger();
    final spent = [
      for (final c in ledger.envelopesIn(month, income: false))
        ledger.usedIn(c, month)
    ].fold(0.0, (a, b) => a + b);
    expect(spent, closeTo(ledger.totalIn(month, income: false), .001));
    final plan = ledger.plan.totalPlanned(income: false, periodStart: month);
    expect(find.text(ledger.money(plan - spent)), findsOneWidget);
    await shoot(tester, 'Конверты');
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    await shoot(tester, 'Конверты ниже');
  });

  testWidgets('a deck is leafed through and keeps its place', (tester) async {
    await showWithLedger(tester, page);
    final deck = find.byType(EnvelopeDeck).first;
    final held = await tester.startGesture(tester.getCenter(deck));
    await held.moveBy(const Offset(-20, 0));
    await held.moveBy(const Offset(-110, 0));
    await tester.pump();
    await shoot(tester, 'Колода на полпути');
    await held.up();
    await tester.pumpAndSettle();
    expect(EnvelopeDeck.places[false], 1);
    expect(shownMonth.value, null, reason: 'the month must not turn');
    // A card behind comes to the front and nothing opens.
    await tester.tapAt(tester.getTopRight(deck) + const Offset(-130, 60));
    await tester.pumpAndSettle();
    expect(EnvelopeDeck.places[false], 2);
    expect(find.byType(EnvelopePage), findsNothing);
    await tester.fling(deck, const Offset(-300, 0), 6000);
    await tester.pumpAndSettle();
    expect(EnvelopeDeck.places[false], greaterThan(2));
    for (var i = 0; i < 9; i++) {
      await tester.fling(deck, const Offset(-300, 0), 6000);
      await tester.pumpAndSettle();
    }
    await shoot(tester, 'Конец колоды');
    await tester.tapAt(tester.getCenter(deck));
    await tester.pumpAndSettle();
    expect(find.byType(EnvelopePage), findsOneWidget);
  });

  testWidgets('the same as a list', (tester) async {
    await showWithLedger(tester, page);
    await tester.tap(find.byIcon(Icons.unfold_more_rounded).first);
    await tester.pumpAndSettle();
    expect(find.byType(EnvelopeLine), findsWidgets);
    expect(find.byType(EnvelopeDeck), findsNothing,
        reason: 'the other side is below the screen');
    await shoot(tester, 'Конверты списком');
    await tester.tap(find.byType(EnvelopeLine).first);
    await tester.pumpAndSettle();
    expect(find.byType(EnvelopePage), findsOneWidget);
    await shoot(tester, 'Открытый конверт');
  });

  testWidgets('other months', (tester) async {
    await showWithLedger(tester, page);
    shownMonth.value = monthIndex(demoNow) + 1;
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('По плану'), findsOneWidget);
    await shoot(tester, 'Конверты вперёд');
  });

  testWidgets('a household without plans', (tester) async {
    await showWithLedger(tester, page, ledger: demoLedger(empty: true));
    expect(find.text('Задать план'), findsWidgets);
    await shoot(tester, 'Конверты без планов');
    await showWithLedger(tester, EnvelopePage(first().categoryPk, month),
        ledger: demoLedger(empty: true));
    await shoot(tester, 'Конверт без плана');
  });

  group('a plan', () {
    late List<Changes> sent;
    Future<void> open(WidgetTester tester, Widget child) async {
      sent = [];
      await tester.runAsync(() async {
        final projection = OnlineProjection((c) async => sent.add(c));
        database = FinanceDatabase(memoryExecutor().interceptWith(projection));
        await DemoHousehold(russian: true).writeTo(database);
        await projection.install(database);
      });
      addTearDown(() => tester.runAsync(database.close));
      await showWithLedger(tester, child);
    }

    Future<void> tapText(WidgetTester tester, String text) async {
      await tester.tap(find.text(text).last);
      await tester.pumpAndSettle();
    }

    Future<void> done(WidgetTester tester) async {
      await tester.runAsync(() => tester.tap(find.text('Готово').last));
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 6));
    }

    Future<void> ask(WidgetTester tester) async {
      await tester.runAsync(() => tester.tap(find.text('Изменить план')));
      await tester.pumpAndSettle();
    }

    testWidgets('is saved for its own month', (tester) async {
      await open(tester, EnvelopePage(first().categoryPk, month));
      await ask(tester);
      await shoot(tester, 'План');
      await tapText(tester, '7');
      await tapText(tester, '5');
      await done(tester);
      final row = sent.single.single['row'] as Map;
      expect(row['envelope_pk'],
          '${first().categoryPk}:2027-${'${month.month}'.padLeft(2, '0')}');
      expect((row['amount'], row['wallet_fk']), (75, '0'));
    });

    testWidgets('can be in another currency', (tester) async {
      await open(tester, EnvelopePage(first().categoryPk, month));
      await ask(tester);
      await tapText(tester, r'$');
      await tapText(tester, '9');
      await done(tester);
      final row = sent.single.single['row'] as Map;
      final ledger = demoLedger();
      expect(row['amount'], 9);
      expect(ledger.currencyOf(row['wallet_fk'] as String), 'usd');
    });

    testWidgets('left as it was is not written', (tester) async {
      await open(tester, EnvelopePage(first().categoryPk, month));
      await ask(tester);
      await done(tester);
      expect(sent, isEmpty);
    });
  });

  for (final (name, size, scale, language) in [
    ('узкий экран', narrow, 1.0, 'ru'),
    ('крупный шрифт', phone, 1.6, 'ru'),
    ('немецкий', narrow, 1.3, 'de'),
  ]) {
    testWidgets('no overflow: $name', (tester) async {
      await showWithLedger(tester, page,
          size: size, textScale: scale, language: language);
      expect(tester.takeException(), isNull);
      await shoot(tester, 'Конверты, $name');
      envelopeLists.value = const {true, false};
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await showWithLedger(tester, EnvelopePage(first().categoryPk, month),
          size: size, textScale: scale, language: language);
      expect(tester.takeException(), isNull);
      await shoot(tester, 'Конверт, $name');
    });
  }
}

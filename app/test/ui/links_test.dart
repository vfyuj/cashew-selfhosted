import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/appLinks.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/notificationScanning.dart';
import 'package:cashew_selfhosted/struct/translationOverrides.dart';
import 'package:cashew_selfhosted/struct/translationOverridesFile.dart';
import 'package:cashew_selfhosted/ui/more/translations.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/demo_household.dart';
import 'support/demo_ledger.dart';
import 'support/demo_server.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(() {
    demoSettings();
    demoSession();
  });

  group('a link', () {
    late List<Changes> sent;

    Future<void> open(WidgetTester tester, String link) async {
      sent = [];
      await tester.runAsync(() async {
        final projection =
            OnlineProjection((changes) async => sent.add(changes));
        database =
            FinanceDatabase(memoryExecutor().interceptWith(projection));
        await DemoHousehold().writeTo(database);
        await projection.install(database);
      });
      addTearDown(() => tester.runAsync(database.close));
      await showWithLedger(
          tester,
          Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                  pageBuilder: (_, __, ___) => UiShell(startup: (_) {}))),
          language: 'en');
      await tester.runAsync(() async {
        // The form stays open, so opening it is not waited for.
        final opened = openAppLink(Uri.parse('https://home.example$link'));
        await Future.any(
            [opened, Future<void>.delayed(const Duration(milliseconds: 300))]);
      });
      await tester.pumpAndSettle(const Duration(milliseconds: 100),
          EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10));
    }

    List<Map<String, dynamic>> rows() => [
          for (final changes in sent)
            for (final change in changes)
              if (change['table'] == 'transactions')
                Map<String, dynamic>.from(change['row'] as Map)
        ];

    String categoryName(String pk) =>
        demoLedger(russian: false).categoriesByPk[pk]!.name;

    testWidgets('saves what it names completely', (tester) async {
      await open(
          tester,
          '/addTransaction?amount=-12.5&title=Lunch&note=with%20Ann'
          '&date=2027-01-05&category=${Uri.encodeComponent(categoryName('e1'))}');
      final row = rows().single;
      expect(row['amount'], -12.5);
      expect(row['name'], 'Lunch — with Ann');
      expect(row['category_fk'], 'e1');
      expect(find.byType(RecordPage), findsNothing);
    });

    testWidgets('opens the form without a category', (tester) async {
      await open(tester, '/addTransaction?amount=-12.5&title=Lunch');
      expect(rows(), isEmpty);
      expect(find.byType(RecordPage), findsOneWidget);
      expect(find.text('Lunch'), findsOneWidget);
    });

    testWidgets('that asks for the form never saves', (tester) async {
      await open(tester, '/addTransactionRoute?amount=-3&categoryPk=e1');
      expect(rows(), isEmpty);
      expect(find.byType(RecordPage), findsOneWidget);
    });

    testWidgets('can bring several', (tester) async {
      final list = Uri.encodeComponent('{"transactions":['
          '{"amount":-1,"categoryPk":"e1"},{"amount":-2,"categoryPk":"e1"}]}');
      await open(tester, '/addTransaction?JSON=$list');
      expect([for (final row in rows()) row['amount']], [-1, -2]);
    });

    testWidgets('of another kind is not noticed', (tester) async {
      await open(tester, '/?amount=-1&categoryPk=e1');
      expect(rows(), isEmpty);
      expect(find.byType(RecordPage), findsNothing);
    });
  });

  test('a template finds a name and an amount in a message', () {
    final template = ScannerTemplate(
      scannerTemplatePk: 't',
      dateCreated: DateTime(2027),
      templateName: 'Bank',
      contains: 'Paid',
      titleTransactionBefore: ' at ',
      titleTransactionAfter: '.',
      amountTransactionBefore: 'Paid ',
      amountTransactionAfter: ' at',
      defaultCategoryFk: 'e1',
      walletFk: '-1',
      ignore: false,
    );
    expect(readMessage(template, r'Paid $1,204.50 at CORNER SHOP.'),
        (title: 'Corner shop', amount: 1204.5));
    expect(readMessage(template, 'Paid nothing at SHOP.'), isNull);
    expect(readMessage(template, r'Paid $5 at SHOP'), isNull);
    expect(readMessage(template, 'Welcome back'), isNull);
  });

  group('corrected texts', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      translationOverrides.clear();
    });
    tearDown(translationOverrides.clear);

    test('travel in a file and join those already made', () async {
      translationOverrides['ru'] = {'cancel': 'Назад'};
      final file = buildTranslationOverridesExport();
      translationOverrides
        ..clear()
        ..['ru'] = {'copy': 'Взять'};
      expect(await importTranslationOverrides(file), 1);
      expect(translationOverrides, {
        'ru': {'copy': 'Взять', 'cancel': 'Назад'}
      });
      await expectLater(importTranslationOverrides('{"format":"other"}'),
          throwsFormatException);
      expect(translationOverrides['ru'], hasLength(2));
    });

    test('are checked for the places of values', () {
      expect(wrongPlaces('{} of {name}', '{name}: {}'), isNull);
      expect(wrongPlaces('{} left', 'left'), contains('{}'));
      expect(wrongPlaces('left', '{} left'), contains('{}'));
    });

    testWidgets('have a page with a search', (tester) async {
      await showUi(tester, const TranslationsPage());
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
      await shoot(tester, 'more/translations');
      await tester.enterText(find.byType(TextField).first, 'ui-server-busy');
      await tester.pumpAndSettle();
      expect(find.text('ui-server-busy'), findsNWidgets(2));
      expect(find.text('ui-not-opened'), findsNothing);
    });
  });
}

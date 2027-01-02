import 'package:cashew_selfhosted/ui/accounts/account_wide.dart';
import 'package:cashew_selfhosted/ui/accounts/accounts_page.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/home/wide_home.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/side_nav.dart';
import 'package:cashew_selfhosted/ui/split/split.dart';
import 'package:cashew_selfhosted/ui/transactions/many.dart';
import 'package:cashew_selfhosted/ui/transactions/transactions.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_ledger.dart';
import 'support/demo_server.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(() {
    demoSettings({
      'username': 'Анна',
      'locale': 'ru',
      'homeBlocksWide': [
        'recent', 'envelopes', 'upcoming', 'cashFlow', 'netWorth' //
      ],
    });
    demoSession();
    Bill.draft = Bill();
    shownMonth.value = null;
    transactionFilter.reset();
    selectedTransactions.value = const {};
  });

  Future<UiShellState> open(WidgetTester tester,
      {Size size = wide,
      double textScale = 1,
      String language = 'ru',
      bool empty = false}) async {
    await showWithLedger(
        tester,
        // The same kind of route as in the application.
        Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, __, ___) => UiShell(startup: (_) {})),
        ),
        size: size,
        textScale: textScale,
        language: language,
        ledger: empty ? demoLedger(empty: true) : null);
    return uiShellKey.currentState!;
  }

  Future<void> go(WidgetTester tester, UiSection section,
      {String? account}) async {
    uiShellKey.currentState!.show(section, account: account);
    await tester.pumpAndSettle();
  }

  double pageRight(WidgetTester tester) => tester
      .getRect(find
          .byWidgetPredicate(
              (w) => w is UiPlaceScope && w.place == UiPlace.page)
          .first)
      .right;

  testWidgets('every section is a page of its own', (tester) async {
    await open(tester);
    for (final section in UiSection.values) {
      if (section == UiSection.more) continue;
      await go(tester, section);
      await shoot(tester, section.name, folder: 'wide');
    }
    await go(tester, UiSection.accounts, account: '0');
    await shoot(tester, 'account', folder: 'wide');
  });

  for (final (name, size, scale) in const [
    ('700', Size(700, 900), 1.0),
    ('1000', Size(1000, 760), 1.0),
    ('1920', Size(1920, 1080), 1.0),
    ('large type', Size(1280, 849), 1.6),
  ]) {
    testWidgets('nothing overflows: $name', (tester) async {
      await open(tester, size: size, textScale: scale);
      for (final section in UiSection.values) {
        if (section == UiSection.more) continue;
        await go(tester, section);
        await shoot(tester, '$name ${section.name}', folder: 'wide-sizes');
      }
      await go(tester, UiSection.accounts, account: '0');
      await shoot(tester, '$name account', folder: 'wide-sizes');
      await go(tester, UiSection.transactions);
      await tester.tap(find.text('Пекарня').first);
      await tester.pumpAndSettle();
      await shoot(tester, '$name layer', folder: 'wide-sizes');
    });
  }

  testWidgets('a layer stands beside the page, which stays in use',
      (tester) async {
    await open(tester);
    await go(tester, UiSection.transactions);
    expect(pageRight(tester), 1270);
    await tester.tap(find.text('Пекарня').first);
    await tester.pumpAndSettle();
    expect(pageRight(tester), 1280 - 420);
    expect(find.byType(RecordPage), findsOneWidget);
    await shoot(tester, 'layer', folder: 'wide');

    // Another row takes the place of the first one.
    await tester.tap(find.text('Пицца').first);
    await tester.pumpAndSettle();
    expect(find.byType(RecordPage), findsOneWidget);
    expect(find.widgetWithText(UiField, 'Пицца'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(RecordPage), findsNothing);
    expect(pageRight(tester), 1270);
  });

  testWidgets('a sheet comes up from the bottom', (tester) async {
    await open(tester);
    await go(tester, UiSection.accounts, account: '0');
    await tester.tap(find.text('1\u00a0863\u00a0€').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final keypad = find.byType(UiKeypad);
    final early = tester.getRect(keypad);
    await tester.pumpAndSettle();
    final late = tester.getRect(keypad);
    expect(early.top, greaterThan(late.top));
    expect((early.left, late.center.dx), (late.left, wide.width / 2));
    expect(tester.getRect(find.byType(BottomSheet)).bottom, wide.height);
    await shoot(tester, 'sheet', folder: 'wide');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(keypad, findsNothing);
  });

  testWidgets('what was typed is asked about before it goes', (tester) async {
    final shell = await open(tester);
    await go(tester, UiSection.transactions);
    await tester.tap(find.text('Пекарня').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(UiField, 'Пекарня'), 'Булочная');
    await tester.pump();

    await tester.tap(find.text('Пицца').first);
    await tester.pumpAndSettle();
    await shoot(tester, 'unsaved', folder: 'wide');
    await tester.tap(find.text('Вернуться'));
    await tester.pumpAndSettle();
    expect(find.text('Булочная'), findsOneWidget);

    await tester.tap(find.text('Долги'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Не сохранять'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordPage), findsNothing);
    expect(shell.section, UiSection.loans);
  });

  testWidgets('resizing the window loses nothing', (tester) async {
    final shell = await open(tester);
    await go(tester, UiSection.transactions);
    await tester.tap(find.text('Пекарня').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(UiField, 'Пекарня'), 'Булочная');
    tester.view.physicalSize = phone;
    await tester.pumpAndSettle();
    expect(find.text('Булочная'), findsOneWidget);
    expect(shell.tab, 1);
    await shoot(tester, 'narrowed', folder: 'wide');
    tester.view.physicalSize = wide;
    await tester.pumpAndSettle();
    expect(find.text('Булочная'), findsOneWidget);
  });

  test('cards share the row, or scroll with half a card showing', () {
    expect(WideHome.cardWidth(1000, 2), 340);
    expect(WideHome.cardWidth(1000, 5), 192);
    final width = WideHome.cardWidth(1000, 12);
    expect(width, greaterThanOrEqualTo(178));
    expect((1000 + 10) / (width + 10) % 1, closeTo(.5, .06));
  });

  testWidgets('many accounts on the home page scroll sideways', (tester) async {
    await open(tester, size: const Size(900, 800));
    final row = find.byKey(const PageStorageKey('home cards'));
    final position = tester
        .state<ScrollableState>(
            find.descendant(of: row, matching: find.byType(Scrollable)))
        .position;
    expect(position.maxScrollExtent, greaterThan(0));
    await shoot(tester, 'many accounts', folder: 'wide');
    final pointer = TestPointer(1, PointerDeviceKind.trackpad)
      ..hover(tester.getCenter(row));
    await tester.sendEventToBinding(pointer.scroll(const Offset(60, 0)));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
  });

  testWidgets('a click with Ctrl chooses several', (tester) async {
    await open(tester);
    await go(tester, UiSection.transactions);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Пекарня').first);
    await tester.pumpAndSettle();
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.tap(find.text('Пицца').first);
    await tester.pumpAndSettle();
    expect(selectedTransactions.value, hasLength(2));
    expect(find.byType(RecordPage), findsNothing);
    await shoot(tester, 'many', folder: 'wide');
  });

  testWidgets('an account filters by a category of its ring', (tester) async {
    await open(tester);
    await tester.tap(find.text('Общая карта').first);
    await tester.pumpAndSettle();
    expect(find.byType(WideAccount), findsOneWidget);
    expect(find.text('Такси'), findsOneWidget);
    // The largest part starts at the top and goes clockwise.
    await tester.tapAt(
        tester.getCenter(find.byType(SpendingRing)) + const Offset(82, 10));
    await tester.pumpAndSettle();
    expect(find.text('Такси'), findsNothing);
    await shoot(tester, 'account category', folder: 'wide');
    await tester.tapAt(
        tester.getCenter(find.byType(SpendingRing)) + const Offset(82, 10));
    await tester.pumpAndSettle();
    expect(find.text('Такси'), findsOneWidget);
    uiShellKey.currentState!.back();
    await tester.pumpAndSettle();
    expect(find.byType(AccountsPage), findsOneWidget);
  });

  testWidgets('a new household', (tester) async {
    await open(tester, empty: true);
    for (final section in UiSection.values) {
      if (section == UiSection.more) continue;
      await go(tester, section);
      await shoot(tester, 'empty ${section.name}', folder: 'wide-sizes');
    }
  });
}

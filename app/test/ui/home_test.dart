import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart';
import 'package:cashew_selfhosted/ui/home/deck.dart';
import 'package:cashew_selfhosted/ui/home/home.dart';
import 'package:cashew_selfhosted/ui/home/home_settings.dart';
import 'package:cashew_selfhosted/ui/goals/goals.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/loans/loan_page.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:cashew_selfhosted/ui/scheduled/scheduled.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/transactions/transactions.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_household.dart';
import 'support/demo_ledger.dart';
import 'support/shots.dart';

Widget shell(Widget page) => UiBase(
      page: Stack(children: [
        page,
        Positioned(
            right: 15, bottom: 15, child: UiPlus(label: '+', onTap: () {})),
      ]),
      bottom: UiNav(index: 0, onChanged: (_) {}),
    );

void main() {
  setUpAll(loadUiFonts);
  setUp(() => demoSettings({'username': 'Анна'}));

  const all = [
    'recent', 'envelopes', 'upcoming', 'cashFlow', 'loans', 'netWorth',
    'heatMap' //
  ];

  group('figures', () {
    test('money follows the language, the currency and its rate', () {
      final ru = demoLedger(), en = demoLedger(russian: false);
      expect(ru.money(1863), '1\u00a0863\u00a0€');
      expect(ru.money(-36.4), '−36,40\u00a0€');
      expect(ru.money(5, plus: true), '+5\u00a0€');
      expect(ru.money(-.001), '0\u00a0€');
      expect(en.money(1863.5), '€1,863.50');
      expect(en.money(-18, currency: 'usd'), '−\$18');
      expect(ru.money(117.4, currency: 'rsd'), '117\u00a0Дин.');
      expect(ru.digitsOf('btc'), 7);
      demoSettings({
        'currencyDecimals': {'eur': 0, 'rsd': 2},
        'alwaysShowDecimals': true
      });
      expect(ru.money(36.4), '36\u00a0€');
      expect(ru.money(117, currency: 'rsd'), '117,00\u00a0Дин.');
    });

    test('a sum of another currency, in the primary one', () {
      final ledger = demoLedger();
      // 11 $ at 1.1 per euro, whatever the direction.
      expect(ledger.inMainText(-11, 'usd'), '≈\u00a010\u00a0€');
      expect(ledger.inMainText(11, 'eur'), isNull);
      expect(ledger.inMainText(0, 'usd'), isNull);
      expect(ledger.inMainText(11, 'zzz'), isNull, reason: 'it has no rate');
    });

    test('a converted sum shows nothing below half a US cent', () {
      for (final (rate, text) in [
        // One unit of the last digit is worth 1, 3 and 0.9 cents.
        (1.0, '≈\u00a012,35\u00a0€'),
        (3.38, '≈\u00a041,7\u00a0€'),
        (111.0, '≈\u00a01\u00a0370\u00a0€'),
        // 0.51 and 0.49 cents.
        (.0000195, '≈\u00a00,0002407\u00a0€'),
        (.0000205, '≈\u00a00,000253\u00a0€'),
      ]) {
        demoSettings({
          'cachedCurrencyExchange': {'usd': 1.0, 'eur': rate},
          'currencyDecimals': {'eur': 8},
        });
        expect(demoLedger().inMainText(12.345, 'usd'), text, reason: '$rate');
      }
      // A choice of fewer digits stays.
      demoSettings({
        'currencyDecimals': {'eur': 0}
      });
      expect(demoLedger().inMainText(12.345, 'usd'), '≈\u00a011\u00a0€');
      expect(demoLedger().inMainText(.001, 'usd'), isNull);
    });

    test('a shared sign gets the code of its currency', () {
      final demo = demoLedger(), usd = demo.walletsByPk['3']!;
      expect(demo.money(5, currency: 'usd'), '5\u00a0\$');
      expect(demo.signOf('cad'), 'CAD', reason: 'dollars are here already');
      final both = Ledger(
        now: demoNow,
        locale: 'ru',
        wallets: [
          ...demo.walletsByPk.values,
          usd.copyWith(walletPk: 'cad', currency: const Value('cad')),
        ],
        categories: const [],
        transactions: const [],
      );
      expect(both.money(-5, currency: 'cad'), '−5\u00a0\$\u00a0CAD');
      expect(both.money(5, currency: 'usd'), '5\u00a0\$\u00a0USD');
      expect(both.signOf('usd'), 'USD');
      expect(both.money(5), '5\u00a0€');
    });

    testWidgets('stands in every list except that of the account',
        (tester) async {
      final demo = demoLedger(), lunch = demo.recorded.first;
      final ledger = Ledger(
        now: demoNow,
        locale: 'ru',
        wallets: demo.walletsByPk.values.toList(),
        categories: demo.categories,
        transactions: [lunch.copyWith(walletFk: '3', amount: -11)],
      );
      const about = '≈\u00a010\u00a0€';
      for (final (currency, found) in [
        (null, findsOneWidget),
        ('usd', findsNothing)
      ]) {
        await showWithLedger(
            tester,
            Scaffold(
              body: Builder(
                builder: (context) => ListView(
                    children: dayBoxes(context, ledger.recorded,
                        onTap: (_) {}, currency: currency)),
              ),
            ),
            ledger: ledger);
        expect(find.text(about), found);
        expect(find.text('−11\u00a0\$'), findsWidgets);
      }
    });

    for (final (name, scale) in [('узкий', 1.0), ('крупный', 1.6)]) {
      testWidgets('fits wherever it stands: $name', (tester) async {
        // The dollar account is the main one, so nearly every sum has it.
        demoSettings({
          'username': 'Анна',
          'selectedWalletPk': '3',
          'homeBlocks': ['recent', 'upcoming'],
        });
        for (final (i, page) in <Widget>[
          const Scaffold(body: UiHome()),
          const Scaffold(body: UiTransactions()),
          const ScheduledPage(),
          const LoanPage('l0'),
          const GoalPage('g0'),
          RecordPage.edit(demoLedger().recorded.first),
        ].indexed) {
          await showWithLedger(tester, page,
              size: scale == 1 ? narrow : phone, textScale: scale);
          expect(tester.takeException(), isNull);
          expect(find.textContaining('≈'), findsWidgets);
          await shoot(tester, 'В долларах $i $name');
        }
      });
    }

    test('balances, totals and loans of the household', () {
      final ledger = demoLedger();
      expect(ledger.balanceOf('0'), 1863);
      // 1250 $ at 1.1 per euro.
      expect(ledger.netWorth, closeTo(1863 + 93 + 5400 + 780 + 1136.36, .01));
      expect(ledger.due.map((t) => t.name).take(3),
          ['Страховка', 'Интернет', 'Музыка']);
      expect(ledger.recorded.first.name, 'Обед');
      final open = {
        for (final l in ledger.loans)
          if (!l.closed) l.loan!.objectivePk: (l.lent, l.leftInMain.round())
      };
      expect(open, {'l0': (true, 180), 'l1': (true, 45), 'l2': (false, 750)});
      final history = ledger.netWorthHistory(3);
      expect(history.last.$2, ledger.netWorth);
      expect(history.map((p) => p.$1.month), [11, 12, 1]);
    });
  });

  testWidgets('home as on the prototype', (tester) async {
    await showWithLedger(tester, shell(const UiHome()));
    expect(find.text('Последние транзакции'), findsOneWidget);
    // Card: the whole width but 8 on each side, in a bank card's proportions.
    final card = tester.getRect(find.byType(AccountCard).last);
    expect(card.width, 374);
    expect(card.height, closeTo(374 * 53.98 / 85.6, .01));
    // The primary card is whole, two more show 42 and the rest 7 each.
    final cards = find.byType(AccountCard);
    final tops = [
      for (var i = 0; i < 5; i++) tester.getTopLeft(cards.at(i)).dy
    ];
    expect([for (var i = 1; i < 5; i++) tops[i] - tops[i - 1]], [7, 7, 42, 42]);
    await shoot(tester, 'Главная');
  });

  testWidgets('the deck unfolds under the finger and returns', (tester) async {
    await showWithLedger(tester, shell(const UiHome()));
    final folded = tester.getRect(find.byType(AccountCard).last);
    await tester.timedDrag(find.byType(AccountCard).last, const Offset(0, 200),
        const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final second = find.byType(AccountCard).at(3);
    expect(tester.getRect(second).width, 374);
    expect(
        tester.getTopLeft(find.byType(AccountCard).last).dy -
            tester.getTopLeft(second).dy,
        closeTo(folded.height + 8, .5));
    // What was below the accounts has left the screen.
    expect(tester.getTopLeft(find.text('Последние транзакции')).dy,
        greaterThan(762));
    await tester.fling(second, const Offset(0, -150), 2000);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(AccountCard).last), folded);

    for (var i = 0; i < 4; i++) {
      await tester.fling(
          find.byType(AccountCard).at(0), const Offset(0, 300), 3000,
          warnIfMissed: false);
      await tester.pumpAndSettle();
    }
    expect(find.text('Настроить список счетов'), findsOneWidget);
    await shoot(tester, 'Колода до конца');
  });

  testWidgets('every block', (tester) async {
    demoSettings({'username': 'Анна', 'homeBlocks': all});
    await showWithLedger(tester, shell(const UiHome()),
        size: const Size(390, 2500));
    for (final text in [
      'Конверты',
      'Предстоит',
      'Денежный поток',
      'Твои долги',
      'Всего денег',
      'Карта трат'
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    await shoot(tester, 'Все блоки');
  });

  testWidgets('a new household', (tester) async {
    demoSettings({'username': 'Анна', 'homeBlocks': all});
    await showWithLedger(tester, shell(const UiHome()),
        ledger: demoLedger(empty: true), size: const Size(390, 2200));
    expect(find.text('Предстоящих платежей нет.'), findsOneWidget);
    expect(find.text('Новый долг'), findsOneWidget);
    await shoot(tester, 'Новый аккаунт');
  });

  for (final (name, size, scale, language) in [
    ('узкий экран', narrow, 1.0, 'ru'),
    ('крупный шрифт', phone, 1.6, 'ru'),
    ('немецкий', narrow, 1.3, 'de'),
  ]) {
    testWidgets('no overflow: $name', (tester) async {
      demoSettings({'username': 'Анна', 'homeBlocks': all});
      await showWithLedger(tester, shell(const UiHome()),
          size: Size(size.width, 2900), textScale: scale, language: language);
      expect(tester.takeException(), isNull);
      await shoot(tester, 'Главная, $name');
    });
  }

  testWidgets('setting up the home page', (tester) async {
    await showWithLedger(tester, shell(const UiHome()));
    await tester.tap(find.byIcon(Icons.dashboard_customize_outlined));
    await tester.pumpAndSettle();
    expect(find.byType(HomeSettings), findsOneWidget);
    await shoot(tester, 'Главный экран');
    expect(find.byType(UiSwitch), findsNWidgets(7));
    expect(homeBlocks(wide: false), [HomeBlock.recent]);
    expect(appStateSettings['homeBlocks'], ['recent']);
  });

  testWidgets('a hidden account leaves the deck, an archived one everything',
      (tester) async {
    demoSettings({
      'hiddenWalletPks': ['1']
    });
    final ledger = demoLedger();
    expect(ledger.homeAccounts.map((w) => w.walletPk), ['0', '2', '3', '4']);
    final archived = Ledger(
        now: ledger.now,
        locale: 'ru',
        wallets: ledger.allAccounts,
        categories: ledger.categories,
        transactions: ledger.transactions,
        archivedWallets: {'2'});
    expect(archived.accounts.map((w) => w.walletPk), ['0', '1', '3', '4']);
    expect(archived.netWorth, ledger.netWorth);
  });
}

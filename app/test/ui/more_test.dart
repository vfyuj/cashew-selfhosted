import 'package:cashew_selfhosted/struct/changelog.dart';
import 'package:cashew_selfhosted/struct/trash.dart';
import 'package:cashew_selfhosted/struct/csvExport.dart';
import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerBackup.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/more/about.dart';
import 'package:cashew_selfhosted/ui/more/backups.dart';
import 'package:cashew_selfhosted/ui/more/currencies.dart';
import 'package:cashew_selfhosted/ui/more/log.dart';
import 'package:cashew_selfhosted/ui/more/me.dart';
import 'package:cashew_selfhosted/ui/more/more.dart';
import 'package:cashew_selfhosted/ui/more/people.dart';
import 'package:cashew_selfhosted/ui/more/settings.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:cashew_selfhosted/ui/scheduled/scheduled.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:csv/csv.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'support/demo_household.dart';
import 'support/demo_ledger.dart';
import 'support/demo_server.dart';
import 'support/shots.dart';

/// The household as if someone had been recording an hour ago.
Ledger writtenLedger() {
  final ledger = demoLedger();
  return Ledger(
    now: ledger.now,
    locale: 'ru',
    wallets: ledger.walletsByPk.values.toList(),
    categories: ledger.categoriesByPk.values.toList(),
    transactions: [
      for (final (i, t) in ledger.transactions.indexed)
        t.copyWith(
            dateTimeModified: Value(demoNow.subtract(Duration(hours: i * 5))))
    ],
    envelopes: const [],
    objectives: ledger.objectives,
  );
}

void main() {
  setUpAll(() async {
    await loadUiFonts();
    packageInfoGlobal = PackageInfo(
        appName: 'Cashew', packageName: '', version: '3.0.0', buildNumber: '1');
  });
  setUp(() {
    demoSettings({'username': 'Анна', 'locale': 'ru'});
    demoSession();
    serverRateOverrides = {'usd': 1.0};
    serverRatesFetchedAt = demoNow;
  });
  tearDown(() {
    selfHostedSession = null;
    cachedServerProfile = null;
    serverRateOverrides = {};
  });

  testWidgets('everything that is not daily', (tester) async {
    await showWithLedger(
        tester, const Scaffold(backgroundColor: UiColors.page, body: UiMore()));
    expect(find.text('Анна'), findsOneWidget);
    expect(find.text('Администратор, home.example'), findsOneWidget);
    await shoot(tester, 'Ещё');
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('Люди и доступ'), findsOneWidget);
    await shoot(tester, 'Ещё, ниже');
  });

  testWidgets('an ordinary member does not see administration', (tester) async {
    demoSession(admin: false);
    await showWithLedger(
        tester, const Scaffold(backgroundColor: UiColors.page, body: UiMore()),
        size: const Size(390, 1600));
    expect(find.text('Резервные копии'), findsOneWidget);
    expect(find.text('Люди и доступ'), findsNothing);

    await showWithLedger(tester, BackupsPage(backups: DemoBackups()),
        size: const Size(390, 1200));
    expect(find.text('Загрузить из Cashew'), findsNothing);
    expect(find.textContaining('только администратор'), findsOneWidget);
    await tester.tap(find.text('Сегодня, 03:00'));
    await tester.pumpAndSettle();
    expect(find.text('Скачать'), findsOneWidget);
    expect(find.text('Восстановить'), findsNothing);

    await showWithLedger(tester, const CurrenciesPage());
    await tester.tap(find.text('Dollar'));
    await tester.pumpAndSettle();
    expect(find.text('Знаков после запятой'), findsOneWidget);
    expect(find.text('Задать свой курс'), findsNothing);
  });

  testWidgets('a member with data of their own may restore it', (tester) async {
    demoSession(admin: false, people: 1);
    await showWithLedger(tester, BackupsPage(backups: DemoBackups()),
        size: const Size(390, 1200));
    expect(find.text('Загрузить из Cashew'), findsOneWidget);
  });

  testWidgets('settings show only what works here', (tester) async {
    await showWithLedger(tester, const UiSettings(native: false),
        size: const Size(390, 1200));
    expect(find.text('Уведомления'), findsNothing);
    expect(find.text('Защита'), findsNothing);
    expect(find.text('Понедельник'), findsOneWidget);
    await shoot(tester, 'Настройки');
    await tester.tap(find.text('Язык'));
    await tester.pumpAndSettle();
    await shoot(tester, 'Язык');
    await showWithLedger(tester, const UiSettings(native: true, lockable: true),
        size: const Size(390, 1400));
    expect(find.text('Уведомления'), findsOneWidget);
    expect(find.text('Вход по лицу или отпечатку'), findsOneWidget);
    await shoot(tester, 'Настройки телефона');
  });

  testWidgets('own account', (tester) async {
    await showWithLedger(tester, const MePage());
    await shoot(tester, 'Аккаунт');
    await tester.tap(find.text('Сменить пароль'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'old password');
    await tester.enterText(find.byType(TextField).last, 'short');
    await tester.tap(find.text('Сменить'));
    await tester.pumpAndSettle();
    expect(find.text('В пароле должно быть от 8 символов.'), findsOneWidget);
    await shoot(tester, 'Новый пароль');
  });

  testWidgets('people', (tester) async {
    await showWithLedger(tester, PeoplePage(load: () async => demoPeople));
    expect(find.text('Анна (ты)'), findsOneWidget);
    expect(find.text('Участник, отдельные данные'), findsOneWidget);
    await shoot(tester, 'Люди');
    await tester.tap(find.text('Вера'));
    await tester.pumpAndSettle();
    await shoot(tester, 'Действия с человеком');
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(
        find.textContaining('отдельные данные этого человека'), findsOneWidget);
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить'));
    await tester.pumpAndSettle();
    await shoot(tester, 'Новый человек');
    final page = tester.element(find.byType(NewPersonPage));
    showTemporaryPassword(page, 'Игорь', 'k7Rm-92xQ');
    await tester.pumpAndSettle();
    await shoot(tester, 'Временный пароль');
    // A stray tap beside the sheet does not lose the password.
    await tester.tapAt(const Offset(195, 30));
    await tester.pumpAndSettle();
    expect(find.text('k7Rm-92xQ'), findsOneWidget);
  });

  testWidgets('without a connection the list of people says so',
      (tester) async {
    await showWithLedger(tester, PeoplePage(load: () async => null));
    expect(find.text('Попробовать снова'), findsOneWidget);
  });

  testWidgets('copies on the server', (tester) async {
    final backups = DemoBackups();
    await showWithLedger(tester, BackupsPage(backups: backups),
        size: const Size(390, 1000));
    expect(find.text('Вчера, 20:15'), findsOneWidget);
    expect(find.text('Перед восстановлением'), findsOneWidget);
    await shoot(tester, 'Копии');
    await tester.tap(find.text('Каждый день'));
    await tester.pumpAndSettle();
    await shoot(tester, 'Как часто');
    await tester.tap(find.text('Раз в 2 недели'));
    await tester.pumpAndSettle();
    expect(backups.autoDays, 14);
    await sharedPreferences.remove(backups.autoKey);

    await tester.tap(find.text('Вчера, 20:15'));
    await tester.pumpAndSettle();
    await shoot(tester, 'Действия с копией');
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(backups.files.length, 1);
    await tester.pump(const Duration(seconds: 3));

    // An unreadable file changes nothing and says what is wrong with it.
    await tester.tap(find.text('Сегодня, 03:00'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Восстановить'));
    await tester.pumpAndSettle();
    expect(find.text('Это не копия Cashew.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('restoring shows both sides first', (tester) async {
    List<int> rows(int n) => List.filled(n, 0);
    final preview = RestorePreview(
        DemoBackups(),
        {
          'tables': {
            'wallets': rows(5),
            'transactions': rows(1204),
            'categories': rows(15),
            'category_envelopes': rows(40)
          }
        },
        {
          'wallets': rows(5),
          'transactions': rows(1198),
          'categories': rows(14),
          'category_envelopes': rows(40)
        },
        [],
        BackupRepairs()..recoveredCategories = 2);
    await showWithLedger(
        tester,
        Material(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: RestoreQuestion(preview))));
    expect(find.text('1198'), findsOneWidget);
    expect(find.textContaining('временными именами (2)'), findsOneWidget);
    await shoot(tester, 'Восстановление');
  });

  test('a deleted transfer is one line of the log', () {
    final ledger = demoLedger();
    final purchase =
        ledger.transactions.firstWhere((t) => t.paid && t.categoryFk != '0');
    final into = purchase.copyWith(
        transactionPk: 'into', amount: 50, categoryFk: '0', income: true);
    final out = into.copyWith(
        transactionPk: 'out',
        amount: -50,
        income: false,
        pairedTransactionFk: const Value('into'));
    final gone = {
      for (final t in [into, out, purchase.copyWith(transactionPk: 'p')])
        t.transactionPk: t
    };
    final back = logLines(
            ledger, {for (final pk in gone.keys) pk: demoNow}, (pk) => gone[pk],
            limit: 1000)
        .where((l) => l.deleted.isNotEmpty)
        .toList();
    expect(back.map((l) => l.deleted.length), unorderedEquals([2, 1]));
    expect(
        back.firstWhere((l) => l.deleted.length == 2).transaction.amount, -50);
  });

  testWidgets('the log page', (tester) async {
    final gone = writtenLedger()
        .transactions
        .firstWhere((t) => t.paid && t.categoryFk != '0')
        .copyWith(transactionPk: 'gone');
    rememberDeleted(gone);
    addTearDown(recentlyDeleted.clear);
    await showWithLedger(
        tester, LogPage(removedAt: Stream.value({'gone': demoNow})),
        ledger: writtenLedger());
    expect(find.text('Вернуть'), findsOneWidget);
    await shoot(tester, 'Журнал');
    await showWithLedger(tester, LogPage(removedAt: Stream.value(const {})),
        ledger: demoLedger(empty: true));
    expect(find.text('Пока ничего не записано.'), findsOneWidget);
  });

  testWidgets('where notifications lead', (tester) async {
    Future<void> open(String target, Ledger ledger) async {
      await showWithLedger(tester, const Text('here'), ledger: ledger);
      UiGo.outside(target, tester.element(find.text('here')));
      await tester.pumpAndSettle();
    }

    await open('addTransaction', demoLedger());
    expect(find.byType(RecordPage), findsOneWidget);
    // Something is overdue, so the list opens.
    await open('upcomingTransaction', demoLedger());
    expect(find.byType(ScheduledPage), findsOneWidget);
    // Only one payment, and it is tomorrow.
    final all = demoLedger();
    final due = all.due.first.copyWith(
        dateCreated: DateTime(demoNow.year, demoNow.month, demoNow.day + 1));
    await open(
        'upcomingTransaction',
        Ledger(
            now: demoNow,
            locale: 'ru',
            wallets: all.walletsByPk.values.toList(),
            categories: all.categoriesByPk.values.toList(),
            transactions: [due],
            envelopes: const [],
            objectives: const []));
    expect(find.byType(ScheduledPage), findsNothing);
    expect(find.text('Оплатить'), findsWidgets);
  });

  testWidgets('currencies', (tester) async {
    await showWithLedger(tester, const CurrenciesPage());
    expect(find.text('USD, свой курс'), findsOneWidget);
    await shoot(tester, 'Валюты');
    await tester.tap(find.text('Dollar'));
    await tester.pumpAndSettle();
    expect(find.text('Вернуть курс сервера'), findsOneWidget);
    await shoot(tester, 'Одна валюта');
  });

  testWidgets('about and what is new', (tester) async {
    await showWithLedger(tester, const AboutPage());
    await shoot(tester, 'О приложении');
    await showWithLedger(tester, const WhatsNewPage());
    expect(find.text('2.4.0'), findsOneWidget);
    await shoot(tester, 'Что нового');
  });

  test('the changelog is read by versions', () {
    expect(changelog('\n  < 2.0\n ## a\n b\n c\n\n < 1.0\n d').map((v) => '$v'),
        ['(2.0, [(a, b), (, c)])', '(1.0, [(, d)])']);
  });

  test('the table holds every paid transaction', () {
    final ledger = demoLedger();
    final rows = const CsvToListConverter().convert(transactionsCsv(ledger));
    expect(rows.length, 1 + ledger.transactions.where((t) => t.paid).length);
    expect(
        rows.first.take(5), ['account', 'amount', 'currency', 'title', 'date']);
  });

  for (final (name, size, language, scale) in [
    ('360', narrow, 'ru', 1.0),
    ('крупный шрифт', phone, 'ru', 1.6),
    ('немецкий', phone, 'de', 1.0),
    ('английский', phone, 'en', 1.0),
  ]) {
    testWidgets('fits: $name', (tester) async {
      for (final (title, page) in [
        ('Ещё', const Scaffold(backgroundColor: UiColors.page, body: UiMore())),
        ('Настройки', const UiSettings(native: true, lockable: true)),
        ('Аккаунт', const MePage()),
        ('Люди', PeoplePage(load: () async => demoPeople)),
        ('Новый человек', const NewPersonPage()),
        ('Копии', BackupsPage(backups: DemoBackups())),
        ('Журнал', LogPage(removedAt: Stream.value(const {}))),
        ('Валюты', const CurrenciesPage()),
        ('О приложении', const AboutPage()),
      ]) {
        await showWithLedger(tester, page,
            size: size, language: language, textScale: scale);
        await shoot(tester, '$title, $name', folder: 'stage9');
      }
    });
  }
}

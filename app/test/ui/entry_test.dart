import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/ui/entry/entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_ledger.dart';
import 'support/demo_server.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(() {
    demoSettings({'username': 'Анна'});
    selfHostedSession = null;
  });
  tearDown(() {
    selfHostedSession = null;
    cachedServerProfile = null;
  });

  testWidgets('from the address to signing in', (tester) async {
    bool? answer;
    String? asked;
    var result = ServerCallResult.invalidCredentials;
    var done = 0;
    await showUi(
        tester,
        EntryPage(
            ask: (url) async {
              asked = url;
              return answer;
            },
            signIn: (
                    {required serverUrl,
                    required email,
                    required password}) async =>
                result,
            done: () async => done++));
    await shoot(tester, 'Адрес сервера');
    await tester.enterText(find.byType(TextField), 'home.example');
    await tester.tap(find.text('Продолжить'));
    await tester.pumpAndSettle();
    expect(asked, 'https://home.example');
    expect(find.textContaining('сервера нет'), findsOneWidget);
    await shoot(tester, 'Неверный адрес');

    answer = false;
    await tester.tap(find.text('Продолжить'));
    await tester.pumpAndSettle();
    expect(find.text('home.example'), findsOneWidget);
    await shoot(tester, 'Вход');
    await tester.enterText(find.byType(TextField).first, 'Анна');
    await tester.enterText(find.byType(TextField).last, 'wrong');
    for (final (value, text) in [
      (ServerCallResult.invalidCredentials, 'Имя или пароль не подходят.'),
      (ServerCallResult.tooMany, 'Слишком много попыток. Подожди минуту.'),
      (ServerCallResult.conflict, 'Это имя у нескольких людей. Введи почту.'),
    ]) {
      result = value;
      await tester.tap(find.text('Войти'));
      await tester.pumpAndSettle();
      expect(find.text(text), findsOneWidget);
    }
    await shoot(tester, 'Ошибка входа');
    result = ServerCallResult.ok;
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(done, 1);
  });

  testWidgets('the first account', (tester) async {
    Map<String, String>? made;
    await showUi(
        tester,
        EntryPage(
            own: 'https://home.example',
            ask: (_) async => true,
            setup: (
                {required serverUrl,
                required email,
                required name,
                required password}) async {
              made = {'name': name, 'email': email};
              return ServerCallResult.ok;
            },
            done: () async {}));
    expect(find.text('Сервер пока пустой'), findsOneWidget);
    expect(find.text('Другой сервер'), findsNothing, reason: 'web has one');
    await shoot(tester, 'Первый аккаунт');
    await tester.enterText(find.byType(TextField).at(0), 'Анна');
    await tester.enterText(find.byType(TextField).at(1), 'anna@example.test');
    await tester.enterText(find.byType(TextField).at(2), '1234567');
    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    expect(made, isNull);
    expect(find.text('В пароле должно быть от 8 символов.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(2), '12345678');
    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();
    expect(made, {'name': 'Анна', 'email': 'anna@example.test'});
  });

  testWidgets('a silent server, an expired session, the lock', (tester) async {
    await showUi(
        tester, EntryPage(own: 'https://home.example', ask: (_) async => null));
    expect(find.text('Сервер не отвечает'), findsOneWidget);
    await shoot(tester, 'Сервер молчит');
    demoSession();
    await showUi(tester,
        EntryPage(own: 'https://home.example', ask: (_) async => false));
    expect(find.text('Войди ещё раз'), findsOneWidget);
    expect(find.text('anna@example.test'), findsOneWidget);
    await shoot(tester, 'Войди ещё раз');
    await showUi(tester, EntryLock(onUnlock: () {}));
    await shoot(tester, 'Блокировка');
  });

  for (final (name, size, language, scale) in [
    ('360', narrow, 'ru', 1.0),
    ('крупный шрифт', phone, 'ru', 1.6),
    ('немецкий', phone, 'de', 1.0),
    ('с клавиатурой', const Size(390, 460), 'ru', 1.0),
  ]) {
    testWidgets('fits: $name', (tester) async {
      for (final (title, page) in [
        ('Вход', EntryPage(ask: (_) async => false)),
        (
          'Первый аккаунт',
          EntryPage(own: 'https://home.example', ask: (_) async => true)
        ),
        ('Не открылось', const EntryWaiting(ConnectionStateLedger.conflict)),
      ]) {
        await showUi(tester, page,
            size: size, locale: Locale(language), textScale: scale);
        await shoot(tester, '$title, $name', folder: 'stage9');
      }
    });
  }

  testWidgets('on a wide screen the question stands beside the cards',
      (tester) async {
    await showUi(
        tester,
        EntryPage(
            ask: (_) async => false,
            signIn: (
                    {required serverUrl,
                    required email,
                    required password}) async =>
                ServerCallResult.ok,
            done: () async {}),
        size: wide);
    await tester.enterText(find.byType(TextField), 'home.example');
    await tester.tap(find.text('Продолжить'));
    await tester.pumpAndSettle();
    final field = tester.getRect(find.byType(TextField).first);
    expect(field.left, greaterThan(wide.width - 460));
    await shoot(tester, 'Вход', folder: 'wide');

    // Typed text survives a window that becomes narrow.
    await tester.enterText(find.byType(TextField).first, 'Анна');
    tester.view.physicalSize = phone * tester.view.devicePixelRatio;
    await tester.pumpAndSettle();
    expect(find.text('Анна'), findsOneWidget);
  });
}

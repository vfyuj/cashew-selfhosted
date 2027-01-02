import 'dart:convert';
import 'dart:io';

import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/defaultPreferences.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// The real server behind a proxy that can lose a request or its answer.
enum Link { up, down, losesAnswer }

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Process server;
  late HttpServer proxy;
  late String direct;
  var link = Link.up;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('cashew-recovery-');
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close();
    direct = 'http://127.0.0.1:$port';
    server = await Process.start('dart', ['bin/server.dart'],
        workingDirectory: '../server',
        environment: {
          'BIND_ADDRESS': '127.0.0.1',
          'DATA_DIR': dir.path,
          'PORT': '$port',
          'LOG_REQUESTS': 'false'
        });
    server.stderr.transform(utf8.decoder).listen(print);
    await server.stdout
        .transform(utf8.decoder)
        .firstWhere((s) => s.contains('Server listening'))
        .timeout(const Duration(seconds: 25));
    proxy = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    proxy.listen((request) async {
      Future<void> drop() async =>
          (await request.response.detachSocket(writeHeaders: false)).destroy();
      final body = await request.fold(<int>[], (a, b) => a..addAll(b));
      // No WebSocket: the household check every five seconds is enough here.
      if (link == Link.down || request.uri.path == '/sync-stream') {
        return drop();
      }
      final forward = http.Request(
          request.method, Uri.parse('$direct${request.uri}'))
        ..bodyBytes = body;
      request.headers.forEach((k, v) {
        if (k == 'authorization' || k == 'content-type')
          forward.headers[k] = v.join(',');
      });
      final answer = await http.Response.fromStream(await forward.send());
      if (link == Link.losesAnswer && request.method == 'POST') {
        link = Link.down;
        return drop();
      }
      request.response.statusCode = answer.statusCode;
      request.response.headers.set('content-type', 'application/json');
      request.response.add(answer.bodyBytes);
      await request.response.close();
    });
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    appStateSettings = getDefaultPreferences();
    expect(
        await selfHostedSetup(
            serverUrl: 'http://127.0.0.1:${proxy.port}',
            email: 'one@example.test',
            name: 'One',
            password: 'example-password'),
        ServerCallResult.ok);
    await connectLedger();
    expect(ledgerState.value, ConnectionStateLedger.ready);
  });
  tearDownAll(() async {
    await disconnectLedger();
    await proxy.close(force: true);
    server.kill();
    await server.exitCode;
    await dir.delete(recursive: true);
  });

  Transaction item(String pk, double amount) => Transaction(
      transactionPk: pk,
      name: pk,
      amount: amount,
      categoryFk: '1',
      walletFk: '0',
      dateCreated: DateTime(2026),
      income: false,
      paid: true,
      skipPaid: false);
  Future<void> save(Transaction t) async =>
      await database.createOrUpdateTransaction(t);
  Future<Json> stored() async => jsonDecode((await http.get(
          Uri.parse('$direct/ledger'),
          headers: {'authorization': 'Bearer ${selfHostedSession!.sessionToken}'}))
      .body);

  /// Somebody else's edit, past this client.
  Future<void> elsewhere(String pk, double amount) async {
    final now = await stored();
    final row = (now['tables']['transactions'] as List)
        .singleWhere((r) => r['transaction_pk'] == pk);
    final response = await http.post(Uri.parse('$direct/ledger/commands'),
        headers: {
          'authorization': 'Bearer ${selfHostedSession!.sessionToken}',
          'content-type': 'application/json'
        },
        body: jsonEncode({
          'requestId': 'elsewhere-$pk-$amount',
          'revision': now['revision'],
          'changes': [
            {
              'table': 'transactions',
              'id': pk,
              'row': {...row, 'amount': amount}
            }
          ]
        }));
    expect(response.statusCode, 200);
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 120 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(done(), true);
  }

  Future<void> untilStored(String pk, double amount) async {
    double? now;
    for (var i = 0; i < 80 && now != amount; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      now = (await database.tryGetTransactionFromPk(pk))?.amount;
    }
    expect(now, amount);
  }

  test('a lost connection keeps the household and comes back by itself',
      () async {
    await save(item('a', -1));
    final before = database;
    link = Link.down;
    await runLiveSyncCycle();
    expect(ledgerState.value, ConnectionStateLedger.offline);
    expect(ledgerKeepsScreen, true);
    await expectLater(save(item('b', -2)), throwsA(isA<WriteNotSent>()));
    link = Link.up;
    await until(() => ledgerState.value == ConnectionStateLedger.ready);
    expect(identical(database, before), true, reason: 'open screens read it');
    await save(item('b', -2));
    expect(database.serverBalances['0'], -3);
  });

  test('an answer that was lost is looked up, never guessed', () async {
    link = Link.losesAnswer;
    WriteLost? lost;
    await save(item('c', -4)).catchError((Object e) => lost = e as WriteLost,
        test: (e) => e is WriteLost);
    expect(ledgerState.value, ConnectionStateLedger.unknown);
    expect(ledgerKeepsScreen, true);
    link = Link.up;
    expect(await lost!.saved.timeout(const Duration(seconds: 15)), true);
    expect(ledgerState.value, ConnectionStateLedger.ready);
    expect((await database.tryGetTransactionFromPk('c'))?.amount, -4);

    link = Link.down;
    await save(item('d', -8)).catchError((Object e) => lost = e as WriteLost,
        test: (e) => e is WriteLost);
    link = Link.up;
    expect(await lost!.saved.timeout(const Duration(seconds: 15)), false);
    expect(await database.tryGetTransactionFromPk('d'), isNull);
    await save(item('d', -8));
    expect(database.serverBalances['0'], -15);
  });

  test('another row changed elsewhere does not get in the way', () async {
    await elsewhere('a', -10);
    await save(item('b', -20));
    expect(ledgerState.value, ConnectionStateLedger.ready);
    expect(database.serverBalances['0'], -42);
    await untilStored('a', -10);
    expect((await database.tryGetTransactionFromPk('b'))!.amount, -20);
  });

  test('the same row changed elsewhere shows both and can be saved again',
      () async {
    await elsewhere('a', -11);
    WriteConflict? conflict;
    await save(item('a', -12)).catchError(
        (Object e) => conflict = e as WriteConflict,
        test: (e) => e is WriteConflict);
    expect(conflict!.rows.single['row']['amount'], -11);
    expect(ledgerState.value, ConnectionStateLedger.ready);
    await untilStored('a', -11);
    await save(item('a', -12));
    expect((await stored())['balances']['0'], '-44.0');
  });

  test('a refused write is only refused', () async {
    await expectLater(
        database.customStatement(
            "INSERT INTO transactions(transaction_pk,name,amount,category_fk,wallet_fk,date_created,paid) VALUES('bad','',-1,'nowhere','0',1,1)"),
        throwsA(isA<WriteRefused>()));
    expect(ledgerState.value, ConnectionStateLedger.ready);
    expect(await database.tryGetTransactionFromPk('bad'), isNull);
  });

  test('a setting changed on another device is saved over', () async {
    expect(await saveOnlineSetting('homeBlocks', ['recent', 'loans']), true);
    await http.patch(Uri.parse('$direct/me/preferences'),
        headers: {
          'authorization': 'Bearer ${selfHostedSession!.sessionToken}',
          'content-type': 'application/json'
        },
        body: jsonEncode({
          'values': {
            'homeBlocks': ['recent']
          },
          'versions': {'homeBlocks': 1}
        }));
    expect(await saveOnlineSetting('homeBlocks', ['heatMap']), true);
    expect((await stored())['profile']['values']['homeBlocks'], ['heatMap']);
  });

  group('the record form', () {
    Future<Ledger> ledger() async => Ledger(
          now: DateTime.now(),
          locale: 'en',
          wallets: await database.select(database.wallets).get(),
          categories: await database.select(database.categories).get(),
          transactions: await database.select(database.transactions).get(),
        );
    Future<int> count() async =>
        ((await stored())['tables']['transactions'] as List).length;

    /// Loses the connection at [at], presses save again when told it was not
    /// saved, and expects [rows] new rows on the server either way.
    Future<void> once(RecordDraft form, Link at, int rows) async {
      final before = await count();
      link = at;
      WriteLost? lost;
      try {
        await form.save(await ledger());
      } on WriteLost catch (failure) {
        lost = failure;
      }
      link = Link.up;
      final saved =
          await lost!.saved.timeout(const Duration(seconds: 15));
      expect(saved, at == Link.losesAnswer);
      await until(() => ledgerState.value == ConnectionStateLedger.ready);
      // Pressed again even where the answer was "saved": still no copy.
      await form.save(await ledger());
      expect(await count(), before + rows);
    }

    RecordDraft form(RecordKind kind) => RecordDraft(
        kind: kind, walletPk: '0', toWalletPk: 'w2', date: DateTime.now())
      ..categoryPk = kind == RecordKind.transfer ? null : '1'
      ..input = const CalculatorInput('7');

    for (final at in [Link.losesAnswer, Link.down]) {
      test('never saves twice: ${at.name}', () async {
        final first = (await database.select(database.wallets).get()).first;
        await database.createOrUpdateWallet(
            first.copyWith(walletPk: 'w2', name: 'Second'));
        await once(form(RecordKind.expense), at, 1);
        await once(form(RecordKind.transfer), at, 2);
        await once(
            form(RecordKind.expense)
              ..setType(TransactionSpecialType.repetitive),
            at,
            2);
      });
    }
  });
}

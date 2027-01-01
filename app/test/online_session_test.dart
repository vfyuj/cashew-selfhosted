import 'package:cashew_selfhosted/struct/ledgerBackup.dart';
import 'dart:typed_data';
import 'package:cashew_selfhosted/pages/activityPage.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
// Run against a fresh disposable server only. The test creates its first account.
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/defaultPreferences.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/widgets/watchAllWallets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:io';
import 'legacy_backup_fixture.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  test('real server and Drift agree across reconnects and account changes',
      () async {
    final dir = await Directory.systemTemp.createTemp('cashew-test-');
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = probe.port;
    await probe.close();
    final process = await Process.start('dart', ['bin/server.dart'],
        workingDirectory: '../server',
        environment: {
          'BIND_ADDRESS': '127.0.0.1',
          'DATA_DIR': dir.path,
          'PORT': '$port',
          'LOG_REQUESTS': 'false'
        });
    process.stderr.transform(utf8.decoder).listen(print);
    addTearDown(() async {
      await disconnectLedger();
      process.kill();
      await process.exitCode;
      await dir.delete(recursive: true);
    });
    await process.stdout
        .transform(utf8.decoder)
        .firstWhere((s) => s.contains('Server listening'))
        .timeout(const Duration(seconds: 25));
    final url = 'http://127.0.0.1:$port';
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    appStateSettings = await getDefaultPreferences();
    expect(appStateSettings['autoBackups'], true);
    expect(appStateSettings['autoBackupsFrequency'], 1);
    expect(LedgerBackups.defaultFrequencyDays, 1);
    expect(
        await selfHostedSetup(
            serverUrl: url,
            email: 'one@example.test',
            name: 'One',
            password: 'example-password'),
        ServerCallResult.ok);
    await connectLedger();
    expect(ledgerState.value, ConnectionStateLedger.ready);
    final first = selfHostedSession!;
    final firstAdminId = cachedServerProfile!.id;
    final wallets = await database.getAllWallets();
    expect(wallets.single.walletPk, '0');
    final categories = await database.getAllCategories();
    expect(categories, isNotEmpty);
    final expense = Transaction(
        transactionPk: 'item',
        name: 'Item',
        amount: -22.15,
        note: '',
        categoryFk: categories.first.categoryPk,
        walletFk: '0',
        dateCreated: DateTime(2026),
        income: false,
        paid: true,
        skipPaid: false);
    // The server also wakes the device that wrote. That must not redraw the
    // whole app on top of the closing form. Give the socket time to connect.
    await Future<void>.delayed(const Duration(seconds: 1));
    int rebuilds = 0;
    final rebuilt = selectedWalletPkController.stream.listen((_) => rebuilds++);
    for (int i = 0; i < 5; i++) {
      await database.createOrUpdateTransaction(
          expense.copyWith(transactionPk: 'own-$i', amount: -1));
      expect(
          await updateSettings('customPeriodPastDaysPieChart', 10 + i,
              updateGlobalState: false),
          true);
    }
    await database.deleteTransactions([for (int i = 0; i < 5; i++) 'own-$i']);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(rebuilds, 0);
    await rebuilt.cancel();
    await database.createOrUpdateTransaction(expense);
    expect(database.serverBalances['0'], -22.15);
    final personal = {
      'username': 'My budget',
      'theme': 'dark',
      'locale': 'ru',
      'accentSystemColor': false,
      'accentColor': '0xff112233',
      'selectedPeriodCycleTypeNetWorth': 2,
      'customPeriodPastDaysNetWorth': 14,
      'walletFilter3': ['0'],
      'hiddenWalletPks': ['0'],
      'showWalletListFullScreen': true,
      'homePageOrder':
          (appStateSettings['homePageOrder'] as List).reversed.toList(),
      'homePageOrderFullScreen': appStateSettings['homePageOrderFullScreen'],
    };
    for (final e in personal.entries) {
      expect(
          await updateSettings(e.key, e.value, updateGlobalState: false), true,
          reason: e.key);
    }
    await connectLedger();
    expect(ledgerState.value, ConnectionStateLedger.ready);
    expect((await database.tryGetTransactionFromPk('item'))!.amount, -22.15);
    for (final e in personal.entries) {
      expect(appStateSettings[e.key], e.value);
    }
    final backups = LedgerBackups();
    final manual = await backups.create();
    final portable = Uint8List.fromList(await backups.server.getFile(manual));
    expect(String.fromCharCodes(portable.take(15)), 'SQLite format 3');
    final exported = await readBackup(portable);
    expect(exported['transactions'].single['amount'], -22.15);
    await expectLater(readBackup(Uint8List(12)), throwsFormatException);
    expect((await backups.server.listFiles()).single.name, manual);
    await expectLater(
        backups.server.getFile('missing.sqlite'), throwsA(anything));
    final login = await http.post(Uri.parse('$url/auth/login'),
        headers: {'content-type': 'application/json'},
        body: jsonEncode(
            {'email': 'one@example.test', 'password': 'example-password'}));
    final token = jsonDecode(login.body)['sessionToken'];
    final update = await http.patch(Uri.parse('$url/me/preferences'),
        headers: {
          'authorization': 'Bearer $token',
          'content-type': 'application/json'
        },
        body: jsonEncode({
          'values': {'showPieChart': false},
          'versions': {'showPieChart': 0}
        }));
    expect(update.statusCode, 200);
    for (int i = 0; i < 80 && appStateSettings['showPieChart'] != false; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(appStateSettings['showPieChart'], false);
    final added = await http.post(Uri.parse('$url/admin/users'),
        headers: {
          'authorization': 'Bearer ${first.sessionToken}',
          'content-type': 'application/json'
        },
        body: jsonEncode({
          'name': 'Two',
          'email': 'two@example.test',
          'shareHousehold': true
        }));
    expect(added.statusCode, 201);
    final addedUser = ServerUser.fromJson(
        jsonDecode(added.body)['user'] as Map<String, dynamic>);
    expect(
        await selfHostedSetUserAdmin(addedUser.id, true), ServerCallResult.ok);
    expect(
        (await selfHostedListUsers())!
            .singleWhere((user) => user.id == addedUser.id)
            .isAdmin,
        true);
    expect(
        await selfHostedSetUserAdmin(addedUser.id, false), ServerCallResult.ok);
    expect(
        (await selfHostedListUsers())!
            .singleWhere((user) => user.id == addedUser.id)
            .isAdmin,
        false);
    expect(await selfHostedSetUserAdmin(firstAdminId, false),
        ServerCallResult.conflict);
    final password = jsonDecode(added.body)['temporaryPassword'];
    await disconnectLedger();
    expect(
        await selfHostedLogin(
            serverUrl: url, email: 'two@example.test', password: password),
        true);
    await connectLedger();
    expect(ledgerState.value, ConnectionStateLedger.ready);
    expect(await LedgerBackups().server.listFiles(), isEmpty);
    expect(LedgerBackups().canRestore, isFalse);
    await expectLater(LedgerBackups().preview(portable), throwsStateError);
    expect(appStateSettings['theme'], 'system');
    expect(appStateSettings['showPieChart'], true);
    expect((await database.tryGetTransactionFromPk('item'))!.amount, -22.15);
    expect(appStateSettings['hiddenWalletPks'], isEmpty);
    expect(appStateSettings['locale'], 'System');
    expect(appStateSettings['username'], 'Two');
    // A different member edits the shared row while this client is running.
    final headers = {
      'authorization': 'Bearer ${first.sessionToken}',
      'content-type': 'application/json'
    };
    final snapshot = jsonDecode(
        (await http.get(Uri.parse('$url/ledger'), headers: headers)).body);
    final row = snapshot['tables']['transactions'].single;
    row['amount'] = -23.5;
    final response = await http.post(Uri.parse('$url/ledger/commands'),
        headers: headers,
        body: jsonEncode({
          'requestId': 'external',
          'revision': snapshot['revision'],
          'changes': [
            {'table': 'transactions', 'id': 'item', 'row': row}
          ]
        }));
    expect(response.statusCode, 200);
    for (int i = 0; i < 80 && database.serverBalances['0'] != -23.5; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(database.serverBalances['0'], -23.5);
    expect((await database.tryGetTransactionFromPk('item'))!.amount, -23.5);
    await database.deleteTransaction('item');
    await disconnectLedger();
    selfHostedSession = first;
    await sharedPreferences.setString(
        'ledgerPending:$url:${first.email}', 'external');
    await connectLedger();
    expect(appStateSettings['username'], 'My budget');
    expect(await database.tryGetTransactionFromPk('item'), isNull);
    expect(getTransactionFromRecentlyDeleted('item')?.amount, -23.5);
    expect(recoveredCommand.value, true);
    expect(database.serverBalances['0'], 0);
    final adminBackups = LedgerBackups();
    final preview = await adminBackups.preview(portable);
    expect(preview.changes.single['id'], 'item');
    final stale = await adminBackups.preview(portable);
    await preview.apply();
    expect(ledgerState.value, ConnectionStateLedger.ready);
    await expectLater(
        stale.apply(),
        throwsA(isA<StateError>()
            .having((e) => e.message, 'message', 'ledger-conflict')));
    expect(appStateSettings['showPieChart'], false);
    expect(database.serverBalances['0'], -22.15);
    expect((await adminBackups.server.listFiles()).length, 2);
    expect((await adminBackups.preview(portable)).changes, isEmpty);
    await adminBackups.server.deleteFile(manual);
    expect((await adminBackups.server.listFiles()).single.name,
        contains('safety'));
    final legacyConfigKey = '${adminBackups.scope}.webdav';
    await sharedPreferences.setString(legacyConfigKey, '{"password":"dummy"}');
    expect(sharedPreferences.containsKey(adminBackups.autoKey), false);
    expect(adminBackups.autoDays, LedgerBackups.defaultFrequencyDays);
    await sharedPreferences.remove(adminBackups.lastKey);
    await adminBackups.autoBackupIfDue();
    expect(sharedPreferences.containsKey(legacyConfigKey), false);
    expect(await adminBackups.server.listFiles(), hasLength(2));
    await adminBackups.autoBackupIfDue();
    var files = await adminBackups.server.listFiles();
    expect(files.where((file) => file.name.contains('-auto-')), hasLength(1));
    await sharedPreferences.setInt(adminBackups.autoKey, 0);
    await sharedPreferences.remove(adminBackups.lastKey);
    await adminBackups.autoBackupIfDue();
    files = await adminBackups.server.listFiles();
    expect(files.where((file) => file.name.contains('-auto-')), hasLength(1));
    // Restore the old device format, including links that weren't enforced
    // by the offline client. A rejected command must not lock out the user.
    final beforeRestore = await fetchBackupSnapshot();
    final invalid = Json.from(beforeRestore['tables']['transactions'].single)
      ..['objective_fk'] = 'deleted';
    await expectLater(
        publishBackupRestore(first, beforeRestore['revision'], [
          {'table': 'transactions', 'id': 'item', 'row': invalid}
        ]),
        throwsA(isA<RestoreRejected>().having(
            (e) => e.code, 'code', 'missing_transactions_objective_fk')));
    expect(ledgerState.value, ConnectionStateLedger.ready);
    expect(
        (await fetchBackupSnapshot())['revision'], beforeRestore['revision']);
    expect(sharedPreferences.containsKey('ledgerPending:$url:${first.email}'),
        false);
    final legacy = await legacyBackup(48, customize: (db) async {
      await db.customStatement(
          "UPDATE transactions SET objective_fk='deleted', sub_category_fk='gone', category_fk='removed'");
      await db.customStatement("UPDATE category_envelopes SET wallet_fk='old'");
    });
    final repaired = await adminBackups.preview(legacy,
        chooseWallet: (wallets, count) async => 'cash');
    expect(repaired.repairs.clearedLinks, 2);
    expect(repaired.repairs.recoveredCategories, 1);
    expect(repaired.repairs.reassignedWallets, 1);
    await repaired.apply();
    expect(ledgerState.value, ConnectionStateLedger.ready);
    expect(database.serverBalances['cash'], -22.15);
    expect((await database.tryGetTransactionFromPk('item'))!.categoryFk,
        'removed');
    expect((await database.getAllCategoryEnvelopes()).single.walletFk, 'cash');
    for (final version in [46, 47, 48]) {
      final original = await legacyBackup(version);
      final restore = await adminBackups.preview(original);
      await restore.apply();
      expect(ledgerState.value, ConnectionStateLedger.ready);
      expect((await adminBackups.preview(original)).changes, isEmpty);
      expect(database.serverBalances['cash'], -22.15);
      expect(appStateSettings['locale'], 'ru');
    }
    await database.deleteTransaction('item');
    process.kill();
    await process.exitCode;
    await expectLater(
        database.createOrUpdateTransaction(expense)!, throwsA(anything));
    expect(ledgerState.value,
        anyOf(ConnectionStateLedger.unknown, ConnectionStateLedger.offline));
    expect(await database.tryGetTransactionFromPk('item'), isNull);
    for (final e in personal.entries) {
      expect(appStateSettings[e.key], e.value);
    }
  }, timeout: const Timeout(Duration(seconds: 60)));
}

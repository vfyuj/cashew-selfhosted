import 'dart:typed_data';

import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerBackup.dart';
import 'package:flutter_test/flutter_test.dart';

import 'legacy_backup_fixture.dart';

void main() {
  setUp(() {
    database = FinanceDatabase(memoryExecutor());
    addTearDown(database.close);
  });
  for (final version in [46, 47, 48, 49]) {
    test('Read legacy SQLite v$version without changing the source', () async {
      final image = await legacyBackup(version);
      final before = Uint8List.fromList(image);
      final rows = await readBackup(image);
      expect(image, before);
      expect(rows['wallets'], hasLength(2));
      expect(rows['transactions'].single['amount'], -22.15);
      expect(rows['transactions'].single['name'], 'Обед');
      expect(rows.containsKey('app_settings'), false);
      if (version == 46) {
        expect(rows['category_envelopes'], isEmpty);
      } else {
        expect(rows['category_envelopes'].single['wallet_fk'],
            version == 47 ? 'cash' : '0');
      }
    });
  }
  test('a v48 backup from before archiving still restores', () async {
    final bytes = await legacyBackup(48,
        customize: ['DROP TABLE archived_categories']);
    final rows = await readBackup(bytes);
    expect(rows['archived_categories'] ?? const [], isEmpty);
    expect(rows['transactions'], hasLength(1));
  });
  const file = '2026-10-04-112233-receipt.jpg';
  const note =
      "UPDATE transactions SET note='with Ann' || char(10) || 'http://h/attachments/$file'";
  test('an older file brings its notes as titles and attachments', () async {
    final rows = await readBackup(await legacyBackup(48,
        customize: [note]));
    expect(rows['transactions'].single['name'], 'Обед — with Ann');
    expect(rows['transactions'].single.containsKey('note'), false);
    expect(rows['attachments'].single['file'], file);
    expect(rows['attachments'].single['transaction_fk'], 'item');
  });
  test('a file in the new format is taken as it is', () async {
    final rows = await readBackup(await legacyBackup(49));
    expect(rows['transactions'].single['name'], 'Обед');
    expect(rows['attachments'], isEmpty);
  });
  test('a plan for a category nothing uses is skipped and counted', () async {
    final rows = await readBackup(await legacyBackup(48,
        customize: [
            "INSERT INTO category_envelopes(envelope_pk,category_fk,period_start,amount) VALUES ('gone:2026-10','gone',1790812800,40)"]));
    final repairs = BackupRepairs();
    expect(await repairs.prepare(rows, 'Deleted', null), true);
    expect(repairs.orphanPlans, 1);
    expect(repairs.recoveredCategories, 0);
    expect(rows['category_envelopes'].single['category_fk'], 'food');
  });
  test('Ambiguous v47 wallet requires a choice and cancellation is safe',
      () async {
    final bytes = await legacyBackup(47,
        customize: ['DELETE FROM app_settings']);
    final rows = await readBackup(bytes);
    final repairs = BackupRepairs();
    expect(await repairs.prepare(rows, 'Deleted', (_, count) async => null),
        false);
    expect(rows['category_envelopes'].single['wallet_fk'], '');
    expect(await repairs.prepare(rows, 'Deleted', (_, count) async => 'cash'),
        true);
    expect(rows['category_envelopes'].single['wallet_fk'], 'cash');
    expect(repairs.reassignedWallets, 1);
  });
  test('budgets stay behind, are counted and take nothing with them', () async {
    final rows = await readBackup(await legacyBackup(48, customize: [
      for (final (i, name) in ['Trip', 'Year'].indexed)
        '''INSERT INTO budgets(budget_pk,name,amount,start_date,end_date,
          period_length,date_created,"order")
          VALUES ('b$i','$name',100,100,200,1,100,$i)''',
      "INSERT INTO category_budget_limits(category_limit_pk,category_fk,budget_fk,amount) VALUES ('limit','food','b0',10)",
      "UPDATE transactions SET shared_reference_budget_pk='b0'",
    ]));
    final repairs = BackupRepairs();
    expect(await repairs.prepare(rows, 'Deleted', null), true);
    expect(repairs.budgets, 2);
    expect(rows.keys, ledgerTables.keys);
    expect(rows['transactions'].single['amount'], -22.15);
    expect(rows['category_envelopes'].single['amount'], 250);
  });
  test('every row read has exactly the fields of this version', () async {
    for (final version in [46, 48]) {
      final rows = await readBackup(await legacyBackup(version));
      for (final table in ledgerTables.keys) {
        final fields = database.allTables
            .firstWhere((t) => t.actualTableName == table)
            .$columns
            .map((c) => c.$name)
            .toSet();
        for (final row in rows[table]) {
          expect((row as Map).keys.toSet(), fields, reason: table);
        }
      }
    }
  });
  test('Reject an incomplete image or a newer unsupported schema', () async {
    final bytes = await legacyBackup(48,
        customize: ['DROP TABLE transactions']);
    await expectLater(readBackup(bytes), throwsFormatException);
    final newer = await legacyBackup(48);
    ByteData.sublistView(newer).setUint32(60, 50);
    await expectLater(readBackup(newer), throwsFormatException);
  });
}

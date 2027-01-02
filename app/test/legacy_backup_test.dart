import 'dart:typed_data';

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
        customize: (db) => db.customStatement('DROP TABLE archived_categories'));
    final rows = await readBackup(bytes);
    expect(rows['archived_categories'] ?? const [], isEmpty);
    expect(rows['transactions'], hasLength(1));
  });
  const file = '2026-10-04-112233-receipt.jpg';
  const note =
      "UPDATE transactions SET note='with Ann' || char(10) || 'http://h/attachments/$file'";
  test('an older file brings its notes as titles and attachments', () async {
    final rows = await readBackup(await legacyBackup(48,
        customize: (db) => db.customStatement(note)));
    expect(rows['transactions'].single['name'], 'Обед — with Ann');
    expect(rows['transactions'].single['note'], '');
    expect(rows['attachments'].single['file'], file);
    expect(rows['attachments'].single['transaction_fk'], 'item');
  });
  test('a file in the new format is taken as it is', () async {
    final rows = await readBackup(await legacyBackup(49,
        customize: (db) => db.customStatement(note)));
    expect(rows['transactions'].single['name'], 'Обед');
    expect(rows['attachments'], isEmpty);
  });
  test('a plan for a category nothing uses is skipped and counted', () async {
    final rows = await readBackup(await legacyBackup(48,
        customize: (db) => db.customStatement(
            "INSERT INTO category_envelopes(envelope_pk,category_fk,period_start,amount) VALUES ('gone:2026-10','gone',1790812800,40)")));
    final repairs = BackupRepairs();
    expect(await repairs.prepare(rows, 'Deleted', null), true);
    expect(repairs.orphanPlans, 1);
    expect(repairs.recoveredCategories, 0);
    expect(rows['category_envelopes'].single['category_fk'], 'food');
  });
  test('Ambiguous v47 wallet requires a choice and cancellation is safe',
      () async {
    final bytes = await legacyBackup(47,
        customize: (db) => db.customStatement('DELETE FROM app_settings'));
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
  test('A lost budget is reported and never removes a transaction', () async {
    final bytes = await legacyBackup(48, customize: (db) async {
      await db.customStatement(
          "INSERT INTO category_budget_limits(category_limit_pk,category_fk,budget_fk,amount) VALUES ('limit','food','gone',10)");
    });
    final rows = await readBackup(bytes);
    final repairs = BackupRepairs();
    expect(await repairs.prepare(rows, 'Deleted', null), true);
    expect(repairs.orphanLimits, 1);
    expect(rows['category_budget_limits'], isEmpty);
    expect(rows['transactions'].single['amount'], -22.15);
    expect(rows['category_envelopes'].single['amount'], 250);
  });
  test('Reject an incomplete image or a newer unsupported schema', () async {
    final bytes = await legacyBackup(48,
        customize: (db) => db.customStatement('DROP TABLE transactions'));
    await expectLater(readBackup(bytes), throwsFormatException);
    final newer = await legacyBackup(48);
    ByteData.sublistView(newer).setUint32(60, 50);
    await expectLater(readBackup(newer), throwsFormatException);
  });
}

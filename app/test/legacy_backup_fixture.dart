import 'dart:io';

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:drift/drift.dart';

/// A file as an earlier version exported it, made without the current exporter.
/// A v49 file is made the current way.
Future<Uint8List> legacyBackup(int version,
        {List<String> customize = const []}) =>
    portableDatabase(null, (executor) async {
      await executor.ensureOpen(_OldFile(version));
      for (final statement in [
        if (version == 49)
          ...await currentFormat()
        else
          ...File('test/fixtures/file_v48.ddl')
              .readAsLinesSync()
              .where((l) => l.startsWith('CREATE')),
        // What v47 and v48 added.
        if (version < 48) ...[
          'DROP TABLE archived_categories',
          'ALTER TABLE category_envelopes DROP COLUMN wallet_fk',
        ],
        if (version < 47) 'DROP TABLE category_envelopes',
        '''INSERT INTO wallets(wallet_pk,name,date_created,"order",currency)
          VALUES ('0','Основной',100,0,'eur'),('cash','Наличные',100,1,'rub')''',
        '''INSERT INTO app_settings(settings_pk,settings_j_s_o_n,date_updated)
          VALUES(0,'{"selectedWalletPk":"cash","locale":"de"}',100)''',
        '''INSERT INTO categories(category_pk,name,date_created,"order")
          VALUES ('food','Продукты',100,0)''',
        if (version < 49)
          '''INSERT INTO transactions(transaction_pk,name,amount,note,category_fk,wallet_fk,date_created,paid)
            VALUES ('item','Обед',-22.15,'','food','cash',100,1)'''
        else
          '''INSERT INTO transactions(transaction_pk,name,amount,category_fk,wallet_fk,date_created,paid)
            VALUES ('item','Обед',-22.15,'food','cash',100,1)''',
        if (version > 46)
          '''INSERT INTO category_envelopes(envelope_pk,category_fk,period_start,amount)
            VALUES ('food:2026-10','food',1790812800,250)''',
        ...customize,
      ]) {
        await executor.runCustom(statement, []);
      }
      await executor.close();
    });

/// Only stamps the version; the tables come from the statements.
class _OldFile implements QueryExecutorUser {
  _OldFile(this.schemaVersion);
  @override
  final int schemaVersion;
  @override
  Future<void> beforeOpen(
      QueryExecutor executor, OpeningDetails details) async {}
}

/// The tables of this version, as it creates them.
Future<List<String>> currentFormat() async {
  final db = FinanceDatabase(memoryExecutor());
  try {
    return [
      for (final row in await db
          .customSelect("SELECT sql FROM sqlite_master WHERE type='table' "
              "AND name NOT LIKE 'sqlite_%'")
          .get())
        row.read<String>('sql')
    ];
  } finally {
    await db.close();
  }
}

import 'package:cashew_selfhosted/database/tables.dart' show portableDatabase;
import 'package:drift/drift.dart';

import 'generated_migrations/schema_v46.dart';
import 'generated_migrations/schema_v47.dart';
import 'generated_migrations/schema_v48.dart';
import 'generated_migrations/schema_v49.dart';

/// Construct a previous installation's SQLite file without the online exporter.
Future<Uint8List> legacyBackup(int version,
    {Future<void> Function(GeneratedDatabase)? customize}) {
  return portableDatabase(null, (executor) async {
    final GeneratedDatabase db = switch (version) {
      46 => DatabaseAtV46(executor),
      47 => DatabaseAtV47(executor),
      48 => DatabaseAtV48(executor),
      49 => DatabaseAtV49(executor),
      _ => throw ArgumentError.value(version),
    };
    try {
      await db.customStatement('''
        INSERT INTO wallets(wallet_pk,name,date_created,"order",currency)
        VALUES ('0','Основной',100,0,'eur'),('cash','Наличные',100,1,'rub')''');
      await db.customStatement('''
        INSERT INTO app_settings(settings_pk,settings_j_s_o_n,date_updated)
        VALUES(0,'{"selectedWalletPk":"cash","locale":"de"}',100)''');
      await db.customStatement('''
        INSERT INTO categories(category_pk,name,date_created,"order")
        VALUES ('food','Продукты',100,0)''');
      await db.customStatement('''
        INSERT INTO transactions(transaction_pk,name,amount,note,category_fk,wallet_fk,date_created,paid)
        VALUES ('item','Обед',-22.15,'','food','cash',100,1)''');
      if (version >= 47) {
        await db.customStatement('''
          INSERT INTO category_envelopes(envelope_pk,category_fk,period_start,amount)
          VALUES ('food:2026-10','food',1790812800,250)''');
      }
      await customize?.call(db);
    } finally {
      await db.close();
    }
  });
}

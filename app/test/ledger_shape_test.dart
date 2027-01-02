import 'dart:io';

import 'package:cashew_selfhosted/database/onlineProjection.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app and the server each list the tables of a household. A field known to
/// one of them only would be lost or refused, so the two are compared here.
void main() {
  test('the app and the server have the same tables and fields', () {
    database = FinanceDatabase(memoryExecutor());
    addTearDown(database.close);
    final schema =
        File('../server/lib/src/ledger/schema.dart').readAsStringSync();
    final server = <String, Set<String>>{};
    for (final table in RegExp(r"^  '(\w+)': \{(.*?)^  \}",
            multiLine: true, dotAll: true)
        .allMatches(schema)) {
      server[table[1]!] = {
        for (final field in RegExp(r"'(\w+)':").allMatches(table[2]!)) field[1]!
      };
    }
    expect(server, {
      for (final name in ledgerTables.keys)
        name: {
          for (final column in database.allTables
              .firstWhere((t) => t.actualTableName == name)
              .$columns)
            column.$name
        }
    });
  });
}

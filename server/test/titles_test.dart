import 'dart:convert';
import 'dart:io';

import 'package:server/src/ledger/titles.dart';
import 'package:test/test.dart';

void main() {
  final examples =
      jsonDecode(File('test/fixtures/titles.json').readAsStringSync());
  for (final example in examples['cases']) {
    test(example['case'], () {
      final row = Map<String, dynamic>.from(example['row']);
      final wallets = List<String>.from(examples['wallets']);
      final files = convertTitles([row], wallets);
      expect(row, {...example['row'], 'name': example['name']}..remove('note'));
      expect([for (final f in files) f['file']], example['files']);
      for (final file in files) {
        expect(file['transaction_fk'], row['transaction_pk']);
        expect(file['date_created'], row['date_created']);
      }
      expect(convertTitles([row], wallets), isEmpty);
      expect(row['name'], example['name'], reason: 'a second run');
    });
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:cashew_selfhosted/database/titles.dart';
import 'package:flutter_test/flutter_test.dart';

/// The same examples the server is checked against.
void main() {
  test('the server converts with the same code', () {
    expect(File('lib/database/titles.dart').readAsStringSync(),
        File('../server/lib/src/ledger/titles.dart').readAsStringSync());
  });

  test('every shared example', () {
    final examples = jsonDecode(
        File('../server/test/fixtures/titles.json').readAsStringSync());
    for (final example in examples['cases']) {
      final row = Map<String, dynamic>.from(example['row']);
      final files =
          convertTitles([row], List<String>.from(examples['wallets']));
      expect(row, {...example['row'], 'name': example['name']}..remove('note'),
          reason: example['case']);
      expect([for (final f in files) f['file']], example['files'],
          reason: example['case']);
    }
  });
}

import 'dart:io';
import 'package:test/test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:server/src/ledger/archive.dart';
import 'package:server/src/ledger/store.dart';
import 'test_api.dart';

void main() {
  test('standalone archive, restore and journal recovery', () async {
    final api = TestApi.create();
    addTearDown(api.dispose);
    await api.setupAdmin();
    final ledger = Ledger(api.db, 1);
    final wallet = {
      'table': 'wallets',
      'id': '0',
      'row': {
        'wallet_pk': '0',
        'name': 'Cash',
        'order': 0,
        'decimals': 2,
        'date_created': 1
      }
    };
    ledger.commit(1, {
      'requestId': 'init',
      'revision': 0,
      'changes': [wallet]
    });
    final temp = Directory.systemTemp.createTempSync('archive-test-');
    addTearDown(() => temp.deleteSync(recursive: true));
    final archive = '${temp.path}/snapshot';
    final destination = '${temp.path}/restored';
    final path = 'attachments/1/photo.jpg';
    File('${api.dataDir.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync('photo');
    createArchive(api.db, api.dataDir.path, archive);
    restoreArchive(archive, destination);
    expect(File('$destination/$path').readAsStringSync(), 'photo');
    expect(() => restoreArchive(archive, destination), throwsStateError);
    final db = sqlite3.open('$destination/db.sqlite');
    addTearDown(db.dispose);
    final changes = [
      for (final v in [0.1, 0.2])
        {
          'table': 'transactions',
          'id': '$v',
          'row': {
            'transaction_pk': '$v',
            'wallet_fk': '0',
            'category_fk': '0',
            'income': 1,
            'name': '',
            'note': '',
            'amount': v,
            'date_created': 1,
            'paid': 1,
            'skip_paid': 0
          }
        }
    ];
    ledger.commit(
        1, {'revision': 1, 'requestId': 'expenses', 'changes': changes});
    replayLedger(api.db, db, 1);
    replayLedger(api.db, db, 1);
    expect(Ledger(db, 1).balances()['0'], '0.3');
    expect(ledger.snapshot(), Ledger(db, 1).snapshot());
    File('$archive/$path').writeAsStringSync('bad');
    expect(() => restoreArchive(archive, '${temp.path}/bad'), throwsStateError);
  });
}

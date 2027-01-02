import 'package:server/src/ledger/migration.dart';
import 'package:server/src/ledger/schema.dart';
import 'package:server/src/ledger/store.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'test_api.dart';

void main() {
  late TestApi api;
  late String token;
  final category = {
    'table': 'categories',
    'id': 'food',
    'row': {
      'category_pk': 'food',
      'name': 'Food',
      'date_created': 1,
      'order': 0,
      'income': 0,
    }
  };
  final wallet = {
    'table': 'wallets',
    'id': '0',
    'row': {
      'wallet_pk': '0',
      'name': 'Cash',
      'order': 0,
      'decimals': 2,
      'date_created': 1,
    }
  };
  final archive = {
    'table': 'archived_categories',
    'id': 'food',
    'row': {'category_pk': 'food', 'archived_from': 100}
  };
  Future<int> write(int revision, String id, List changes) async =>
      (await api.send('POST', '/ledger/commands', token: token, body: {
        'requestId': id,
        'revision': revision,
        'changes': changes
      }))
          .statusCode;
  Future<List> archived() async =>
      (await api.json(await api.send('GET', '/ledger', token: token)))['tables']
          ['archived_categories'];
  setUp(() async {
    api = TestApi.create();
    token = await api.setupAdmin();
  });
  tearDown(() => api.dispose());

  test('a category is archived and restored by commands', () async {
    expect(await write(0, 'create', [wallet, category]), 200);
    expect(await write(1, 'archive', [archive]), 200);
    expect((await archived()).single['archived_from'], 100);
    expect(
        await write(2, 'restore', [
          {'table': 'archived_categories', 'id': 'food', 'delete': true}
        ]),
        200);
    expect(await archived(), isEmpty);
  });

  test('a client unaware of archiving can still delete the category', () async {
    expect(await write(0, 'create', [wallet, category, archive]), 200);
    expect(
        await write(1, 'delete', [
          {'table': 'categories', 'id': 'food', 'delete': true}
        ]),
        200);
    expect(await archived(), isEmpty);
  });

  test('an export from before archiving is still accepted', () {
    final source = sqlite3.openInMemory();
    addTearDown(source.dispose);
    source.execute('PRAGMA user_version=48');
    for (final entry in columns.entries) {
      if (optionalExportTables.contains(entry.key)) continue;
      final fields = entry.value.keys.map((n) => '"$n"').join(',');
      source.execute('CREATE TABLE ${entry.key} ($fields)');
    }
    source.execute('CREATE TABLE app_settings(settings_pk, settings_j_s_o_n)');
    source.execute('CREATE TABLE delete_logs(type,entry_pk)');
    ImportReview(Ledger(api.db, 1)).addExport(source, 1);
  });
}

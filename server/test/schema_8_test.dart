import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:server/src/database.dart';
import 'package:server/src/ledger/archive.dart';
import 'package:server/src/ledger/preferences.dart';
import 'package:server/src/ledger/schedule.dart';
import 'package:server/src/ledger/schema.dart';
import 'package:server/src/ledger/store.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'test_api.dart';

const file = '2026-10-04-112233-receipt.jpg';
const link = 'https://home.example/attachments/$file';

Json wallet(String id, String name) => {
      'wallet_pk': id,
      'name': name,
      'order': 0,
      'decimals': 2,
      'date_created': 1
    };
Json category(String id) =>
    {'category_pk': id, 'name': id, 'date_created': 1, 'order': 0, 'income': 0};
Json item(String id, num amount, [Json more = const {}]) => {
      'transaction_pk': id,
      'name': id,
      'amount': amount,
      'category_fk': 'food',
      'wallet_fk': 'cash',
      'date_created': 100,
      'income': amount > 0 ? 1 : 0,
      'paid': 1,
      'skip_paid': 0,
      ...more
    };

Json change(String table, Json row) =>
    {'table': table, 'id': row[columns[table]!.keys.first], 'row': row};
Json command(String id, int revision, List<Json> changes) =>
    {'requestId': id, 'revision': revision, 'changes': changes};

/// A 2.4 household: notes with links, a transfer, a loan, a plan, a deleted
/// transaction, and what version 8 no longer has.
Database schema7(String path) {
  final db = sqlite3.open(path)
    ..execute(File('test/fixtures/schema_7.ddl').readAsStringSync())
    ..execute('PRAGMA foreign_keys=ON');
  db.execute(
      "INSERT INTO users(email,password_hash,created_at) VALUES('a@example.test','x',1)");
  db.execute("INSERT INTO datasets(id,name,created_at) VALUES(1,'',1)");
  db.execute("INSERT INTO ledger(dataset_id,revision) VALUES(1,2)");
  db.execute(
      "INSERT INTO ledger_journal VALUES(1,1,1,'seed','{}',1),(1,2,1,'delete','{}',1)");
  void put(String table, Json row) => db.execute(
      'INSERT INTO finance_$table(dataset_id,${row.keys.map((k) => '"$k"').join(',')}) '
      'VALUES(1${',?' * row.length})',
      row.values.toList());
  void add(String id, num amount, [Json more = const {}]) =>
      put('transactions', item(id, amount, {'note': '', ...more}));
  put('wallets', wallet('cash', 'Cash'));
  put('wallets', {
    ...wallet('bank', 'Bank'),
    'currency': 'usd',
    'home_page_widget_display': '[0,1]'
  });
  put('categories', category('food'));
  put('objectives', {
    'objective_pk': 'loan',
    'type': 1,
    'name': 'Loan',
    'amount': 0,
    'order': 0,
    'date_created': 1,
    'income': 1,
    'pinned': 0,
    'archived': 0,
    'wallet_fk': 'cash'
  });
  put('category_envelopes', {
    'envelope_pk': 'food:2026-10',
    'category_fk': 'food',
    'period_start': 1,
    'amount': 250,
    'wallet_fk': 'cash'
  });
  put('associated_titles', {
    'associated_title_pk': 'hint',
    'category_fk': 'food',
    'title': 'apple',
    'date_created': 1,
    'order': 0,
    'is_exact_match': 0
  });
  add('lunch', -22.15, {'note': 'with Ann\n$link', 'method_added': 2});
  add('lent', -40, {'objective_loan_fk': 'loan'});
  add('in', 0.1, {
    'name': 'Cash Transfer In',
    'note': 'Transferred Balance\nBank → Cash',
    'category_fk': '0'
  });
  add('out', -0.1, {
    'name': 'Bank Transfer Out',
    'note': 'Transferred Balance\nBank → Cash',
    'category_fk': '0',
    'wallet_fk': 'bank',
    'paired_transaction_fk': 'in'
  });
  db.execute('INSERT INTO removed_transactions VALUES(1,?,5,?)', [
    'gone',
    jsonEncode(
        item('gone', -3, {'note': 'by mistake\n$link', 'shared_key': null}))
  ]);
  db.execute(
      "INSERT INTO preferences VALUES(1,1,'locale','\"ru\"',1),(1,1,'materialYou','true',1)");
  return db;
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('schema-8-'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('upgrading changes titles and nothing that counts', () {
    final old = schema7(p.join(dir.path, 'db.sqlite'));
    final balances = Ledger(old, 1).balances();
    const counted = ['transactions', 'objectives', 'category_envelopes'];
    final before = {for (final t in counted) t: Ledger(old, 1).rows(t)};
    old.dispose();

    final db = openDatabase(dir.path);
    addTearDown(db.dispose);
    final ledger = Ledger(db, 1);
    expect(ledger.revision, 3, reason: 'clients must take the new data');
    expect(ledger.balances(), balances);
    for (final table in ['objectives', 'category_envelopes']) {
      expect(ledger.rows(table), before[table]);
    }
    final now = ledger.rows('transactions');
    expect({for (final r in now) r['transaction_pk']: r['name']},
        {'lunch': 'lunch — with Ann', 'lent': 'lent', 'in': '', 'out': ''});
    for (final (i, row) in now.indexed) {
      expect({...row, 'name': 0}, {...before['transactions']![i], 'name': 0});
    }
    expect(ledger.rows('attachments').single,
        containsPair('transaction_fk', 'lunch'));
    final removed = ledger.removed().single;
    expect(removed['row']['name'], 'gone — by mistake');
    expect(
        removed['row']
            .keys
            .toSet()
            .difference(columns['transactions']!.keys.toSet()),
        isEmpty);
    expect(preferences(db, 1, 1)['values'], {'locale': 'ru'});
    // Exactly the tables a new household starts with.
    final fresh = sqlite3.openInMemory();
    addTearDown(fresh.dispose);
    migrate(fresh);
    Map<String, Set> shape(Database db) => {
          for (final t in db.select(
              "SELECT name FROM sqlite_master WHERE type='table' AND name LIKE 'finance_%'"))
            t['name']: {
              for (final c in db.select('PRAGMA table_info(${t['name']})'))
                (c['name'], c['type'], c['notnull'])
            }
        };
    expect(shape(db), shape(fresh));
    expect(removed['attachments'].single['file'], file);

    final kept = sqlite3.open(p.join(dir.path, 'db-before-v8.sqlite'),
        mode: OpenMode.readOnly);
    addTearDown(kept.dispose);
    expect(
        kept
            .select(
                "SELECT note FROM finance_transactions WHERE transaction_pk='lunch'")
            .single['note'],
        contains(link));
  });

  test('a fresh database keeps no copy of itself', () {
    openDatabase(dir.path).dispose();
    openDatabase(dir.path).dispose();
    expect(File(p.join(dir.path, 'db-before-v8.sqlite')).existsSync(), false);
  });

  test('an archive from before the upgrade refuses newer commands', () {
    final old = schema7(p.join(dir.path, 'db.sqlite'));
    createArchive(old, dir.path, '${dir.path}-archive');
    addTearDown(
        () => Directory('${dir.path}-archive').deleteSync(recursive: true));
    old.dispose();
    final db = openDatabase(dir.path);
    addTearDown(db.dispose);
    Ledger(db, 1).commit(
        1, command('later', 3, [change('transactions', item('new', -1))]));
    final archived = sqlite3.open('${dir.path}-archive/db.sqlite');
    addTearDown(archived.dispose);
    expect(() => replayLedger(db, archived, 1), throwsStateError);
  });

  group('commands', () {
    late TestApi api;
    late String token;
    late Ledger ledger;
    Future<(int, Json)> send(Json body) async {
      final response =
          await api.send('POST', '/ledger/commands', token: token, body: body);
      return (
        response.statusCode,
        jsonDecode(await response.readAsString()) as Json
      );
    }

    setUp(() async {
      api = TestApi.create();
      token = await api.setupAdmin();
      ledger = Ledger(api.db, 1);
      await send(command('seed', 0, [
        change('wallets', wallet('cash', 'Cash')),
        change('wallets', wallet('bank', 'Bank')),
        change('categories', category('food')),
        change('transactions', item('a', -1)),
        change('transactions', item('b', -2)),
      ]));
    });
    tearDown(() => api.dispose());
    Json row(String id) => ledger
        .rows('transactions')
        .singleWhere((r) => r['transaction_pk'] == id);
    Json edit(String id, num amount, Json? was) =>
        {...change('transactions', item(id, amount)), 'was': was};

    test('an edit made elsewhere to another row does not stop this one',
        () async {
      final was = row('a');
      expect((await send(command('b', 1, [edit('b', -20, row('b'))]))).$1, 200);
      final (status, body) = await send(command('a', 1, [edit('a', -10, was)]));
      expect((status, body['revision']), (200, 3));
      expect(
          (await send(command('a', 1, [edit('a', -10, was)]))).$2['revision'],
          3,
          reason: 'the same request again');
      expect(ledger.balances()['cash'], '-30');
    });

    test('an edit of the same row is refused with what is stored', () async {
      final was = row('a');
      await send(command('other', 1, [edit('a', -7, was)]));
      final (status, body) =
          await send(command('mine', 1, [edit('a', -9, was)]));
      expect((status, body['error']), (409, 'changed'));
      expect(body['rows'].single['row']['amount'], -7);
      await send(command('gone', 2, [
        {'table': 'transactions', 'id': 'a', 'delete': true, 'was': row('a')}
      ]));
      expect(
          (await send(command('late', 1, [edit('a', -9, was)])))
              .$2['rows']
              .single['row'],
          isNull);
      expect(ledger.revision, 3);
    });

    test('a new row is refused if its key is taken', () async {
      await send(command('first', 1, [edit('c', -3, null)]));
      expect((await send(command('again', 1, [edit('c', -3, null)]))).$1, 409);
      expect((await send(command('more', 1, [edit('d', -3, null)]))).$1, 200);
    });

    test('a command that does not say what it saw still conflicts', () async {
      await send(command('b', 1, [edit('b', -20, row('b'))]));
      final (status, body) =
          await send(command('a', 1, [change('transactions', item('a', -1))]));
      expect((status, body['error']), (409, 'conflict'));
    });

    test('attachments follow their transaction into the bin and back',
        () async {
      await api.send('PUT', '/attachments/$file', token: token);
      final attachment = {
        'attachment_pk': 'a:$file',
        'transaction_fk': 'a',
        'file': file,
        'date_created': 100
      };
      await send(command('attach', 1, [change('attachments', attachment)]));
      Future<int> remove() async =>
          (await api.send('DELETE', '/attachments/$file', token: token))
              .statusCode;
      expect(await remove(), 409);
      await send(command('delete', 2, [
        {'table': 'attachments', 'id': 'a:$file', 'delete': true},
        {'table': 'transactions', 'id': 'a', 'delete': true}
      ]));
      expect(ledger.rows('attachments'), isEmpty);
      expect(ledger.removed().single['attachments'], [attachment]);
      expect(await remove(), 409);
      await send(
          command('restore', 3, [change('transactions', item('a', -1))]));
      expect(await remove(), 200);
    });

    test('an archived account goes with the account', () async {
      await send(command('archive', 1, [
        change('archived_wallets', {'wallet_pk': 'bank', 'archived_at': 5})
      ]));
      expect(ledger.rows('archived_wallets'), hasLength(1));
      await send(command('delete', 2, [
        {'table': 'wallets', 'id': 'bank', 'delete': true}
      ]));
      expect(ledger.rows('archived_wallets'), isEmpty);
    });

    Json repeating(String id, num amount, String wallet, DateTime date,
            [String? pair]) =>
        item(id, amount, {
          'category_fk': '0',
          'wallet_fk': wallet,
          'paid': 0,
          'type': 2,
          'period_length': 1,
          'reoccurrence': 3,
          'paired_transaction_fk': pair,
          'date_created': date.millisecondsSinceEpoch ~/ 1000
        });

    test('both sides of a repeating transfer move together', () async {
      final due = DateTime(2026, 1, 15, 12);
      await send(command('transfer', 1, [
        change('transactions',
            repeating('in', 5, 'bank', due.add(const Duration(seconds: 1)))),
        change('transactions', repeating('out', -5, 'cash', due, 'in')),
      ]));
      runSchedules(api.db, now: due);
      expect(ledger.balances(), {'bank': '5', 'cash': '-8'});
      expect(row('out::predict::1')['paired_transaction_fk'], 'in::predict::1');
      expect(row('in::predict::1')['paid'], 0);
    });

    test('nothing is paid from or to an archived account', () async {
      final due = DateTime(2026, 1, 15, 12);
      await send(command('transfer', 1, [
        change('archived_wallets', {'wallet_pk': 'bank', 'archived_at': 5}),
        change('transactions', repeating('in', 5, 'bank', due)),
        change('transactions', repeating('out', -5, 'cash', due, 'in')),
      ]));
      runSchedules(api.db, now: due);
      expect(ledger.revision, 2);
    });

    test('a name signs in while one account has it', () async {
      Future<int> login(String name) async =>
          (await api.send('POST', '/auth/login',
                  body: {'email': name, 'password': 'another-password'}))
              .statusCode;
      await api.authService
          .createUser('sam@example.test', 'another-password', name: 'Сэм');
      expect(await login(' сэм '), 200);
      expect(await login('sam@example.test'), 200);
      expect(await login('Nobody'), 401);
      await api.authService
          .createUser('sam2@example.test', 'another-password', name: 'Сэм');
      expect(await login('Сэм'), 409);
      expect(await login('sam2@example.test'), 200);
    });

    test('new personal settings are checked', () async {
      Future<int> save(String name, Object? value) async =>
          (await api.send('PATCH', '/me/preferences', token: token, body: {
            'values': {name: value},
            'versions': {name: 0}
          }))
              .statusCode;
      expect(await save('homeBlocks', ['recent', 'heatMap']), 200);
      expect(await save('homeBlocksWide', ['recent', 'recent']), 400);
      expect(await save('homeBlocksWide', ['budgets']), 400);
      expect(await save('currencyDecimals', {'eur': 2, 'btc': 8}), 200);
      expect(await save('mainWalletPlace', 3), 200);
      expect(await save('mainWalletPlace', -1), 400);
    });
  });
}

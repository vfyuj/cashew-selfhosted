import 'package:server/src/ledger/migration.dart';
import 'package:server/src/ledger/store.dart';
import 'package:server/src/ledger/schema.dart';
import 'package:server/src/ledger/schedule.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'test_api.dart';

void main() {
  late TestApi api;
  late String a, b;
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
  Map entry(String id, num amount, {String wallet = '0'}) => {
        'table': 'transactions',
        'id': id,
        'row': {
          'transaction_pk': id,
          'name': 'item',
          'amount': amount,
          'wallet_fk': wallet,
          'category_fk': '0',
          'date_created': 1,
          'paid': 1,
          'income': amount > 0 ? 1 : 0,
          'skip_paid': 0
        }
      };
  Future<Map> read(String token) async =>
      api.json(await api.send('GET', '/ledger', token: token));
  Future<int> write(String token, int rev, String id, List changes) async =>
      (await api.send('POST', '/ledger/commands',
              token: token,
              body: {'requestId': id, 'revision': rev, 'changes': changes}))
          .statusCode;
  setUp(() async {
    api = TestApi.create();
    a = await api.setupAdmin();
    b = (await api.addMember(a, shareHousehold: true)).token;
  });
  tearDown(() => api.dispose());
  test('atomic revision, lost ack and stale concurrent write', () async {
    expect(await write(a, 0, 'initial', [wallet]), 200);
    expect(
        await write(b, 1, 'transfer',
            [entry('a', -10), entry('b', 10, wallet: 'absent')]),
        422);
    expect((await read(a))['tables']['transactions'], isEmpty);
    expect(await write(a, 1, 'buy', [entry('a', -10)]), 200);
    expect(await write(a, 1, 'buy', [entry('a', -10)]), 200);
    expect(await write(a, 1, 'buy', [entry('a', -11)]), 409);
    expect(await write(b, 1, 'stale', [entry('a', -12)]), 409);
    expect((await read(b))['tables']['transactions'].single['amount'], -10);
    expect(
        (await api.json(await api.send('GET', '/ledger/commands/buy',
            token: a)))['revision'],
        2);
    expect((await api.send('POST', '/sync/reset', token: b)).statusCode, 410);
    expect((await api.push(a)).statusCode, 410);
    final other = await api.addMember(a, email: 'other@example.com');
    expect((await read(other.token))['tables']['wallets'], isEmpty);
    expect((await api.send('GET', '/ledger')).statusCode, 401);
  });
  test('rate overrides propagate without changing the financial revision',
      () async {
    expect(await write(a, 0, 'wallet', [wallet]), 200);
    final snapshot = await read(b);
    final path = '/ledger?since=1&rateVersion=${snapshot['rateVersion']}';
    Future<Map> poll() async => api.json(await api.send('GET', path, token: b));
    expect((await poll()).containsKey('exchange'), isFalse);
    api.db.execute(
        "INSERT INTO exchange_rate_overrides(currency,rate,updated_at) VALUES('eur',0.8,1)");
    final updated = await poll();
    expect(updated['exchange']['rates']['eur'], 0.8);
    expect(updated['revision'], 1);
    expect(updated.containsKey('tables'), isFalse);
  });
  test('field versions and independent profiles', () async {
    Future<int> change(String key, dynamic value) async =>
        (await api.send('PATCH', '/me/preferences', token: a, body: {
          'values': {key: value},
          'versions': {key: 0}
        }))
            .statusCode;
    expect(await change('locale', 'ru'), 200);
    expect(await change('firstDayOfWeek', 1), 200);
    expect(await change('username', 'My budget'), 200);
    expect(await change('hiddenWalletPks', ['0']), 200);
    expect(await change('firstDayOfWeek', 0), 409);
    expect(await change('serverUrl', 'test'), 400);
    expect(await change('theme', 'dark'), 400);
    expect((await read(b))['profile']['values'], isEmpty);
    expect((await read(a))['profile']['values']['locale'], 'ru');
    expect((await read(a))['profile']['values']['username'], 'My budget');
  });
  test('legacy feed requires migration before any writes', () async {
    await api.push(a);
    expect((await read(b))['error'], 'migration_required');
    expect(await write(a, 0, 'initial', [wallet]), 409);
  });

  test('post a due subscription once, with exactly one successor', () async {
    final row = entry('monthly', -12);
    row['row'].addAll({
      'paid': 0,
      'period_length': 1,
      'reoccurrence': 3,
      'type': 1,
      'created_another_future_transaction': 0
    });
    expect(await write(a, 0, 'init', [wallet, row]), 200);
    final ledger = Ledger(api.db, 1);
    final now = DateTime.fromMillisecondsSinceEpoch(100000);
    expect(postDue(ledger, now), isTrue);
    expect(postDue(ledger, now), isFalse);
    expect(ledger.revision, 2);
    expect(ledger.rows('transactions').map((e) => e['paid']), [1, 0]);
  });
  test('scheduler catches up missed recurring payments at startup', () async {
    final row = entry('monthly', -12);
    row['row'].addAll({
      'date_created': DateTime(2026, 1, 1).millisecondsSinceEpoch ~/ 1000,
      'paid': 0,
      'period_length': 1,
      'reoccurrence': 3,
      'type': 1,
      'created_another_future_transaction': 0
    });
    expect(await write(a, 0, 'init', [wallet, row]), 200);
    runSchedules(api.db, now: DateTime(2026, 4, 2));
    final ledger = Ledger(api.db, 1);
    expect(ledger.revision, 5);
    expect(ledger.rows('transactions').where((r) => r['paid'] == 1),
        hasLength(4));
    expect(ledger.rows('transactions').where((r) => r['paid'] == 0),
        hasLength(1));
    runSchedules(api.db, now: DateTime(2026, 4, 2));
    expect(ledger.revision, 5);
  });
  test(
      'review all differences first, import only one profile and replay safely',
      () async {
    final source = sqlite3.openInMemory();
    addTearDown(source.dispose);
    source.execute('PRAGMA user_version=48');
    for (final entry in columns.entries) {
      final fields = [
        ...entry.value.keys,
        if (entry.key == 'transactions') 'note'
      ].map((n) => '"$n"').join(',');
      source.execute('CREATE TABLE ${entry.key} ($fields)');
    }
    source.execute('CREATE TABLE app_settings(settings_pk, settings_j_s_o_n)');
    source.execute('INSERT INTO app_settings VALUES(0, ?),(2, ?)',
        ['{"locale":"ru","serverUrl":"secret"}', '{"locale":"en"}']);
    source.execute(
        'INSERT INTO wallets(wallet_pk,name,"order",decimals,date_created) VALUES(?,?,?,?,?)',
        ['0', 'Cash', 0, 2, 1]);
    source.execute('CREATE TABLE delete_logs(type,entry_pk)');
    source.execute("INSERT INTO delete_logs VALUES(4,'cash')");
    final ledger = Ledger(api.db, 1);
    final review = ImportReview(ledger)..addExport(source, 1);
    expect(review.differences, {
      'wallets/0': ['device1']
    });
    expect(review.report['summary']['device1']['balances']['0']['amount'], '0');
    source.execute("UPDATE wallets SET name='Card'");
    source.execute(
        "INSERT INTO transactions(transaction_pk,name,note,amount,wallet_fk,category_fk,paid,skip_paid,income,date_created) VALUES('cash','Item','for Ann',-1,'0','0',1,0,0,1)");
    review.addExport(source, 2);
    expect(review.differences.keys, ['wallets/0', 'transactions/cash']);
    expect(review.report['versions']['transactions/cash']['device1'], isNull);
    expect(() => review.apply({}), throwsA(isA<LedgerError>()));
    expect(ledger.revision, isNull);
    expect(
        review.apply({'wallets/0': 'device2', 'transactions/cash': 'device1'}),
        1);
    expect(
        review.apply({'wallets/0': 'device2', 'transactions/cash': 'device1'}),
        1);
    expect((await read(a))['profile']['values'], {'locale': 'ru'});
    expect((await read(b))['profile']['values'], {'locale': 'en'});
    expect(ledger.rows('wallets').single['name'], 'Card');
    expect(ledger.rows('transactions'), isEmpty);
    expect(
        review
            .command({'wallets/0': 'device2', 'transactions/cash': 'device2'})[
                'changes']
            .last['row'],
        allOf(containsPair('name', 'Item — for Ann'),
            isNot(contains('note'))));
    source.execute('ALTER TABLE wallets RENAME COLUMN currency TO unsupported');
    expect(
        () => ImportReview(ledger).addExport(source, 1),
        throwsA(isA<LedgerError>()
            .having((e) => e.code, 'code', 'missing_export_columns_wallets')));
  });
}

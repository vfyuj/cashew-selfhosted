import 'dart:convert';
import 'dart:io';

import 'package:server/src/sync/sync_hub.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'test_api.dart';

/// The MCP endpoint for AI agents (specs/10-mcp-server.md): API tokens, the
/// two protocol eras, and -- the part that fails silently if wrong -- that an
/// agent's write lands in the feed exactly as a device's would.
void main() {
  late TestApi api;
  setUp(() => api = TestApi.create());
  tearDown(() => api.dispose());

  Future<String> apiToken(String session, {bool canWrite = true}) async {
    final response = await api.send('POST', '/auth/me/tokens',
        token: session, body: {'name': 'agent', 'canWrite': canWrite});
    final body = await api.json(response);
    expect(response.statusCode, 201, reason: '$body');
    return body['token'] as String;
  }

  var nextId = 0;

  /// One JSON-RPC request. Legacy (no version header) unless [modern].
  Future<Response> post(String? token, String method,
      {Map<String, dynamic>? params, bool modern = false, Map<String, String> headers = const {}}) async {
    final meta = {
      'io.modelcontextprotocol/protocolVersion': '2026-07-28',
      'io.modelcontextprotocol/clientCapabilities': {},
    };
    return api.handler(Request(
      'POST',
      Uri.parse('http://localhost/mcp'),
      body: jsonEncode({
        'jsonrpc': '2.0',
        'id': ++nextId,
        'method': method,
        'params': {...?params, if (modern) '_meta': meta},
      }),
      headers: {
        'content-type': 'application/json',
        if (token != null) 'authorization': 'Bearer $token',
        if (modern) ...{
          'mcp-protocol-version': '2026-07-28',
          'mcp-method': method,
          if (method == 'tools/call') 'mcp-name': params!['name'] as String,
        },
        ...headers,
      },
    ));
  }

  Future<Map<String, dynamic>> rpc(String token, String method, {Map<String, dynamic>? params}) async {
    final response = await post(token, method, params: params);
    final body = await api.json(response);
    expect(response.statusCode, 200, reason: '$body');
    return body;
  }

  /// A tool call's result. Fails the test on a tool error unless [expectError].
  Future<Map<String, dynamic>> call(String token, String tool, [Map<String, dynamic> args = const {}]) async {
    final result = (await rpc(token, 'tools/call', params: {'name': tool, 'arguments': args}))['result']
        as Map<String, dynamic>;
    expect(result['isError'], isNull, reason: '$tool: ${result['content']}');
    return result['structuredContent'] as Map<String, dynamic>;
  }

  Future<String> toolError(String token, String tool, Map<String, dynamic> args) async {
    final result = (await rpc(token, 'tools/call', params: {'name': tool, 'arguments': args}))['result']
        as Map<String, dynamic>;
    expect(result['isError'], isTrue, reason: '$tool should have been refused');
    return ((result['content'] as List).single as Map)['text'] as String;
  }

  Map<String, Map<String, dynamic>> feed(int datasetId) => {
        for (final r in api.db.select(
            'SELECT table_name, pk, seq, deleted, modified_at, device_id, payload FROM sync_records '
            'WHERE dataset_id = ? ORDER BY seq',
            [datasetId]))
          '${r['table_name']}/${r['pk']}': {
            'seq': r['seq'],
            'deleted': r['deleted'] == 1,
            'modifiedAt': r['modified_at'],
            'deviceId': r['device_id'],
            'payload': r['payload'] == null ? null : jsonDecode(r['payload'] as String),
          },
      };

  int datasetOf(String session) => api.authService.authenticate(session).datasetId;

  group('API tokens', () {
    test('are created, listed and revoked by their owner only', () async {
      final owner = await api.setupAdmin();
      final other = (await api.addMember(owner)).token;
      final raw = await apiToken(owner, canWrite: false);
      expect(raw, startsWith('cmcp_'));

      final listed = (await api.json(await api.send('GET', '/auth/me/tokens', token: owner)))['tokens'] as List;
      expect(listed.single, containsPair('canWrite', false));
      expect(listed.single, isNot(contains('token')), reason: 'the raw token is shown exactly once');
      final id = (listed.single as Map)['id'];

      expect((await api.send('DELETE', '/auth/me/tokens/$id', token: other)).statusCode, 404,
          reason: 'one user must not revoke another\'s token');
      expect((await post(raw, 'tools/list')).statusCode, 200);

      expect((await api.send('DELETE', '/auth/me/tokens/$id', token: owner)).statusCode, 204);
      expect((await post(raw, 'tools/list')).statusCode, 401);
    });

    test('reach /mcp and nothing else; sessions do not reach /mcp', () async {
      final owner = await api.setupAdmin();
      final raw = await apiToken(owner);

      expect((await api.send('GET', '/sync/pull?since=0', token: raw)).statusCode, 401);
      expect((await api.send('GET', '/auth/me/tokens', token: raw)).statusCode, 401,
          reason: 'an agent must not mint its own tokens');
      final viaSession = await post(owner, 'tools/list');
      expect(viaSession.statusCode, 401);
      expect(viaSession.headers['www-authenticate'], startsWith('Bearer'));
    });

    test('die with the password, like sessions', () async {
      final owner = await api.setupAdmin();
      final raw = await apiToken(owner);

      final changed = await api.send('POST', '/auth/me/password',
          token: owner, body: {'currentPassword': 'owner-password', 'newPassword': 'another-password'});
      expect(changed.statusCode, 200);

      expect((await post(raw, 'tools/list')).statusCode, 401,
          reason: 'a token minted with a stolen password must not outlive it');
    });

    test('a read-only token sees no write tools and cannot write', () async {
      final owner = await api.setupAdmin();
      final raw = await apiToken(owner, canWrite: false);

      final tools = ((await rpc(raw, 'tools/list'))['result']['tools'] as List).map((t) => t['name']);
      expect(tools, containsAll(['list_wallets', 'query_transactions']));
      expect(tools, isNot(anyOf(contains('add_transaction'), contains('transfer'), contains('set_envelope'))));

      final error = await toolError(raw, 'add_transaction',
          {'name': 'x', 'amount': 1, 'categoryPk': '1', 'walletPk': '0'});
      expect(error, contains('read-only'));
      expect(feed(datasetOf(owner)), isEmpty);
    });
  });

  group('transport', () {
    late String token;
    setUp(() async => token = await apiToken(await api.setupAdmin()));

    test('legacy clients get initialize, without a session', () async {
      final response = await post(token, 'initialize', params: {'protocolVersion': '2025-06-18'});
      final body = await api.json(response);
      expect(body['result']['protocolVersion'], '2025-06-18');
      expect(body['result']['instructions'], contains('instal'));
      expect(response.headers.keys.map((k) => k.toLowerCase()), isNot(contains('mcp-session-id')));

      final unknown = await post(token, 'initialize', params: {'protocolVersion': '2024-11-05'});
      expect((await api.json(unknown))['result']['protocolVersion'], '2025-11-25');
    });

    test('modern clients get server/discover and validated headers', () async {
      final discovered = await post(token, 'server/discover', modern: true);
      final body = await api.json(discovered);
      expect(body['result']['resultType'], 'complete');
      expect(body['result']['supportedVersions'], contains('2026-07-28'));

      final mismatch = await post(token, 'tools/call',
          modern: true, params: {'name': 'list_wallets'}, headers: {'mcp-name': 'list_categories'});
      expect(mismatch.statusCode, 400);
      expect((await api.json(mismatch))['error']['code'], -32020);

      final removed = await post(token, 'ping', modern: true);
      expect(removed.statusCode, 404);
      expect((await api.json(removed))['error']['code'], -32601);
    });

    test('an unknown protocol version is refused with the supported list', () async {
      final response = await post(token, 'tools/list', headers: {'mcp-protocol-version': '1999-01-01'});
      expect(response.statusCode, 400);
      final error = (await api.json(response))['error'] as Map<String, dynamic>;
      expect(error['code'], -32022);
      expect(error['data']['supported'], containsAll(['2026-07-28', '2025-11-25']));
    });

    test('a foreign Origin, a GET and a notification', () async {
      expect((await post(token, 'tools/list', headers: {'origin': 'https://evil.example'})).statusCode, 403);
      expect((await api.handler(Request('GET', Uri.parse('http://localhost/mcp')))).statusCode, 405);
      final notification = await api.handler(Request('POST', Uri.parse('http://localhost/mcp'),
          body: jsonEncode({'jsonrpc': '2.0', 'method': 'notifications/initialized'}),
          headers: {'authorization': 'Bearer $token'}));
      expect(notification.statusCode, 202);
    });
  });

  group('writing through the feed', () {
    test('a transaction lands like a device push and wakes the household', () async {
      final owner = await api.setupAdmin();
      final token = await apiToken(owner);
      final dataset = datasetOf(owner);
      await api.push(owner, table: 'Transaction', pk: 'before', modifiedAt: 1000, payload: {'name': 'x'});
      final woken = _RecordingChannel();
      final elsewhere = _RecordingChannel();
      syncHub.add(dataset, woken);
      syncHub.add(dataset + 1000, elsewhere);
      addTearDown(() {
        syncHub.remove(dataset, woken);
        syncHub.remove(dataset + 1000, elsewhere);
      });

      final added = await call(token, 'add_transaction', {
        'name': 'Migros',
        'amount': 245.5,
        'categoryPk': '2', // a default category no device has pushed yet
        'walletPk': '0',
        'date': '2026-11-20',
      });

      final rows = feed(dataset);
      final transaction = rows['Transaction/${added['pk']}']!;
      expect(transaction['seq'], greaterThan(rows['Transaction/before']!['seq'] as int));
      expect(transaction['deviceId'], startsWith('mcp:'));
      final payload = transaction['payload'] as Map<String, dynamic>;
      expect(payload['amount'], -245.5, reason: 'expenses are stored negative');
      expect(payload['income'], isFalse);
      expect(payload['dateCreated'], DateTime(2026, 11, 20).millisecondsSinceEpoch);
      expect(payload['dateTimeModified'], transaction['modifiedAt'],
          reason: 'a device stores the payload\'s timestamp and must agree with the feed');
      expect((transaction['modifiedAt'] as int) % 1000, 0, reason: 'whole seconds, as a device stores it');

      final category = rows['TransactionCategory/2']!;
      expect((category['payload'] as Map)['name'], 'Groceries',
          reason: 'the default category travels with its first transaction');

      expect(woken.messages, [jsonEncode({'type': 'changed'})]);
      expect(elsewhere.messages, isEmpty);

      // A device that pulled the row and sends it back unchanged is a no-op.
      final echoed = await api.json(await api.send('POST', '/sync/push', token: owner, body: {
        'deviceId': 'phone',
        'changes': [
          {'table': 'Transaction', 'pk': added['pk'], 'deleted': false, 'modifiedAt': transaction['modifiedAt'], 'payload': payload},
        ],
      }));
      expect(echoed['conflictCount'], 0);
      expect(feed(dataset)['Transaction/${added['pk']}']!['seq'], transaction['seq']);
    });

    test('an edit wins against a device clock running ahead', () async {
      final owner = await api.setupAdmin();
      final token = await apiToken(owner);
      final added = await call(token, 'add_transaction',
          {'name': 'Coffee', 'amount': 3, 'categoryPk': '1', 'walletPk': '0'});
      final key = 'Transaction/${added['pk']}';
      final stored = feed(datasetOf(owner))[key]!;
      final ahead = DateTime.now().add(const Duration(seconds: 90)).millisecondsSinceEpoch;
      await api.push(owner,
          table: 'Transaction', pk: added['pk'] as String, modifiedAt: ahead, payload: stored['payload'] as Map<String, dynamic>);

      await call(token, 'update_transaction', {'pk': added['pk'], 'amount': 4, 'direction': 'income'});

      final updated = feed(datasetOf(owner))[key]!;
      expect(updated['modifiedAt'] as int, greaterThan(ahead));
      expect((updated['payload'] as Map)['amount'], 4.0);
      expect((updated['payload'] as Map)['income'], isTrue);

      await call(token, 'delete_transaction', {'pk': added['pk']});
      expect(feed(datasetOf(owner))[key]!['deleted'], isTrue);
    });

    test('a household member\'s token writes to the household', () async {
      final owner = await api.setupAdmin();
      final spouse = await api.addMember(owner, shareHousehold: true);
      final loner = await api.addMember(owner, email: 'loner@example.com');
      final token = await apiToken(spouse.token);

      final added = await call(token, 'add_wallet', {'name': 'Joint', 'currency': 'TRY'});

      expect(feed(datasetOf(owner)), contains('TransactionWallet/${added['pk']}'));
      expect(feed(datasetOf(loner.token)), isEmpty);
      final wallets = (await call(token, 'list_wallets'))['wallets'] as List;
      expect(wallets.map((w) => w['name']), containsAll(['Joint', 'Bank']));
    });

    test('a category must be a main category that exists', () async {
      final token = await apiToken(await api.setupAdmin());
      final food = await call(token, 'add_category', {'name': 'Food', 'income': false});
      final market = await call(token, 'add_category', {'name': 'Market', 'mainCategoryPk': food['pk']});

      // A subcategory given as the category is moved into place, as the app does.
      final added = await call(token, 'add_transaction',
          {'name': 'Bread', 'amount': 1, 'categoryPk': market['pk'], 'walletPk': '0'});
      final found = ((await call(token, 'query_transactions', {'text': 'bread'}))['transactions'] as List).single;
      expect(found['pk'], added['pk']);
      expect(found['categoryPk'], food['pk']);
      expect(found['subCategoryPk'], market['pk']);

      expect(await toolError(token, 'add_transaction', {'name': 'x', 'amount': 1, 'categoryPk': 'nope', 'walletPk': '0'}),
          contains('no category'));
      expect(await toolError(token, 'add_transaction', {'name': 'x', 'amount': 1, 'categoryPk': '0', 'walletPk': '0'}),
          contains('transfers'));
      expect(await toolError(token, 'add_transaction', {'name': 'x', 'amount': -1, 'categoryPk': '1', 'walletPk': '0'}),
          contains('positive'));
    });
  });

  group('money between wallets, plans and edits', () {
    late String owner;
    late String token;
    setUp(() async {
      owner = await api.setupAdmin();
      token = await apiToken(owner);
    });

    Map<String, dynamic> payloadOf(String key) => feed(datasetOf(owner))[key]!['payload'] as Map<String, dynamic>;
    Future<num> balanceOf(Object? walletPk) async =>
        ((await call(token, 'list_wallets'))['wallets'] as List).firstWhere((w) => w['pk'] == walletPk)['balance'] as num;

    test('a new wallet gets its balance through a correction', () async {
      final card = await call(token, 'add_wallet', {'name': 'Card', 'currency': 'try'});
      final first = await call(token, 'correct_wallet_balance',
          {'walletPk': card['pk'], 'newBalance': -1500.25, 'date': '2026-11-20T10:15:07'});
      expect(first['difference'], -1500.25);
      expect(await balanceOf(card['pk']), -1500.25);

      final row = payloadOf('Transaction/${first['pk']}');
      expect(row, allOf(containsPair('categoryFk', '0'), containsPair('income', false), containsPair('paid', true)));
      expect(row['skipPaid'], isFalse);
      expect(row['note'], 'Updated Total Balance\nCard: -1500.25 TRY');
      expect(row['dateCreated'], DateTime(2026, 11, 20, 10, 15, 30).millisecondsSinceEpoch,
          reason: 'createOrUpdateTransaction files a negative correction at second 30');
      expect(payloadOf('TransactionCategory/0')['name'], 'Balance Correction',
          reason: 'category "0" travels with the first correction');
      final categorySeq = feed(datasetOf(owner))['TransactionCategory/0']!['seq'];

      await call(token, 'correct_wallet_balance', {'walletPk': card['pk'], 'difference': 500.25});
      expect(await balanceOf(card['pk']), -1000.0);
      expect(feed(datasetOf(owner))['TransactionCategory/0']!['seq'], categorySeq, reason: 'pushed once, not every time');

      expect(await toolError(token, 'correct_wallet_balance', {'walletPk': card['pk'], 'newBalance': -1000}),
          contains('already'));
      expect(await toolError(token, 'correct_wallet_balance', {'walletPk': card['pk'], 'newBalance': 1, 'difference': 1}),
          contains('exactly one'));
      expect(await toolError(token, 'update_transaction', {'pk': first['pk'], 'amount': 1}), contains('update_transfer'));
    });

    test('a transfer is the app\'s pair, and is edited and deleted as one', () async {
      final bank = await call(token, 'add_wallet', {'name': 'Bank', 'currency': 'try'});
      final card = await call(token, 'add_wallet', {'name': 'Card', 'currency': 'try'});
      final dollars = await call(token, 'add_wallet', {'name': 'Dollars', 'currency': 'usd'});
      final sent = await call(token, 'transfer',
          {'fromWalletPk': bank['pk'], 'toWalletPk': card['pk'], 'amount': 750, 'date': '2026-11-25T09:00'});

      final out = payloadOf('Transaction/${sent['pk']}');
      final into = payloadOf('Transaction/${sent['pairedPk']}');
      expect(out['pairedTransactionFk'], sent['pairedPk']);
      expect(into['pairedTransactionFk'], isNull);
      expect([out['amount'], out['income'], out['walletFk'], out['name']], [-750.0, false, bank['pk'], 'Bank Transfer Out']);
      expect([into['amount'], into['income'], into['walletFk'], into['name']], [750.0, true, card['pk'], 'Card Transfer In']);
      expect(out['dateCreated'], DateTime(2026, 11, 25, 9, 0, 30).millisecondsSinceEpoch);
      expect(into['dateCreated'], DateTime(2026, 11, 25, 9, 0, 31).millisecondsSinceEpoch,
          reason: 'the app pairs an unlinked side by the second next to it');
      expect(await balanceOf(bank['pk']), -750.0);
      expect(await balanceOf(card['pk']), 750.0);

      // Either side names the transfer; name stays on the side given.
      await call(token, 'update_transfer', {'pk': sent['pairedPk'], 'amount': 800, 'name': 'Card payment'});
      expect(payloadOf('Transaction/${sent['pk']}'), allOf(containsPair('amount', -800.0), containsPair('name', 'Bank Transfer Out')));
      expect(payloadOf('Transaction/${sent['pairedPk']}'), allOf(containsPair('amount', 800.0), containsPair('name', 'Card payment')));

      await call(token, 'delete_transfer', {'pk': sent['pk']});
      final rows = feed(datasetOf(owner));
      expect(rows['Transaction/${sent['pk']}']!['deleted'], isTrue);
      expect(rows['Transaction/${sent['pairedPk']}']!['deleted'], isTrue);

      // A scheduled card payment counts once it is paid.
      final scheduled = await call(token, 'transfer',
          {'fromWalletPk': bank['pk'], 'toWalletPk': card['pk'], 'amount': 100, 'upcoming': true});
      expect(payloadOf('Transaction/${scheduled['pk']}'), allOf(containsPair('type', 0), containsPair('paid', false)));
      expect(await balanceOf(card['pk']), 0);
      await call(token, 'update_transfer', {'pk': scheduled['pk'], 'paid': true});
      expect(await balanceOf(card['pk']), 100.0);

      expect(await toolError(token, 'transfer', {'fromWalletPk': bank['pk'], 'toWalletPk': dollars['pk'], 'amount': 1}),
          contains('different currencies'));
      expect(await toolError(token, 'transfer', {'fromWalletPk': bank['pk'], 'toWalletPk': '0', 'amount': 1}),
          contains('unknown'));
    });

    test('a transfer saved without a pairing is found by the second next to it', () async {
      Map<String, dynamic> side(String pk, double amount, int second) => {
            'transactionPk': pk,
            'pairedTransactionFk': null,
            'amount': amount,
            'categoryFk': '0',
            'walletFk': '0',
            'dateCreated': DateTime(2026, 10, 1, 12, 0, second).millisecondsSinceEpoch,
            'income': amount > 0,
            'type': null,
            'paid': true,
          };
      await api.push(owner, table: 'Transaction', pk: 'out', modifiedAt: 1000, payload: side('out', -5, 30));
      await api.push(owner, table: 'Transaction', pk: 'in', modifiedAt: 1000, payload: side('in', 5, 31));
      await api.push(owner, table: 'Transaction', pk: 'fix', modifiedAt: 1000, payload: side('fix', 9, 50));

      expect((await call(token, 'delete_transfer', {'pk': 'in'}))['pairedPk'], 'out');
      expect(await toolError(token, 'update_transfer', {'pk': 'fix', 'amount': 1}), contains('balance correction'));
      final deleted = await call(token, 'delete_transfer', {'pk': 'fix'});
      expect(deleted, isNot(contains('pairedPk')), reason: 'a balance correction has no other side');
    });

    test('envelopes and budgets', () async {
      final food = await call(token, 'add_category', {'name': 'Food', 'income': false});
      final market = await call(token, 'add_category', {'name': 'Market', 'mainCategoryPk': food['pk']});
      final envelope = await call(token, 'set_envelope', {'categoryPk': food['pk'], 'month': '2026-12', 'amount': 4000, 'walletPk': '0'});
      expect(envelope['pk'], '${food['pk']}:2026-12');
      expect(payloadOf('CategoryEnvelope/${envelope['pk']}')['periodStart'], DateTime(2026, 12).millisecondsSinceEpoch);
      await call(token, 'set_envelope', {'categoryPk': food['pk'], 'month': '2026-12', 'amount': 4500, 'walletPk': '0'});
      final plan = await call(token, 'list_budgets', {'month': '2027-02'});
      expect((plan['envelopes'] as List).single, containsPair('amount', 4500.0));
      expect(await toolError(token, 'set_envelope', {'categoryPk': market['pk'], 'month': '2026-12', 'amount': 1, 'walletPk': '0'}),
          contains('subcategory'));

      final budget = await call(token, 'add_budget', {'name': 'Groceries', 'amount': 6000, 'walletPk': '0', 'categoryPks': [food['pk']]});
      await call(token, 'update_budget', {'pk': budget['pk'], 'amount': 6500, 'reoccurrence': 'weekly', 'periodLength': 2});
      final listed = ((await call(token, 'list_budgets'))['budgets'] as List).single as Map;
      expect(listed, allOf(containsPair('amount', 6500.0), containsPair('reoccurrence', 'weekly'), containsPair('periodLength', 2)));
      expect(listed['categoryPks'], [food['pk']]);
      expect(await toolError(token, 'add_budget', {'name': 'Trip', 'amount': 1, 'walletPk': '0', 'reoccurrence': 'custom'}),
          contains('endDate'));
    });

    test('wallets and categories can be renamed and recoloured', () async {
      final card = await call(token, 'add_wallet', {'name': 'Card', 'currency': 'try'});
      await call(token, 'update_wallet', {'pk': card['pk'], 'name': 'Bonus card', 'decimals': 0});
      expect(payloadOf('TransactionWallet/${card['pk']}'),
          allOf(containsPair('name', 'Bonus card'), containsPair('decimals', 0), containsPair('currency', 'try')));
      expect(await toolError(token, 'update_wallet', {'pk': '0', 'name': 'Bank'}), contains('currency is unknown'));

      final food = await call(token, 'add_category', {'name': 'Food', 'income': false, 'colour': '0xff4caf50'});
      final market = await call(token, 'add_category', {'name': 'Market', 'mainCategoryPk': food['pk']});
      await call(token, 'update_category', {'pk': food['pk'], 'colour': '0xfff44336', 'name': 'Eating'});
      expect(payloadOf('TransactionCategory/${food['pk']}')['name'], 'Eating');
      expect(payloadOf('TransactionCategory/${market['pk']}')['colour'], '0xfff44336',
          reason: 'subcategories follow their main category\'s colour');
      expect(await toolError(token, 'update_category', {'pk': market['pk'], 'colour': '0xff000000'}), contains('main category'));
      expect(await toolError(token, 'update_category', {'pk': '0', 'name': 'x'}), contains('transfers'));
    });

    test('a repeating transaction', () async {
      final added = await call(token, 'add_transaction', {
        'name': 'Allowance',
        'amount': 200,
        'categoryPk': '11',
        'walletPk': '0',
        'date': '2026-12-11',
        'type': 'repetitive',
        'reoccurrence': 'weekly',
      });
      final row = payloadOf('Transaction/${added['pk']}');
      // TransactionSpecialType.repetitive, BudgetReoccurence.weekly.
      expect([row['type'], row['reoccurrence'], row['periodLength'], row['paid'], row['skipPaid']], [2, 2, 1, false, false]);
      expect(
          await toolError(token, 'add_transaction',
              {'name': 'x', 'amount': 1, 'categoryPk': '1', 'walletPk': '0', 'reoccurrence': 'weekly'}),
          contains('need type'));
    });
  });

  group('payload contract with the app', () {
    test('the app\'s own payloads are readable here', () async {
      final owner = await api.setupAdmin();
      final token = await apiToken(owner);
      final appRows = (jsonDecode(File('test/fixtures/app_payloads.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
      String pkOf(Map<String, dynamic> p) =>
          (p['transactionPk'] ?? p['categoryPk'] ?? p['walletPk'] ?? p['budgetPk'] ?? p['envelopePk']) as String;
      final response = await api.send('POST', '/sync/push', token: owner, body: {
        'deviceId': 'phone',
        'changes': [
          for (final row in appRows)
            {
              'table': row['table'],
              'pk': pkOf(row['payload'] as Map<String, dynamic>),
              'deleted': false,
              'modifiedAt': row['payload']['dateTimeModified'],
              'payload': row['payload'],
            },
        ],
      });
      expect(response.statusCode, 200);

      final transactions = (await call(token, 'query_transactions'))['transactions'] as List;
      expect(transactions.map((t) => t['pk']), containsAll(['expense', 'income', 'upcoming', 'sub']));
      final upcoming = transactions.firstWhere((t) => t['pk'] == 'upcoming');
      expect(upcoming, containsPair('type', 'upcoming'));
      expect(upcoming, containsPair('paid', false));
      final summary = await call(token, 'spending_summary', {'from': '2026-11-01', 'to': '2026-12-01'});
      final food = (summary['groups'] as List).single;
      expect(food['totals'], [
        {'currency': 'try', 'expense': 16.5, 'income': 100.0, 'count': 3},
      ]);
      final budgets = await call(token, 'list_budgets', {'month': '2027-01'});
      expect((budgets['envelopes'] as List).single, containsPair('amount', 900.0),
          reason: 'a later month carries the nearest earlier plan forward');
      expect((budgets['budgets'] as List).single, containsPair('name', 'Monthly'));
    });

    test('MCP payloads have the app\'s shape (and regenerate the fixture)', () async {
      final owner = await api.setupAdmin();
      final token = await apiToken(owner);
      final food = await call(token, 'add_category', {'name': 'Food', 'income': false});
      final market = await call(token, 'add_category', {'name': 'Market', 'mainCategoryPk': food['pk']});
      final card = await call(token, 'add_wallet', {'name': 'Card', 'currency': 'try'});
      await call(token, 'add_transaction', {'name': 'Seeded', 'amount': 10, 'categoryPk': '1', 'walletPk': '0'});
      final edited = await call(token, 'add_transaction', {
        'name': 'Bread',
        'amount': 2.5,
        'categoryPk': food['pk'],
        'subCategoryPk': market['pk'],
        'walletPk': card['pk'],
      });
      await call(token, 'update_transaction', {'pk': edited['pk'], 'note': 'edited', 'amount': 3});
      await call(token, 'add_transaction', {
        'name': 'Laptop (2/6)',
        'amount': 5000,
        'categoryPk': '3',
        'walletPk': card['pk'],
        'date': '2027-01-15',
        'upcoming': true,
      });
      await call(token, 'add_transaction', {'name': 'Salary', 'amount': 1, 'categoryPk': '11', 'walletPk': '0'});
      final gone = await call(token, 'add_transaction', {'name': 'Oops', 'amount': 1, 'categoryPk': '1', 'walletPk': '0'});
      await call(token, 'delete_transaction', {'pk': gone['pk']});
      // Money between wallets, edits, plans: every table and row shape the
      // newer tools write.
      final bank = await call(token, 'add_wallet', {'name': 'Bank', 'currency': 'try'});
      await call(token, 'correct_wallet_balance', {'walletPk': card['pk'], 'newBalance': -1200});
      await call(token, 'transfer', {'fromWalletPk': bank['pk'], 'toWalletPk': card['pk'], 'amount': 300, 'upcoming': true});
      await call(token, 'update_wallet', {'pk': card['pk'], 'name': 'Credit card'});
      await call(token, 'update_category', {'pk': food['pk'], 'colour': '0xfff44336'});
      await call(token, 'add_transaction', {
        'name': 'Allowance',
        'amount': 200,
        'categoryPk': '11',
        'walletPk': bank['pk'],
        'type': 'repetitive',
        'reoccurrence': 'weekly',
      });
      await call(token, 'set_envelope', {'categoryPk': food['pk'], 'month': '2026-12', 'amount': 4000, 'walletPk': card['pk']});
      await call(token, 'add_budget', {'name': 'Food', 'amount': 6000, 'walletPk': card['pk'], 'categoryPks': [food['pk']]});

      // Exactly what a device pulls.
      final changes = [
        for (final MapEntry(key: key, value: row) in feed(datasetOf(owner)).entries)
          {
            'table': key.split('/').first,
            'pk': key.substring(key.indexOf('/') + 1),
            'deleted': row['deleted'],
            'modifiedAt': row['modifiedAt'],
            'payload': row['payload'],
          },
      ];

      final appShapes = _shapes((jsonDecode(File('test/fixtures/app_payloads.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>());
      for (final change in changes.where((c) => c['deleted'] == false)) {
        final shape = _shape(change);
        final sameTable = appShapes.where((s) => s.table == shape.table).toList();
        expect(sameTable, isNotEmpty, reason: 'no app payload for ${shape.table}');
        expect(shape.keys, sameTable.first.keys, reason: '${shape.table}: keys or their order differ from Drift\'s toJson');
        for (final app in sameTable) {
          for (final MapEntry(key: field, value: type) in shape.types.entries) {
            final appType = app.types[field];
            if (appType != null) expect(type, appType, reason: '${shape.table}.$field');
          }
        }
      }

      final fixture = File('test/fixtures/mcp_payloads.json');
      if (Platform.environment['UPDATE_FIXTURES'] == '1') {
        fixture.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(changes));
      }
      expect(
        _shapes((jsonDecode(fixture.readAsStringSync()) as List).cast<Map<String, dynamic>>()).map((s) => s.toString()).toSet(),
        _shapes(changes).map((s) => s.toString()).toSet(),
        reason: 'the MCP payloads changed shape; regenerate with UPDATE_FIXTURES=1 and rerun the app contract test',
      );
    });
  });
}

typedef _Shape = ({String table, List<String> keys, Map<String, String> types});

/// Ordered keys, and the JSON type of each non-null value.
_Shape _shape(Map<String, dynamic> change) {
  final payload = change['payload'] as Map<String, dynamic>? ?? const {};
  return (
    table: '${change['table']}${change['deleted'] == true ? ' (deleted)' : ''}',
    keys: payload.keys.toList(),
    types: {
      for (final MapEntry(:key, :value) in payload.entries)
        if (value != null) key: value is num ? (value is int ? 'int' : 'double') : value.runtimeType.toString(),
    },
  );
}

List<_Shape> _shapes(List<Map<String, dynamic>> changes) => changes.map(_shape).toList();

/// A stand-in for a device's socket: records what the hub sends it.
class _RecordingChannel implements WebSocketChannel {
  final messages = <Object?>[];
  @override
  late final WebSocketSink sink = _RecordingSink(messages);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RecordingSink implements WebSocketSink {
  final List<Object?> messages;
  _RecordingSink(this.messages);
  @override
  void add(Object? data) => messages.add(data);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

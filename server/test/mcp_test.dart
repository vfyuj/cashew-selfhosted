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
      expect(tools, isNot(contains('add_transaction')));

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

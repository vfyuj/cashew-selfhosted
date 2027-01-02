import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:crypto/crypto.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:sqlite3/sqlite3.dart';
import '../auth/auth_middleware.dart';
import '../sync/sync_hub.dart';
import 'store.dart';
import 'preferences.dart';

Response _json(Object body, [int status = 200]) =>
    Response(status, body: jsonEncode(body), headers: {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store'
    });
Future<Json> _body(Request req) async {
  final decoded = jsonDecode(await req.readAsString());
  if (decoded is! Json) throw LedgerError('invalid_command');
  return decoded;
}

Handler ledgerRoutes(Database db) {
  final router = Router();
  router.get('/ledger', (Request req) {
    final user = currentUser(req);
    final store = Ledger(db, user.datasetId);
    final version = store.revision;
    if (version == null && store.hasLegacyData)
      return _json({'error': 'migration_required'}, 409);
    final since = req.url.queryParameters['since'];
    final cached = db
        .select('SELECT rates,fetched_at FROM exchange_rates WHERE id=0')
        .firstOrNull;
    final overrides = {
      for (final row in db.select(
          'SELECT currency,rate FROM exchange_rate_overrides ORDER BY currency'))
        row['currency'] as String: row['rate']
    };
    final rateVersion = sha256
        .convert(utf8.encode(jsonEncode([cached?['fetched_at'], overrides])))
        .toString();
    return _json({
      'user': user.toJson(),
      'revision': version ?? 0,
      'rateVersion': rateVersion,
      if (req.url.queryParameters['rateVersion'] != rateVersion)
        'exchange': {
          'rates': {
            if (cached != null) ...jsonDecode(cached['rates']) as Json,
            ...overrides
          },
          'overrides': overrides,
          'fetchedAt': cached?['fetched_at'] ?? 0
        },
      if (version == null || since != version.toString())
        'tables': store.snapshot(),
      if (version == null || since != version.toString())
        'balances': store.balances(),
      if (version == null || since != version.toString())
        'removed': store.removed(),
      'automation': version == null ? {} : store.automation,
      'profile': preferences(db, user.id, user.datasetId)
    });
  });
  router.post('/ledger/commands', (Request req) async {
    final user = currentUser(req);
    final body = await _body(req);
    final store = Ledger(db, user.datasetId);
    final version = store.commit(user.id, body);
    syncHub.notify(user.datasetId);
    return _json({'revision': version, 'balances': store.balances()});
  });
  router.get('/ledger/commands/<id>', (Request req, String id) {
    final user = currentUser(req);
    final row = db.select(
        'SELECT revision FROM ledger_journal WHERE dataset_id=? AND actor=? AND request_id=?',
        [user.datasetId, user.id, id]);
    return _json({'revision': row.firstOrNull?['revision']});
  });
  router.get('/me/preferences', (Request req) {
    final user = currentUser(req);
    return _json(preferences(db, user.id, user.datasetId));
  });
  router.patch('/me/preferences', (Request req) async {
    final user = currentUser(req);
    final result =
        patchPreferences(db, user.id, user.datasetId, await _body(req));
    profileHub.notify(user.id);
    return _json(result);
  });
  return (req) async {
    try {
      return await router.call(req);
    } on LedgerError catch (e) {
      return _json(
          {'error': e.code, if (e.rows != null) 'rows': e.rows}, e.status);
    } on FormatException {
      return _json({'error': 'invalid_json'}, 400);
    }
  };
}

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../database/initializeDefaultDatabase.dart';
import 'currencyFunctions.dart';
import '../colors.dart';
import '../database/onlineProjection.dart';
import '../database/tables.dart';
import '../main.dart';
import '../pages/activityPage.dart';
import '../widgets/navigationFramework.dart';
import '../widgets/watchAllWallets.dart';
import 'databaseGlobal.dart';
import 'defaultPreferences.dart';
import 'languageMap.dart';
import 'perUserViewSettings.dart';
import 'selfHostedClient.dart';
import 'settings.dart';

// Legacy import boundary only. No local push cursor is used at runtime.
final oldestPushCursor = DateTime(0).add(const Duration(milliseconds: 1));

enum ConnectionStateLedger {
  checking,
  login,
  ready,
  offline,
  unknown,
  conflict,
  migration,
  invalid
}

final recoveredCommand = ValueNotifier<bool?>(null);
final ledgerState = ValueNotifier(ConnectionStateLedger.checking);
final _http = http.Client();
typedef Json = Map<String, dynamic>;
_LedgerSession? _active;

/// The server rolled back this restore. The existing projection is still valid.
class RestoreRejected implements Exception {
  final String code;
  RestoreRejected(this.code);
}

Future<void> connectLedger() async {
  final session = selfHostedSession;
  final previous = _active;
  _active = null;
  ledgerState.value = ConnectionStateLedger.checking;
  await previous?.dispose();
  if (session == null) {
    ledgerState.value = ConnectionStateLedger.login;
    return;
  }
  if (!identical(session, selfHostedSession)) return;
  final active = _LedgerSession(session);
  _active = active;
  database = active.db;
  await active.refresh();
}

Future<void> disconnectLedger() async {
  final previous = _active;
  _active = null;
  ledgerState.value = ConnectionStateLedger.checking;
  await previous?.dispose();
  recentlyDeletedTransactions.clear();
  recoveredCommand.value = null;
  serverRateOverrides = {};
  appStateSettings['cachedCurrencyExchange'] = {};
  final defaults = await getDefaultPreferences();
  for (final key in {...syncedViewSettingKeys, ...automationKeys, 'username'}) {
    appStateSettings[key] = defaults[key];
  }
  entireAppLoaded = false;
  ledgerState.value = ConnectionStateLedger.login;
}

Future<void> runLiveSyncCycle() async => _active?.refresh();
void startLiveSync() => _active?.start();
void resumeLiveSync() {
  startLiveSync();
  runLiveSyncCycle();
}

void pauseLiveSync() => _active?.stop();
Future<bool> saveOnlineSetting(String key, dynamic value) async {
  final active = _active;
  if (active == null || ledgerState.value != ConnectionStateLedger.ready)
    return false;
  return active.saveSetting(key, value);
}

/// Fetch a consistent server version even if a WebSocket notification was missed.
Future<Json> fetchBackupSnapshot() async {
  final active = _active;
  if (active == null || ledgerState.value != ConnectionStateLedger.ready) {
    throw StateError('offline');
  }
  final snapshot = await active.request('/ledger');
  if (snapshot['user']['id'] != active.owner ||
      snapshot['user']['datasetId'] != active.household ||
      snapshot['tables'] == null) {
    throw StateError('session changed');
  }
  return snapshot;
}

/// A restore uses the revision the operator reviewed. Never rebase it on
/// changes that arrived while the confirmation or safety backup was pending.
Future<void> publishBackupRestore(
    SelfHostedSession session, int expected, Changes changes) async {
  final active = _active;
  if (active == null || !identical(session, active.session))
    throw StateError('session changed');
  final result = active.writes.then((_) async {
    active.guard();
    if (active.revision != expected) throw StateError('ledger-conflict');
    await active._submit(changes,
        restoring: true,
        automation: {for (final key in automationKeys) key: false});
    active.guard();
    ledgerState.value = ConnectionStateLedger.checking;
  });
  active.writes = result.catchError((_) {});
  await result;
  active.guard();
  // Drop open edit forms and force a fresh snapshot including the trash.
  await connectLedger();
  if (identical(session, selfHostedSession) &&
      ledgerState.value == ConnectionStateLedger.ready) {
    recoveredCommand.value = true;
  }
}

Json _decode(Uint8List bytes) => jsonDecode(utf8.decode(bytes)) as Json;

class _LedgerSession {
  final SelfHostedSession session;
  _LedgerSession(this.session);
  late final projection = OnlineProjection(_publish);
  late final db = FinanceDatabase(memoryExecutor().interceptWith(projection));
  final versions = <String, int>{};
  int revision = -1;
  String rateVersion = '';
  bool? recovered;
  Timer? timer;
  WebSocketChannel? socket;
  bool refreshing = false, pending = false, initializing = true;
  int? owner, household;
  Future<void> settingsQueue = Future.value();
  int writing = 0;
  bool get current =>
      identical(_active, this) && identical(session, selfHostedSession);
  void guard() {
    if (!current) throw StateError('session changed');
  }

  /// The server wakes every device of the household, including the one that
  /// wrote, usually before its reply to the write arrives. Refreshing at that
  /// moment still asks for the old revision, so it would download the whole
  /// snapshot and redraw the app over our own change. Wait for the reply.
  Future<T> _holdRefresh<T>(Future<T> write) async {
    writing++;
    try {
      return await write;
    } finally {
      writing--;
      // A refresh already running picks up [pending] itself when it ends.
      if (!refreshing) _runPendingRefresh();
    }
  }

  void _runPendingRefresh() {
    if (pending &&
        writing == 0 &&
        current &&
        ledgerState.value == ConnectionStateLedger.ready) {
      pending = false;
      scheduleMicrotask(refresh);
    }
  }

  void stop() {
    timer?.cancel();
    timer = null;
    final old = socket;
    socket = null;
    old?.sink.close().ignore();
  }

  Future<void> dispose() async {
    stop();
    await db.close();
  }

  void fail(ConnectionStateLedger error) {
    if (!current) return;
    stop();
    ledgerState.value = error;
  }

  void start() {
    if (!current || ledgerState.value != ConnectionStateLedger.ready) return;
    timer ??= Timer.periodic(const Duration(seconds: 5), (_) {
      refresh();
      _listen();
    });
    _listen();
  }

  void _listen() {
    if (socket != null || !current || timer == null) return;
    try {
      final channel = WebSocketChannel.connect(Uri.parse(
          '${session.serverUrl.replaceFirst(RegExp("^http"), "ws")}/sync-stream'));
      socket = channel;
      void closed() {
        if (identical(socket, channel)) socket = null;
      }

      channel.stream.listen((event) {
        if (current && identical(socket, channel)) refresh();
      }, onError: (_) => closed(), onDone: closed, cancelOnError: true);
      channel.ready.then<void>((_) {
        if (current && identical(socket, channel)) {
          channel.sink
              .add(jsonEncode({'type': 'auth', 'token': session.sessionToken}));
        }
      }).catchError((_) => closed());
    } catch (_) {
      socket = null;
    }
  }

  Future<Json> request(String path,
      {Json? body, bool patch = false, bool restoring = false}) async {
    guard();
    final url = Uri.parse('${session.serverUrl}$path');
    final headers = {
      'authorization': 'Bearer ${session.sessionToken}',
      'content-type': 'application/json'
    };
    final response = await (body == null
            ? _http.get(url, headers: headers)
            : patch
                ? _http.patch(url, headers: headers, body: jsonEncode(body))
                : _http.post(url, headers: headers, body: jsonEncode(body)))
        .timeout(Duration(seconds: restoring ? 90 : 10));
    guard();
    if (response.statusCode == 401) {
      fail(ConnectionStateLedger.login);
      throw StateError('session expired');
    }
    // A household snapshot is megabytes of JSON, long enough to drop frames.
    // Ordinary replies are smaller than the cost of starting an isolate.
    final bytes = response.bodyBytes;
    final result =
        bytes.length < 50000 ? _decode(bytes) : await compute(_decode, bytes);
    guard();
    if (response.statusCode != 200) {
      // Only a definitive rejection permits keeping the old screen. A timeout
      // still needs the usual pending-command lookup on reconnect.
      if (restoring &&
          const [400, 409, 422].contains(response.statusCode) &&
          result['error'] != 'migration_required') {
        throw RestoreRejected(result['error'] as String);
      }
      fail(result['error'] == 'migration_required'
          ? ConnectionStateLedger.migration
          : response.statusCode == 409
              ? ConnectionStateLedger.conflict
              : ConnectionStateLedger.invalid);
      throw StateError('request rejected');
    }
    return result;
  }

  void _networkError() {
    if (current &&
        [ConnectionStateLedger.ready, ConnectionStateLedger.checking]
            .contains(ledgerState.value)) fail(ConnectionStateLedger.offline);
  }

  String get _pendingKey =>
      'ledgerPending:${session.serverUrl}:${session.email}';

  Future<void> writes = Future.value();
  Future<void> _publish(Changes changes, {Json? automation}) {
    // The opaque pending id belongs to exactly one in-flight request. Settings
    // that affect financial automation use the same queue as Drift commits.
    final result = writes.then((_) => _submit(changes, automation: automation));
    writes = result.catchError((_) {});
    return _holdRefresh(result);
  }

  Future<void> _submit(Changes changes,
      {Json? automation, bool restoring = false}) async {
    guard();
    if (!initializing && ledgerState.value != ConnectionStateLedger.ready)
      throw StateError('offline');
    final id = uuid.v4();
    final base = revision;
    try {
      final command = {
        'requestId': id,
        'revision': base,
        'changes': changes,
        if (automation != null) 'automation': automation
      };
      if (!await sharedPreferences.setString(_pendingKey, id)) {
        throw StateError('Cannot save request id');
      }
      final result = await request('/ledger/commands',
          body: command, restoring: restoring);
      if (result['revision'] != base + 1)
        throw StateError('unexpected revision');
      _balances(result);
      revision = base + 1;
      await sharedPreferences.remove(_pendingKey);
    } on RestoreRejected {
      await sharedPreferences.remove(_pendingKey);
      rethrow;
    } catch (_) {
      if (current &&
          [ConnectionStateLedger.conflict, ConnectionStateLedger.invalid]
              .contains(ledgerState.value)) {
        await sharedPreferences.remove(_pendingKey);
      }
      if (current &&
          [ConnectionStateLedger.checking, ConnectionStateLedger.ready]
              .contains(ledgerState.value)) {
        fail(ConnectionStateLedger.unknown);
      }
      rethrow;
    }
  }

  Future<bool> saveSetting(String key, dynamic value) {
    final copy = jsonDecode(jsonEncode(value));
    final result = settingsQueue.then((_) async {
      if (!current || ledgerState.value != ConnectionStateLedger.ready)
        return false;
      try {
        if (automationKeys.contains(key)) {
          await _publish([], automation: {key: copy});
        } else {
          final profile = await request('/me/preferences', patch: true, body: {
            'values': {key: copy},
            'versions': {key: versions[key] ?? 0}
          });
          versions[key] = profile['versions'][key] as int;
        }
        return current;
      } catch (_) {
        _networkError();
        return false;
      }
    });
    settingsQueue = result.then((_) {});
    return _holdRefresh(result);
  }

  void _balances(Json body) {
    db.serverBalances =
        (body['balances'] as Json).map((k, v) => MapEntry(k, double.parse(v)));
  }

  Future<void> refresh() async {
    if (!current) return;
    if (refreshing || writing > 0) {
      pending = true;
      return;
    }
    refreshing = true;
    try {
      await selfHostedRefreshIfNeeded();
      final unresolved = sharedPreferences.getString(_pendingKey);
      if (initializing && unresolved != null) {
        // Only an opaque id survives a lost response. Never replay a financial write.
        final status = await request('/ledger/commands/$unresolved');
        recovered = status['revision'] != null;
        await sharedPreferences.remove(_pendingKey);
      }
      final requested = revision;
      final result =
          await request('/ledger?since=$requested&rateVersion=$rateVersion');
      final user = ServerProfile.fromJson(result['user']);
      if (!initializing && (owner != user.id || household != user.datasetId)) {
        fail(ConnectionStateLedger.login);
        return;
      }
      owner = user.id;
      household = user.datasetId;
      cachedServerProfile = user;
      final incoming = result['revision'] as int;
      if (incoming < requested) {
        // A restored server needs a new session and a full snapshot.
        fail(ConnectionStateLedger.conflict);
        return;
      }
      if (incoming < revision) {
        pending = true;
        return;
      }
      bool replaced = false;
      if (result['tables'] != null && incoming > revision) {
        await projection.replace(db, result['tables'], () {
          guard();
          if (incoming <= revision) throw const _ObsoleteSnapshot();
        }, () {
          _balances(result);
          revision = incoming;
        }, removed: result['removed']);
        replaced = true;
      }
      guard();
      if (initializing) {
        final defaults = await getDefaultPreferences();
        guard();
        for (final key in {...syncedViewSettingKeys, ...automationKeys}) {
          appStateSettings[key] = defaults[key];
        }
        appStateSettings.addAll({
          'hasSignedIn': true,
          'hasCompletedServerSetup': true,
          'hasOnboarded': true,
          'databaseJustImported': false
        });
        if (revision == 0) {
          await db.transaction(() async {
            await db.createOrUpdateWallet(defaultWallet());
            await createDefaultCategories();
          });
        }
      }
      final profile = result['profile'] as Json;
      bool changed = initializing;
      if (!(profile['values'] as Json).containsKey('username') &&
          appStateSettings['username'] != user.displayName) {
        appStateSettings['username'] = user.displayName;
        changed = true;
      }
      if (result['exchange'] != null) {
        final exchange = ServerExchangeRates.fromJson(result['exchange']);
        rateVersion = result['rateVersion'];
        appStateSettings['cachedCurrencyExchange'] = exchange.rates;
        serverRateOverrides = exchange.overrides;
        changed = true;
      }
      for (final e in (profile['values'] as Json).entries) {
        final version = profile['versions'][e.key] as int;
        if (!syncedViewSettingKeys.contains(e.key) ||
            version <= (versions[e.key] ?? 0)) continue;
        versions[e.key] = version;
        appStateSettings[e.key] = e.value;
        changed = true;
      }
      if (incoming == revision) {
        for (final e in (result['automation'] as Json).entries) {
          if (automationKeys.contains(e.key) &&
              appStateSettings[e.key] != e.value) {
            appStateSettings[e.key] = e.value;
            changed = true;
          }
        }
      }
      if (changed && profile['values']['accentColor'] != null) {
        appStateSettings['accentColor'] = profile['values']['accentColor'];
        if (profile['values']['accentSystemColor'] == null)
          appStateSettings['accentSystemColor'] = false;
      }
      if (changed && appStateSettings['accentSystemColor'] == true) {
        final color = await getAccentColorSystemString();
        guard();
        if (color != null) appStateSettings['accentColor'] = color;
      }
      if (changed || replaced) {
        final wallets = await db.getAllWallets();
        guard();
        if (!wallets
            .any((w) => w.walletPk == appStateSettings['selectedWalletPk'])) {
          appStateSettings['selectedWalletPk'] = wallets.first.walletPk;
          changed = true;
        }
      }
      // Database streams already redraw whatever shows the replaced rows. Only
      // settings and rates, which no stream carries, need the whole app rebuilt.
      if (changed) {
        db.markTablesUpdated([db.wallets]);
        selectedWalletPkController.add(SelectedWalletPk(
            selectedWalletPk: appStateSettings['selectedWalletPk']));
        final context = appStateKey.currentContext;
        if (context != null && context.mounted) {
          final locale = supportedLocales[appStateSettings['locale']];
          if (locale == null) {
            await context.resetLocale();
          } else if (locale != context.locale) {
            await context.setLocale(locale);
          }
        }
        guard();
        appStateKey.currentState?.refreshAppState();
        homePageStateKey.currentState?.refreshState();
      }
      if (initializing) {
        initializing = false;
        recoveredCommand.value = recovered;
        ledgerState.value = ConnectionStateLedger.ready;
        start();
      }
    } on _ObsoleteSnapshot {
      pending = true;
    } catch (_) {
      _networkError();
    } finally {
      refreshing = false;
      _runPendingRefresh();
    }
  }
}

class _ObsoleteSnapshot implements Exception {
  const _ObsoleteSnapshot();
}

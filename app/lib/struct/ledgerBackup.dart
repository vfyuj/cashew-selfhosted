import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;

import '../database/onlineProjection.dart';
import '../database/tables.dart';
import '../database/titles.dart';
import 'databaseGlobal.dart';
import 'liveSyncClient.dart';
import 'perUserViewSettings.dart';
import 'selfHostedClient.dart';

class _PortableImage extends FinanceDatabase {
  _PortableImage(QueryExecutor executor) : super(executor);
  @override
  MigrationStrategy get migration =>
      MigrationStrategy(onCreate: (m) => m.createAll());
}

/// No installed database, projection triggers, auth data or other users' profiles
/// are copied. The snapshot and profile come from one authenticated response.
Future<Uint8List> encodeBackup(Json snapshot) {
  final values = snapshot['profile']['values'] as Json;
  final settings = {
    for (final entry in values.entries)
      if (syncedViewSettingKeys.contains(entry.key)) entry.key: entry.value
  };
  return portableDatabase(null, (executor) async {
    final db = _PortableImage(executor);
    try {
      await db.transaction(() async {
        await insertLedgerRows(db, snapshot['tables']);
        await db.customStatement(
            'INSERT INTO app_settings(settings_pk,settings_j_s_o_n,date_updated) VALUES(0,?,?)',
            [
              jsonEncode(settings),
              DateTime.now().millisecondsSinceEpoch ~/ 1000
            ]);
      });
    } finally {
      await db.close();
    }
  });
}

/// No migrations or application startup callbacks should run on a picked file.
class _BackupReader implements QueryExecutorUser {
  _BackupReader(this.schemaVersion);
  @override
  final int schemaVersion;
  @override
  Future<void> beforeOpen(
      QueryExecutor executor, OpeningDetails details) async {
    if (details.versionBefore != schemaVersion)
      throw const FormatException('schema version');
  }
}

// v47 envelopes were amounts in the primary wallet's currency. Never use
// the importing user's current selection to interpret somebody else's file.
Future<String?> _savedWallet(
    QueryExecutor executor, Set<Object?> tables) async {
  if (!tables.contains('app_settings')) return null;
  final rows = await executor.runSelect(
      'SELECT settings_j_s_o_n FROM app_settings WHERE settings_pk=0', []);
  if (rows.isEmpty) return null;
  final raw = rows.single['settings_j_s_o_n'];
  if (raw is! String || raw.isEmpty) return null;
  try {
    final settings = jsonDecode(raw);
    if (settings is Map) return settings['selectedWalletPk']?.toString();
  } on FormatException {
    // The financial tables are independent of the old UI preferences.
  }
  return null;
}

Future<Json> readBackup(Uint8List bytes) async {
  if (bytes.length < 100 ||
      ascii.decode(bytes.sublist(0, 16), allowInvalid: true) !=
          'SQLite format 3\x00') {
    throw const FormatException('SQLite required');
  }
  final version = ByteData.sublistView(bytes).getUint32(60);
  bool oldTitles = false;
  if (version < 46 || version > schemaVersionGlobal) {
    throw FormatException('schema version', version);
  }
  final result = <String, dynamic>{};
  await portableDatabase(bytes, (executor) async {
    try {
      await executor.ensureOpen(_BackupReader(version));
      await executor.runCustom('PRAGMA trusted_schema=OFF', []);
      await executor.runCustom('PRAGMA query_only=ON', []);
      final check = await executor.runSelect('PRAGMA integrity_check', []);
      if (check.single.values.single != 'ok')
        throw const FormatException('integrity');
      final tables = (await executor.runSelect(
              "SELECT name FROM sqlite_master WHERE type='table'", []))
          .map((row) => row['name'])
          .toSet();
      oldTitles = !tables.contains('attachments');
      for (final entry in ledgerTables.entries) {
        final name = entry.key;
        if (!tables.contains(name)) {
          if (forkLedgerTables.contains(name)) {
            result[name] = <Json>[];
            continue;
          }
          throw FormatException(name);
        }
        final definition =
            database.allTables.firstWhere((t) => t.actualTableName == name);
        final names = definition.$columns.map((col) => col.$name).toList();
        final fields =
            await executor.runSelect('PRAGMA table_info("$name")', []);
        final present = fields.map((r) => r['name']).toSet();
        final legacyEnvelope =
            name == 'category_envelopes' && !present.contains('wallet_fk');
        final selection = <String>[];
        for (final column in names) {
          if (present.contains(column)) {
            selection.add('"$column"');
          } else if ((legacyEnvelope && column == 'wallet_fk') ||
              (name == 'transactions' && column == 'budget_fks_exclude')) {
            selection.add('NULL AS "$column"');
          } else {
            throw FormatException('$name.$column');
          }
        }
        final rows = (await executor
                .runSelect('SELECT ${selection.join(',')} FROM "$name"', []))
            .map(Json.from)
            .toList();
        if (legacyEnvelope && rows.isNotEmpty) {
          final wallets =
              (result['wallets'] as List).map((w) => w['wallet_pk']).toSet();
          final saved = await _savedWallet(executor, tables);
          final wallet = wallets.contains(saved)
              ? saved
              : wallets.length == 1
                  ? wallets.single
                  : null;
          for (final row in rows) {
            // No wallet may use an empty key. If ambiguous, let the operator
            // choose at preview time just like any other missing account.
            row['wallet_fk'] = wallet ?? '';
          }
        }
        final keys = <String>{};
        for (final row in rows) {
          final key = row[entry.value];
          if (key is! String || key.isEmpty || !keys.add(key))
            throw FormatException(name);
          // Exercise the same Drift converters used by the live UI.
          definition.map(row);
        }
        result[name] = rows;
      }
      if ((result['wallets'] as List).isEmpty)
        throw const FormatException('wallets');
    } finally {
      await executor.close();
    }
  });
  if (oldTitles) {
    result['attachments'] = convertTitles(
        (result['transactions'] as List).cast<Json>(),
        [for (final w in result['wallets'] as List) w['name'] as String]);
  }
  return result;
}

String backupName(String kind, {String extension = 'sqlite'}) =>
    'cashew-v$schemaVersionGlobal-$kind-${DateTime.now().toUtc().toIso8601String().replaceAll(':', '-')}.$extension';

/// Earlier clients allowed dangling references in SQLite. Prepare repairs
/// on the parsed copy only, so the operator reviews them before any write.
class BackupRepairs {
  int clearedLinks = 0;
  int recoveredCategories = 0;
  int orphanLimits = 0;
  int orphanPlans = 0;
  int reassignedWallets = 0;

  Future<bool> prepare(
      Json tables,
      String categoryLabel,
      Future<String?> Function(List<Json> wallets, int count)?
          chooseWallet) async {
    List<Json> rows(String name) => (tables[name] as List).cast<Json>();
    Set<String> keys(String name) =>
        {for (final row in rows(name)) row[ledgerTables[name]!] as String};
    final wallets = keys('wallets');
    final categories = keys('categories');
    final objectives = keys('objectives');
    final budgets = keys('budgets');
    void optional(Json row, String field, Set<String> available) {
      if (row[field] != null && !available.contains(row[field])) {
        row[field] = null;
        clearedLinks++;
      }
    }

    for (final row in rows('categories')) {
      optional(row, 'main_category_pk', categories);
    }
    for (final row in rows('transactions')) {
      optional(row, 'objective_fk', objectives);
      optional(row, 'objective_loan_fk', objectives);
      optional(row, 'sub_category_fk', categories);
    }
    // A spending limit without its budget cannot be attached to another
    // budget by guessing. Report the count explicitly before confirmation.
    rows('category_budget_limits').removeWhere((limit) {
      if (budgets.contains(limit['budget_fk'])) return false;
      orphanLimits++;
      return true;
    });
    // A plan for a category nothing else remembers says nothing either.
    final used = {
      ...categories,
      for (final row in rows('transactions')) row['category_fk']
    };
    rows('category_envelopes').removeWhere((plan) {
      if (used.contains(plan['category_fk'])) return false;
      orphanPlans++;
      return true;
    });
    for (final name in [
      'transactions',
      'category_envelopes',
      'category_budget_limits',
      'associated_titles'
    ]) {
      for (final row in rows(name)) {
        final id = row['category_fk'] as String;
        if (name == 'transactions' && id == '0') continue;
        if (!categories.add(id)) continue;
        if (id.isEmpty) throw const FormatException('category_fk');
        // Retain the old key, so transactions, envelopes and titles still
        // belong together even though the original name was deleted.
        recoveredCategories++;
        final placeholder = <String, dynamic>{
          for (final key in database.categories.$columns) key.$name: null,
          'category_pk': id,
          'name': '$categoryLabel $recoveredCategories',
          'date_created': row['date_created'] ?? row['period_start'] ?? 0,
          'order': rows('categories').length,
          'income': row['income'] ?? 0,
        };
        rows('categories').add(placeholder);
      }
    }
    // Only a flag on a category, so without that category it says nothing.
    rows('archived_categories')
        .removeWhere((row) => !categories.contains(row['category_pk']));
    rows('archived_wallets')
        .removeWhere((row) => !wallets.contains(row['wallet_pk']));
    final transactions = keys('transactions');
    rows('attachments').removeWhere(
        (row) => !transactions.contains(row['transaction_fk']));
    final missing = <String, List<Json>>{};
    for (final name in [
      'transactions',
      'budgets',
      'objectives',
      'category_budget_limits',
      'category_envelopes',
      'scanner_templates'
    ]) {
      for (final row in rows(name)) {
        final id = row['wallet_fk'] as String;
        if (wallets.contains(id)) continue;
        if (name == 'scanner_templates') {
          if (id != '-1') {
            row['wallet_fk'] = '-1';
            clearedLinks++;
          }
          continue;
        }
        (missing[id] ??= []).add(row);
      }
    }
    for (final group in missing.values) {
      if (chooseWallet == null) throw const FormatException('wallet_fk');
      final selected = await chooseWallet(rows('wallets'), group.length);
      if (selected == null) return false;
      if (!wallets.contains(selected)) throw const FormatException('wallet_fk');
      for (final row in group) {
        row['wallet_fk'] = selected;
        reassignedWallets++;
      }
    }
    return true;
  }
}

class LedgerBackups {
  static const defaultFrequencyDays = 1;
  final SelfHostedSession session;
  final ServerProfile owner;
  LedgerBackups()
      : session = selfHostedSession!,
        owner = cachedServerProfile!;

  String get scope =>
      'cashew.backup.${session.serverUrl}.${owner.datasetId}.${owner.id}';
  String get autoKey => '$scope.autoDays';
  int get autoDays => sharedPreferences.getInt(autoKey) ?? defaultFrequencyDays;
  String get lastKey => '$scope.last';

  bool get canRestore {
    final user = cachedServerProfile;
    return user != null &&
        user.id == owner.id &&
        user.datasetId == owner.datasetId &&
        (user.isAdmin || user.householdSize == 1);
  }

  Future<Json> _restoreSnapshot() async {
    guard();
    final snapshot = await fetchBackupSnapshot();
    final user = snapshot['user'];
    if (user['isAdmin'] != true && user['householdSize'] != 1) {
      throw StateError('shared ledger');
    }
    return snapshot;
  }

  void guard() {
    if (!identical(session, selfHostedSession) ||
        ledgerState.value != ConnectionStateLedger.ready ||
        owner.id != cachedServerProfile?.id ||
        owner.datasetId != cachedServerProfile?.datasetId) {
      throw StateError('session changed');
    }
  }

  BackupTransport get server =>
      SelfHostedBackupTransport(SelfHostedClient(session));

  Future<Uint8List> export() async {
    guard();
    final bytes = await encodeBackup(await fetchBackupSnapshot());
    guard();
    return bytes;
  }

  Future<String> create({bool automatic = false}) async {
    final target = server;
    final bytes = await export();
    final name = backupName(automatic ? 'auto' : 'manual');
    await target.putFile(name, bytes);
    guard();
    await sharedPreferences.setInt(
        lastKey, DateTime.now().millisecondsSinceEpoch);
    return name;
  }

  Future<void> autoBackupIfDue() async {
    final legacyConfigKey = '$scope.webdav';
    if (sharedPreferences.containsKey(legacyConfigKey)) {
      await sharedPreferences.remove(legacyConfigKey);
    }
    final days = autoDays;
    if (days <= 0) return;
    final last = DateTime.fromMillisecondsSinceEpoch(
        sharedPreferences.getInt(lastKey) ?? 0);
    if (DateTime.now().difference(last).inDays >= days)
      await create(automatic: true);
  }

  Future<RestorePreview> preview(
    Uint8List bytes, {
    String categoryLabel = 'Deleted Category',
    Future<String?> Function(List<Json> wallets, int count)? chooseWallet,
  }) async {
    guard();
    if (!canRestore) throw StateError('shared ledger');
    final replacement = await readBackup(bytes);
    final repairs = BackupRepairs();
    if (!await repairs.prepare(replacement, categoryLabel, chooseWallet)) {
      throw const RestoreCancelled();
    }
    final current = await _restoreSnapshot();
    final changes = <Json>[];
    for (final entry in ledgerTables.entries) {
      final table = entry.key;
      final before = {
        for (final row in current['tables'][table] as List? ?? const [])
          row[entry.value]: row
      };
      for (final row in replacement[table] as List) {
        final id = row[entry.value];
        final old = before.remove(id);
        if (old == null || row.keys.any((k) => old[k] != row[k])) {
          changes.add({'table': table, 'id': id, 'row': row});
        }
      }
      for (final id in before.keys) {
        changes.add({'table': table, 'id': id, 'delete': true});
      }
    }
    return RestorePreview(this, current, replacement, changes, repairs);
  }
}

class RestoreCancelled implements Exception {
  const RestoreCancelled();
}

class RestorePreview {
  final LedgerBackups backups;
  final Json current;
  final Json replacement;
  final Changes changes;
  final BackupRepairs repairs;
  @visibleForTesting
  RestorePreview(
      this.backups, this.current, this.replacement, this.changes, this.repairs);

  Future<void> apply() async {
    backups.guard();
    if (changes.isEmpty) return;
    final latest = await backups._restoreSnapshot();
    if (latest['revision'] != current['revision']) {
      throw StateError('ledger-conflict');
    }
    final safety = await encodeBackup(latest);
    backups.guard();
    final name = backupName('safety');
    final store = backups.server;
    await store.putFile(name, safety);
    if (!listEquals(await store.getFile(name), safety))
      throw StateError('safety backup');
    backups.guard();
    await publishBackupRestore(backups.session, current['revision'], changes);
  }
}

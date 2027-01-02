import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart';
import 'schema.dart';
import 'money.dart';
import 'store.dart';
import 'titles.dart';
import 'preferences.dart';

const legacyTables = {
  'TransactionWallet': 'wallets',
  'TransactionCategory': 'categories',
  'Transaction': 'transactions',
  'CategoryEnvelope': 'category_envelopes',
  'Objective': 'objectives',
  'ScannerTemplate': 'scanner_templates'
};

/// What the feed may also hold, and the app no longer has.
const droppedLegacyTables = {
  'AppSetting',
  'TransactionAssociatedTitle',
  'Budget',
  'CategoryBudgetLimit'
};

/// The fields of [table] worth reading from an older source. The note is merged
/// into the title once every difference has been decided.
Iterable<String> _readable(String table) =>
    [...columns[table]!.keys, if (table == 'transactions') 'note'];

String signature(Object? value) =>
    sha256.convert(utf8.encode(jsonEncode(value))).toString();

/// Compare v48 exports with one another and the last known feed. Absence is
/// not a deletion. A feed tombstone is a separate candidate, never automatic
/// evidence against an extant device row.
class ImportReview {
  final Ledger ledger;
  final _candidates = <String, Map<String, Json?>>{};
  final profiles = <int, Json>{};
  final sources = <String>[];
  ImportReview(this.ledger) {
    for (final r in ledger.db.select(
        'SELECT * FROM sync_records WHERE dataset_id=? ORDER BY table_name,pk',
        [ledger.id])) {
      if (droppedLegacyTables.contains(r['table_name'])) continue;
      final table = legacyTables[r['table_name']];
      if (table == null) throw LedgerError('unknown_feed_table');
      final payload =
          r['deleted'] == 1 ? null : jsonDecode(r['payload'] as String) as Json;
      final row = payload == null ? null : _fromFeed(table, payload);
      _add('feed', table, r['pk'] as String, row);
    }
  }

  Json _fromFeed(String table, Json payload) {
    final row = <String, dynamic>{};
    for (final key in _readable(table)) {
      final name =
          key.replaceAllMapped(RegExp('_([a-z])'), (m) => m[1]!.toUpperCase());
      dynamic v = payload[name];
      if (v is bool) v = v ? 1 : 0;
      if (v is List) v = jsonEncode(v);
      if (v is int && _dates.contains(key)) v = v ~/ 1000;
      row[key] = v;
    }
    return row;
  }

  static const _dates = {
    'date_created',
    'date_time_modified',
    'end_date',
    'original_date_due',
    'period_start'
  };

  void _add(String source, String table, String id, Json? row) {
    if (row != null && row[columns[table]!.keys.first] != id)
      throw LedgerError('invalid_identity');
    final candidates = (_candidates['$table/$id'] ??= {});
    if (candidates.containsKey(source))
      throw LedgerError('duplicate_export_key');
    candidates[source] = row;
  }

  void addExport(Database source, int user) {
    if (ledger.db.select(
        'SELECT 1 FROM dataset_members WHERE user_id=? AND dataset_id=?',
        [user, ledger.id]).isEmpty) throw LedgerError('wrong_household');
    if (!const [48, 49]
        .contains(source.select('PRAGMA user_version').single.columnAt(0)))
      throw LedgerError('export_v48_required');
    if (source.select('PRAGMA integrity_check').single.columnAt(0) != 'ok')
      throw LedgerError('damaged_export');
    for (final t in {
      ...columns,
      'app_settings': {'settings_pk': 'INTEGER', 'settings_j_s_o_n': 'TEXT'}
    }.entries) {
      final names = source
          .select('PRAGMA table_info("${t.key}")')
          .map((r) => r['name'])
          .toSet();
      if (names.isEmpty && optionalExportTables.contains(t.key)) continue;
      if (!names.containsAll(t.value.keys))
        throw LedgerError('missing_export_columns_${t.key}');
    }
    final label = 'device${sources.length + 1}';
    sources.add(label);
    for (final table in columns.keys) {
      if (optionalExportTables.contains(table) &&
          source.select('PRAGMA table_info("$table")').isEmpty) continue;
      final fields = columns[table]!;
      // A v49 export has no note: its titles are already whole.
      final present = {
        for (final r in source.select('PRAGMA table_info("$table")')) r['name']
      };
      final names =
          _readable(table).where(present.contains).map((n) => '"$n"').join(',');
      for (final row in source.select(
          'SELECT $names FROM $table ORDER BY "${fields.keys.first}"')) {
        _add(label, table, row[fields.keys.first] as String, Map.from(row));
      }
    }
    // DeleteLogType indices in the v48 schema. A restored row takes
    // precedence over its own device's historic log. Other devices and the
    // feed still get a separate vote during manual review.
    const deletedTables = [
      'wallets',
      'categories',
      null,
      null,
      'transactions',
      null,
      'scanner_templates',
      'objectives',
      null,
      'category_envelopes'
    ];
    if (source.select('PRAGMA table_info(delete_logs)').isNotEmpty) {
      for (final removed in source.select(
          'SELECT DISTINCT type,entry_pk FROM delete_logs ORDER BY type,entry_pk')) {
        final index = removed['type'] as int;
        if (index < 0 || index >= deletedTables.length)
          throw LedgerError('unknown_deletion');
        final table = deletedTables[index];
        final id = removed['entry_pk'] as String;
        if (table != null &&
            _candidates['$table/$id']?.containsKey(label) != true) {
          _add(label, table, id, null);
        }
      }
    }
    // Use the first export supplied for this user. Never copy the preference
    // blob or settings of another account.
    profiles.putIfAbsent(user, () {
      final profile = <String, dynamic>{};
      for (final r in source.select(
          'SELECT * FROM app_settings WHERE settings_pk IN (0,?) ORDER BY settings_pk',
          [user])) {
        final data = jsonDecode(r['settings_j_s_o_n'] as String) as Json;
        for (final e in data.entries) {
          if (validPreference(e.key, e.value)) profile[e.key] = e.value;
        }
      }
      return profile;
    });
  }

  Map<String, List<String>> get differences => {
        for (final e in _candidates.entries)
          if (e.value.values.map(signature).toSet().length > 1 ||
              (e.value.values.any((r) => r != null) &&
                  (!e.value.containsKey('feed') ||
                      !sources.every(e.value.containsKey))))
            e.key: e.value.keys.toList()
      };

  Json summary(String source) {
    final counts = <String, int>{};
    final totals = <String, DecimalSum>{};
    final currencies = <String, String?>{};
    for (final entry in _candidates.entries) {
      final row = entry.value[source];
      if (row == null) continue;
      final table = entry.key.split('/').first;
      counts[table] = (counts[table] ?? 0) + 1;
      if (table == 'wallets') {
        currencies[row['wallet_pk']] = row['currency'];
        totals.putIfAbsent(row['wallet_pk'], DecimalSum.new);
      }
      if (table == 'transactions' && row['paid'] == 1) {
        totals
            .putIfAbsent(row['wallet_fk'], DecimalSum.new)
            .add(row['amount'].toString());
      }
    }
    return {
      'counts': counts,
      'balances': {
        for (final e in totals.entries)
          e.key: {'currency': currencies[e.key], 'amount': e.value.toString()}
      }
    };
  }

  Json get report {
    final options = differences;
    return {
      'fingerprint': fingerprint,
      'sources': sources,
      'summary': {
        for (final source in ['feed', ...sources]) source: summary(source)
      },
      'profiles': profiles.map((k, v) => MapEntry(k.toString(), v)),
      'options': options,
      'versions': {for (final key in options.keys) key: _candidates[key]},
      'decisions': {for (final key in options.keys) key: null}
    };
  }

  String get fingerprint => signature([
        ledger.id,
        sources,
        _candidates,
        profiles.map((k, v) => MapEntry(k.toString(), v))
      ]);

  Json command(Json decisions) {
    if (sources.isEmpty) throw LedgerError('no_exports');
    final conflicts = differences;
    if (decisions.keys.any((key) => !conflicts.containsKey(key)))
      throw LedgerError('unexpected_decision');
    final changes = <Json>[];
    final chosen = {for (final table in columns.keys) table: <Json>[]};
    for (final e in _candidates.entries) {
      final source =
          conflicts.containsKey(e.key) ? decisions[e.key] : e.value.keys.first;
      if (!e.value.containsKey(source))
        throw LedgerError('unresolved_difference');
      final row = e.value[source];
      if (row == null) continue;
      chosen[e.key.substring(0, e.key.indexOf('/'))]!.add(Json.of(row));
    }
    final files = convertTitles(chosen['transactions']!,
        [for (final w in chosen['wallets']!) w['name'] as String]);
    final known = {for (final f in chosen['attachments']!) f['attachment_pk']};
    chosen['attachments']!
        .addAll(files.where((f) => !known.contains(f['attachment_pk'])));
    for (final e in chosen.entries) {
      final key = columns[e.key]!.keys.first;
      for (final row in e.value) {
        changes.add({'table': e.key, 'id': row[key], 'row': row});
      }
    }
    return {
      'requestId': 'migration-$fingerprint',
      'revision': 0,
      'changes': changes,
      'automation': {for (final k in automationKeys) k: false}
    };
  }

  int apply(Json decisions) {
    final body = command(decisions);
    final db = ledger.db;
    return atomic(db, () {
      final version = ledger.applyCommand(0, body, importing: true);
      for (final p in profiles.entries) {
        for (final e in p.value.entries) {
          db.execute('INSERT OR IGNORE INTO preferences VALUES(?,?,?,?,1)',
              [p.key, ledger.id, e.key, jsonEncode(e.value)]);
        }
      }
      return version;
    });
  }
}

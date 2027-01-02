import 'dart:convert';
import 'package:sqlite3/sqlite3.dart';
import 'store.dart';

const homeBlocks = {
  'recent',
  'envelopes',
  'upcoming',
  'cashFlow',
  'loans',
  'netWorth',
  'heatMap'
};

bool _keys(dynamic value) =>
    value is List &&
    value.every((v) => v is String) &&
    value.toSet().length == value.length;

bool _blocks(dynamic value) => _keys(value) && value.every(homeBlocks.contains);

/// Every setting a profile may have, with what it may hold. The app lists the
/// same names in app/lib/struct/perUserViewSettings.dart.
final _checks = <String, bool Function(dynamic value)>{
  'username': (v) => v is String && v.length <= 120,
  'locale': {'System', 'ru', 'en', 'de', 'es', 'fr', 'pt', 'uk', 'zh'}.contains,
  'firstDayOfWeek': (v) => v is int && v >= -1 && v <= 6,
  'alwaysShowDecimals': (v) => v is bool,
  'currencyDecimals': (v) =>
      v is Map &&
      v.entries.every((e) =>
          (e.key as String).length <= 20 &&
          e.value is int &&
          e.value >= 0 &&
          e.value <= 12),
  'selectedWalletPk': (v) => v is String,
  'walletOrder': _keys,
  // Where the main account stood before it was made the main one.
  'mainWalletPlace': (v) => v == null || v is int && v >= 0,
  'hiddenWalletPks': _keys,
  'homeBlocks': _blocks,
  'homeBlocksWide': _blocks,
};

bool validPreference(String name, dynamic value) =>
    _checks[name]?.call(value) ?? false;

/// Settings that only the interface before version 8 had.
void dropOldPreferences(Database db) {
  for (final row in db.select('SELECT DISTINCT name FROM preferences')) {
    if (!_checks.containsKey(row['name'])) {
      db.execute('DELETE FROM preferences WHERE name=?', [row['name']]);
    }
  }
}

Json preferences(Database db, int user, int dataset) {
  final rows = db.select(
      'SELECT name,value,version FROM preferences WHERE user_id=? AND dataset_id=?',
      [user, dataset]);
  return {
    'values': {
      for (final r in rows)
        r['name'] as String: jsonDecode(r['value'] as String)
    },
    'versions': {for (final r in rows) r['name'] as String: r['version']}
  };
}

Json patchPreferences(Database db, int user, int dataset, Json body) =>
    atomic(db, () {
      final changed = body['values'];
      final versions = body['versions'];
      if (changed is! Json || versions is! Json || changed.isEmpty)
        throw LedgerError('invalid_preferences');
      final current = preferences(db, user, dataset);
      for (final e in changed.entries) {
        if (!validPreference(e.key, e.value))
          throw LedgerError('invalid_preference');
        final previous = current['versions'][e.key] ?? 0;
        if (versions[e.key] != previous) throw LedgerError('conflict', 409);
        db.execute(
            'INSERT OR REPLACE INTO preferences(user_id,dataset_id,name,value,version) VALUES(?,?,?,?,?)',
            [user, dataset, e.key, jsonEncode(e.value), previous + 1]);
      }
      return preferences(db, user, dataset);
    });

import 'dart:convert';
import 'dart:math';

import 'package:sqlite3/sqlite3.dart';

import '../sync/sync_routes.dart' show applyChanges;
import 'seeded_rows.dart';

/// Feed table names, spelled as the app's `UpdateLogType`/`DeleteLogType`
/// enums spell them (`liveSyncClient.dart` uses `.name`). Pinned to the app by
/// the contract fixtures in `test/fixtures/`.
const transactionTable = 'Transaction';
const categoryTable = 'TransactionCategory';
const walletTable = 'TransactionWallet';
const budgetTable = 'Budget';
const envelopeTable = 'CategoryEnvelope';

/// The primary-key field of each table's payload.
const _pkField = {
  transactionTable: 'transactionPk',
  categoryTable: 'categoryPk',
  walletTable: 'walletPk',
  budgetTable: 'budgetPk',
  envelopeTable: 'envelopePk',
};

/// The app's default wallet and categories, keyed by table then pk. Every
/// device creates them locally and never pushes them until they are used, so
/// the feed alone does not know they exist (specs/10-mcp-server.md, "Seeded
/// rows").
final Map<String, Map<String, Map<String, dynamic>>> _seeds = {
  for (final MapEntry(key: table, value: rows) in (jsonDecode(seededRowsJson) as Map<String, dynamic>).entries)
    table: {
      for (final row in (rows as List).cast<Map<String, dynamic>>()) row[_pkField[table]] as String: row,
    },
};

/// One record as the household currently has it.
class StoredRow {
  final String pk;

  /// The row, or null for a deletion recorded in the feed.
  final Map<String, dynamic>? payload;

  /// The feed's `modified_at`, or null for a default that has never been
  /// pushed.
  final int? modifiedAt;

  StoredRow(this.pk, this.payload, this.modifiedAt);

  bool get isSeed => modifiedAt == null;
  bool get isLive => payload != null;
}

/// Current state of one dataset, read from its change feed with the app's
/// defaults filled in, and the one way the MCP writes back to it.
class BudgetData {
  final Database db;
  final int datasetId;

  BudgetData(this.db, this.datasetId);

  /// One record, live or deleted, or null if the household never had it.
  StoredRow? find(String table, String pk) {
    final rows = db.select(
      'SELECT payload, modified_at FROM sync_records WHERE dataset_id = ? AND table_name = ? AND pk = ?',
      [datasetId, table, pk],
    );
    if (rows.isNotEmpty) {
      final payload = rows.first['payload'] as String?;
      return StoredRow(
          pk, payload == null ? null : jsonDecode(payload) as Map<String, dynamic>, rows.first['modified_at'] as int);
    }
    final seed = _seeds[table]?[pk];
    return seed == null ? null : StoredRow(pk, Map.of(seed), null);
  }

  /// Every live record of [table]. [where] narrows the feed query (it is
  /// ANDed in, with [args]); defaults are only added when it is absent,
  /// because a default has nothing a filter could match on.
  List<StoredRow> live(String table, {String? where, List<Object?> args = const []}) {
    final rows = db.select(
      'SELECT pk, payload, modified_at FROM sync_records '
      'WHERE dataset_id = ? AND table_name = ? AND deleted = 0${where == null ? '' : ' AND ($where)'}',
      [datasetId, table, ...args],
    );
    final result = [
      for (final r in rows)
        StoredRow(r['pk'] as String, jsonDecode(r['payload'] as String) as Map<String, dynamic>,
            r['modified_at'] as int),
    ];
    final seeds = _seeds[table];
    if (where == null && seeds != null) {
      // A feed row of any kind -- including a deletion -- replaces the default.
      final known = db
          .select('SELECT pk FROM sync_records WHERE dataset_id = ? AND table_name = ?', [datasetId, table])
          .map((r) => r['pk'] as String)
          .toSet();
      for (final MapEntry(key: pk, value: seed) in seeds.entries) {
        if (!known.contains(pk)) result.add(StoredRow(pk, Map.of(seed), null));
      }
    }
    return result;
  }

  /// The timestamp a write must carry to win last-write-wins against what is
  /// stored. A device may hold a timestamp up to two minutes ahead (the push
  /// clamp's allowance); plain `now` would then lose and the edit would be
  /// dropped as a conflict.
  ///
  /// Rounded up to a whole second, because that is all a device keeps: Drift
  /// stores a DateTime as Unix seconds. A device that re-sends the row then
  /// sends exactly what the feed holds, which the push treats as a no-op.
  static int modifiedAtFor(StoredRow? stored, int now) {
    final at = stored?.modifiedAt == null ? now : max(now, stored!.modifiedAt! + 1);
    return wholeSeconds(at + 999);
  }

  /// [ms] truncated to a whole second -- every DateTime in a payload has to be,
  /// for the reason on [modifiedAtFor].
  static int wholeSeconds(int ms) => ms - ms % 1000;

  /// A feed change that replaces [pk] with [payload]. Sets the payload's own
  /// `dateTimeModified` to the change's timestamp: devices guard on the feed's
  /// but store the payload's, and the two must agree for the next edit to be
  /// judged correctly.
  static Map<String, dynamic> upsert(String table, String pk, Map<String, dynamic> payload, int modifiedAt) => {
        'table': table,
        'pk': pk,
        'deleted': false,
        'modifiedAt': modifiedAt,
        'payload': {...payload, 'dateTimeModified': modifiedAt},
      };

  static Map<String, dynamic> delete(String table, String pk, int modifiedAt) =>
      {'table': table, 'pk': pk, 'deleted': true, 'modifiedAt': modifiedAt, 'payload': null};

  /// Writes through the same code as `/sync/push`, as one more device, so the
  /// change gets a seq, last-write-wins and the wake-up like any other.
  ({int appliedCount, int conflictCount}) write(String deviceId, List<Map<String, dynamic>> changes) =>
      applyChanges(db, datasetId, deviceId, changes, DateTime.now());
}

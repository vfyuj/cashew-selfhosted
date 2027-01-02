import 'dart:async';
import 'package:drift/drift.dart';
import 'tables.dart';
import '../pages/activityPage.dart';

const ledgerTables = {
  'wallets': 'wallet_pk',
  'categories': 'category_pk',
  'objectives': 'objective_pk',
  'transactions': 'transaction_pk',
  'budgets': 'budget_pk',
  'category_budget_limits': 'category_limit_pk',
  'associated_titles': 'associated_title_pk',
  'scanner_templates': 'scanner_template_pk',
  'category_envelopes': 'envelope_pk',
  'archived_categories': 'category_pk',
  'attachments': 'attachment_pk',
  'archived_wallets': 'wallet_pk',
};

/// The fork's own tables. Upstream backups, and servers or files written before
/// a table was added, do not have them; that means no rows, not a damaged file.
const forkLedgerTables = {
  'category_envelopes',
  'archived_categories',
  'attachments',
  'archived_wallets'
};

/// What the recently deleted transactions had attached, by transaction.
final removedAttachments = <String, List<Attachment>>{};

typedef Changes = List<Map<String, dynamic>>;

// Use the same column order for the live projection and portable SQLite files.
Future<void> insertLedgerRows(
    FinanceDatabase db, Map<String, dynamic> tables) async {
  await db.batch((batch) {
    for (final table in ledgerTables.keys) {
      final definition =
          db.allTables.firstWhere((t) => t.actualTableName == table);
      final names = definition.$columns.map((c) => c.$name).toList();
      final sql =
          'INSERT INTO $table (${names.map((n) => '"$n"').join(',')}) VALUES (${List.filled(names.length, '?').join(',')})';
      for (final row in tables[table] as List? ?? const []) {
        batch.customStatement(sql, [for (final name in names) row[name]]);
      }
    }
  });
}

/// Drift is an in-memory query engine only. Triggers record the affected keys
/// inside the pending SQL transaction. Nothing is committed or published to
/// watchers until the server acknowledges the whole command.
class OnlineProjection extends QueryInterceptor {
  OnlineProjection(this.publish);
  final Future<void> Function(Changes) publish;
  final _loading = Object();
  late QueryExecutorUser _user;
  bool _installed = false;

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) {
    _user = user;
    return executor.ensureOpen(user);
  }

  Future<void> install(FinanceDatabase db) async {
    if (_installed) return;
    // Drift's sql.js backend exports and reopens the database after writes.
    // TEMP objects disappear on export, so the change tracker must live in
    // the (still volatile) in-memory database file on web.
    await db.customStatement(
        'CREATE TABLE dirty(tbl TEXT, pk TEXT, PRIMARY KEY(tbl,pk))');
    for (final table in ledgerTables.keys) {
      await db.customStatement(
          'CREATE TABLE was_$table AS SELECT * FROM $table WHERE 0');
    }
    await _track(db);
    _installed = true;
  }

  /// A row's first change in a transaction also keeps what it was, so the
  /// server can tell an edit of this row from an edit of any other.
  Future<void> _track(FinanceDatabase db) async {
    for (final e in ledgerTables.entries) {
      for (final operation in ['insert', 'update', 'delete']) {
        final source = operation == 'insert' ? 'NEW' : 'OLD';
        // BEFORE, because "insert or replace" drops the old row silently.
        await db.customStatement(
            '''CREATE TRIGGER was_${e.key}_$operation BEFORE $operation ON ${e.key}
          WHEN NOT EXISTS (SELECT 1 FROM dirty WHERE tbl='${e.key}' AND pk=$source.${e.value})
            AND NOT EXISTS (SELECT 1 FROM was_${e.key} WHERE ${e.value}=$source.${e.value})
          BEGIN
            INSERT INTO was_${e.key} SELECT * FROM ${e.key} WHERE ${e.value}=$source.${e.value};
          END''');
        final changed = operation == 'delete' ? 'OLD' : 'NEW';
        await db.customStatement(
            '''CREATE TRIGGER track_${e.key}_$operation AFTER $operation ON ${e.key}
          BEGIN
            INSERT INTO dirty SELECT '${e.key}', $changed.${e.value}
            WHERE NOT EXISTS (SELECT 1 FROM dirty WHERE tbl='${e.key}' AND pk=$changed.${e.value});
          END''');
      }
    }
    for (final (child, field, parent) in _followers) {
      await db.customStatement(
          '''CREATE TRIGGER follow_$child AFTER DELETE ON $parent
          BEGIN DELETE FROM $child WHERE $field=OLD.${ledgerTables[parent]!}; END''');
    }
  }

  Future<void> _untrack(FinanceDatabase db) async {
    for (final table in ledgerTables.keys) {
      for (final operation in ['insert', 'update', 'delete']) {
        await db.customStatement('DROP TRIGGER was_${table}_$operation');
        await db.customStatement('DROP TRIGGER track_${table}_$operation');
      }
    }
    for (final (child, _, _) in _followers) {
      await db.customStatement('DROP TRIGGER follow_$child');
    }
  }

  // Rows that only say something about another row, as on the server.
  static const _followers = [
    ('attachments', 'transaction_fk', 'transactions'),
    ('archived_wallets', 'wallet_pk', 'wallets'),
    ('archived_categories', 'category_pk', 'categories'),
  ];

  Future<void> replace(FinanceDatabase db, Map<String, dynamic> tables,
      void Function() before, void Function() applied,
      {List<dynamic> removed = const []}) async {
    await install(db);
    await runZoned(
        () => db.transaction(() async {
              before();
              await _untrack(db);
              await db.customStatement('DELETE FROM delete_logs');
              await db.customStatement('DELETE FROM app_settings');
              for (final table in ledgerTables.keys.toList().reversed) {
                await db.customStatement('DELETE FROM $table');
              }
              await insertLedgerRows(db, tables);
              recentlyDeletedTransactions.clear();
              for (final item in removed.reversed) {
                final tx =
                    db.transactions.map(Map<String, Object?>.from(item['row']));
                addTransactionToRecentlyDeleted(tx, save: false);
                await db.customStatement(
                    'INSERT INTO delete_logs VALUES(?,?,?,?)', [
                  'removed-${tx.transactionPk}',
                  tx.transactionPk,
                  DeleteLogType.Transaction.index,
                  item['time']
                ]);
              }
              await _track(db);
              removedAttachments.clear();
              for (final item in removed) {
                removedAttachments[item['row']['transaction_pk']] = [
                  for (final row in item['attachments'] as List? ?? const [])
                    db.attachments.map(Map<String, Object?>.from(row))
                ];
              }
              applied();
              db.markTablesUpdated(db.allTables);
            }),
        zoneValues: {_loading: true});
  }

  Future<void> _send(TransactionExecutor tx) async {
    if (!_installed || Zone.current[_loading] == true) return;
    final dirty = await tx.runSelect('SELECT tbl,pk FROM dirty', []);
    if (dirty.isEmpty) return;
    final changes = Changes.empty(growable: true);
    for (final key in dirty) {
      final table = key['tbl'] as String;
      final pk = key['pk'];
      final rows = await tx.runSelect(
          'SELECT * FROM $table WHERE ${ledgerTables[table]!}=?', [pk]);
      final was = await tx.runSelect(
          'SELECT * FROM was_$table WHERE ${ledgerTables[table]!}=?', [pk]);
      // Added and removed again before anybody heard of it.
      if (rows.isEmpty && was.isEmpty) continue;
      changes.add({
        'table': table,
        'id': pk,
        if (rows.isEmpty) 'delete': true else 'row': rows.single,
        'was': was.firstOrNull
      });
    }
    for (final table in ledgerTables.keys) {
      await tx.runCustom('DELETE FROM was_$table');
    }
    await tx.runCustom('DELETE FROM dirty');
    if (changes.isNotEmpty) await publish(changes);
  }

  // Inner SAVEPOINTs must not publish before their enclosing transaction.
  final _nested = Expando<bool>();
  @override
  TransactionExecutor beginTransaction(QueryExecutor parent) {
    final tx = parent.beginTransaction();
    _nested[tx] = parent is TransactionExecutor;
    return tx;
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) async {
    if (_nested[inner] != true) await _send(inner);
    await inner.send();
  }

  Future<T> _write<T>(
      QueryExecutor e, Future<T> Function(QueryExecutor) operation) async {
    if (e is TransactionExecutor || !_installed) return operation(e);
    final tx = e.beginTransaction();
    await tx.ensureOpen(_user);
    try {
      final result = await operation(tx);
      await commitTransaction(tx);
      return result;
    } catch (_) {
      await tx.rollback();
      rethrow;
    }
  }

  @override
  Future<int> runUpdate(QueryExecutor e, String sql, List<Object?> args) =>
      _write(e, (t) => t.runUpdate(sql, args));
  @override
  Future<int> runDelete(QueryExecutor e, String sql, List<Object?> args) =>
      _write(e, (t) => t.runDelete(sql, args));
  @override
  Future<int> runInsert(QueryExecutor e, String sql, List<Object?> args) =>
      _write(e, (t) => t.runInsert(sql, args));
  @override
  Future<void> runBatched(QueryExecutor e, BatchedStatements statements) =>
      _write(e, (t) => t.runBatched(statements));
  @override
  Future<void> runCustom(QueryExecutor e, String sql, List<Object?> args) =>
      _write(e, (t) => t.runCustom(sql, args));
}

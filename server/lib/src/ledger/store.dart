import 'dart:convert';
import 'package:sqlite3/sqlite3.dart';
import 'schema.dart';
import 'money.dart';
import 'titles.dart';

typedef Json = Map<String, dynamic>;

class LedgerError implements Exception {
  final String code;
  final int status;

  /// The stored rows a refused command was about, so the client can show both.
  final List<Json>? rows;
  LedgerError(this.code, [this.status = 400, this.rows]);
  @override
  String toString() => code;
}

T atomic<T>(Database db, T Function() work) {
  db.execute('BEGIN IMMEDIATE');
  try {
    final result = work();
    db.execute('COMMIT');
    return result;
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  }
}

class Ledger {
  final Database db;
  final int id;
  Ledger(this.db, this.id);

  int? get revision => db.select(
      'SELECT revision FROM ledger WHERE dataset_id=?',
      [id]).firstOrNull?['revision'] as int?;
  bool get hasLegacyData => db.select(
      'SELECT 1 FROM sync_state WHERE dataset_id=? UNION SELECT 1 FROM sync_records WHERE dataset_id=? LIMIT 1',
      [id, id]).isNotEmpty;

  List<Json> rows(String table) {
    final fields = columns[table]!;
    return db
        .select(
            'SELECT * FROM finance_$table WHERE dataset_id=? ORDER BY "${fields.keys.first}"',
            [id])
        .map((r) => <String, dynamic>{
              for (final k in fields.keys)
                k: k == 'amount' ? num.parse(r[k].toString()) : r[k]
            })
        .toList();
  }

  Json balances() {
    final sums = <String, DecimalSum>{
      for (final w in rows('wallets')) w['wallet_pk']: DecimalSum()
    };
    for (final r in db.select(
        'SELECT wallet_fk,amount FROM finance_transactions WHERE dataset_id=? AND paid=1',
        [id])) {
      sums[r['wallet_fk']]!.add(r['amount'].toString());
    }
    return sums.map((key, value) => MapEntry(key, value.toString()));
  }

  List<Json> removed() => db
      .select(
          'SELECT deleted_at,payload,attachments FROM removed_transactions WHERE dataset_id=? ORDER BY deleted_at DESC LIMIT 50',
          [
            id
          ])
      .map((r) => <String, dynamic>{
            'time': r['deleted_at'],
            'row': jsonDecode(r['payload']),
            'attachments': jsonDecode(r['attachments'])
          })
      .toList();

  Json snapshot() => {for (final table in columns.keys) table: rows(table)};
  Json get automation => jsonDecode(db.select(
      'SELECT automation FROM ledger WHERE dataset_id=?',
      [id]).single['automation'] as String) as Json;

  // The compare-and-swap covers the entire household including cross-table
  // invariants. No client clock or modification timestamp orders writes.
  //
  // A command may also say what each of its rows looked like before ("was",
  // null for a new row). Then somebody else's edit of a different row is no
  // reason to refuse it.
  int commit(int actor, Json body, {bool importing = false}) =>
      atomic(db, () => applyCommand(actor, body, importing: importing));

  int applyCommand(int actor, Json body, {bool importing = false}) {
    final requestId = body['requestId'];
    final base = body['revision'];
    final changes = body['changes'];
    if (requestId is! String ||
        requestId.isEmpty ||
        requestId.length > 128 ||
        base is! int ||
        changes is! List) {
      throw LedgerError('invalid_command');
    }
    final encoded = jsonEncode(body);
    final previous = db.select(
        'SELECT command,revision FROM ledger_journal WHERE dataset_id=? AND actor=? AND request_id=?',
        [id, actor, requestId]);
    if (previous.isNotEmpty) {
      if (previous.first['command'] != encoded)
        throw LedgerError('request_reused', 409);
      return previous.first['revision'] as int;
    }
    final current = revision;
    if (current == null) {
      if (hasLegacyData && !importing)
        throw LedgerError('migration_required', 409);
      if (base != 0) throw LedgerError('conflict', 409);
      db.execute('INSERT INTO ledger(dataset_id) VALUES (?)', [id]);
    } else if (importing || base > current) {
      throw LedgerError('conflict', 409);
    } else if (base != current) {
      if (changes.isEmpty && !body.containsKey('automation') ||
          changes.any((c) => c is! Json || !c.containsKey('was'))) {
        throw LedgerError('conflict', 409);
      }
      final now = [
        for (final change in changes.cast<Json>())
          if (!_isUntouched(change))
            {
              'table': change['table'],
              'id': change['id'],
              'row': _row(change['table'], change['id'])
            }
      ];
      if (now.isNotEmpty) throw LedgerError('changed', 409, now);
    }
    final next = (current ?? 0) + 1;
    if (body.containsKey('automation')) {
      final options = body['automation'];
      if (options is! Json ||
          options.entries
              .any((e) => !automationKeys.contains(e.key) || e.value is! bool))
        throw LedgerError('invalid_automation');
      db.execute('UPDATE ledger SET automation=? WHERE dataset_id=?', [
        jsonEncode({...automation, ...options}),
        id
      ]);
    }
    // Before anything is applied: the command may also delete the attachments.
    final files = <String, List<Json>>{};
    for (final change in changes) {
      if (change is! Json) throw LedgerError('invalid_row');
      if (change['table'] == 'transactions' && change['delete'] == true) {
        files[change['id'].toString()] = [
          for (final row in db.select(
              'SELECT * FROM finance_attachments WHERE dataset_id=? AND transaction_fk=?',
              [id, change['id']]))
            Json.from(row)..remove('dataset_id')
        ];
      }
    }
    for (final change in changes) {
      _apply(change as Json, files);
    }
    // These rows say something about another row. They go with it instead of
    // refusing the command of a client that forgot them.
    for (final (child, field, parent) in const [
      ('archived_categories', 'category_pk', 'categories'),
      ('archived_wallets', 'wallet_pk', 'wallets'),
      ('attachments', 'transaction_fk', 'transactions'),
    ]) {
      db.execute('''DELETE FROM finance_$child WHERE dataset_id=?
          AND $field NOT IN (SELECT ${columns[parent]!.keys.first}
            FROM finance_$parent WHERE dataset_id=?)''', [id, id]);
    }
    _checkRelationships();
    db.execute(
        'UPDATE ledger SET revision=revision+1 WHERE dataset_id=?', [id]);
    db.execute('INSERT INTO ledger_journal VALUES(?,?,?,?,?,?)', [
      id,
      next,
      actor,
      requestId,
      encoded,
      DateTime.now().millisecondsSinceEpoch
    ]);
    return next;
  }

  Json? _row(Object? table, Object? pk) {
    final fields = columns[table];
    if (fields == null || pk is! String) throw LedgerError('invalid_key');
    final row = db.select(
        'SELECT * FROM finance_$table WHERE dataset_id=? AND "${fields.keys.first}"=?',
        [id, pk]).firstOrNull;
    if (row == null) return null;
    return {
      for (final k in fields.keys)
        k: k == 'amount' ? num.parse(row[k].toString()) : row[k]
    };
  }

  bool _isUntouched(Json change) {
    final was = change['was'];
    final now = _row(change['table'], change['id']);
    if (was == null || now == null) return was == null && now == null;
    return was is Json && now.keys.every((k) => now[k] == was[k]);
  }

  /// Schema 8: one title instead of a title and a note, attachments as rows.
  /// The revision moves, so every client takes the converted data. The journal
  /// gets a marker, because an older command must never be replayed over it.
  void convertToTitles() {
    final version = revision;
    if (version == null) return;
    final names = [for (final w in rows('wallets')) w['name'] as String];
    final live = rows('transactions');
    for (final file in convertTitles(live, names)) {
      db.execute('INSERT INTO finance_attachments VALUES(?,?,?,?,?)',
          [id, ...columns['attachments']!.keys.map((k) => file[k])]);
    }
    for (final row in live) {
      db.execute(
          'UPDATE finance_transactions SET name=?,note=? WHERE dataset_id=? AND transaction_pk=?',
          [row['name'], row['note'], id, row['transaction_pk']]);
    }
    for (final item in db.select(
        'SELECT transaction_pk,payload FROM removed_transactions WHERE dataset_id=?',
        [id])) {
      final row = jsonDecode(item['payload']) as Json;
      final files = convertTitles([row], names);
      db.execute(
          'UPDATE removed_transactions SET payload=?,attachments=? WHERE dataset_id=? AND transaction_pk=?',
          [jsonEncode(row), jsonEncode(files), id, item['transaction_pk']]);
    }
    db.execute(
        'UPDATE ledger SET revision=revision+1 WHERE dataset_id=?', [id]);
    db.execute('INSERT INTO ledger_journal VALUES(?,?,?,?,?,?)', [
      id,
      version + 1,
      0,
      schemaMarker,
      '{}',
      DateTime.now().millisecondsSinceEpoch
    ]);
  }

  void _apply(Json change, Map<String, List<Json>> files) {
    final table = change['table'];
    final fields = columns[table];
    final pk = change['id'];
    if (fields == null || pk is! String || pk.isEmpty)
      throw LedgerError('invalid_key');
    final key = fields.keys.first;
    if (change['delete'] == true) {
      if (table == 'transactions') {
        final old = db.select(
            'SELECT * FROM finance_transactions WHERE dataset_id=? AND transaction_pk=?',
            [id, pk]).firstOrNull;
        if (old != null) {
          final copy = Json.from(old)..remove('dataset_id');
          copy['amount'] = num.parse(copy['amount'].toString());
          db.execute(
              'INSERT OR REPLACE INTO removed_transactions VALUES(?,?,?,?,?)',
              [
                id,
                pk,
                DateTime.now().millisecondsSinceEpoch ~/ 1000,
                jsonEncode(copy),
                jsonEncode(files[pk] ?? const [])
              ]);
        }
      }
      db.execute('DELETE FROM finance_$table WHERE dataset_id=? AND "$key"=?',
          [id, pk]);
      return;
    }
    final row = change['row'];
    if (row is! Json ||
        row[key] != pk ||
        row.keys.any((k) => !fields.containsKey(k)))
      throw LedgerError('invalid_row');
    for (final f in fields.entries) {
      final v = row[f.key];
      if (v == null && f.value.endsWith('?')) continue;
      final valid = switch (f.value.replaceAll('?', '')) {
        'BOOL' => v is int && (v == 0 || v == 1),
        'INTEGER' => v is int,
        'TEXT' => v is String,
        'REAL' => v is num && v.isFinite && v.abs() <= 999999999999,
        _ => false,
      };
      if (!valid) throw LedgerError('invalid_${f.key}');
    }
    if (table == 'transactions') {
      db.execute(
          'DELETE FROM removed_transactions WHERE dataset_id=? AND transaction_pk=?',
          [id, pk]);
    }
    final names = fields.keys.map((k) => '"$k"').join(',');
    final binds = List.filled(fields.length, '?').join(',');
    db.execute(
        'INSERT OR REPLACE INTO finance_$table(dataset_id,$names) VALUES(?,$binds)',
        [
          id,
          ...fields.keys.map((k) => k == "amount" ? row[k].toString() : row[k])
        ]);
  }

  void _checkRelationships() {
    if (db.select('SELECT 1 FROM finance_wallets WHERE dataset_id=? LIMIT 1',
        [id]).isEmpty) throw LedgerError('wallet_required');
    for (final (child, field, parent) in const [
      ('transactions', 'wallet_fk', 'wallets'),
      ('budgets', 'wallet_fk', 'wallets'),
      ('objectives', 'wallet_fk', 'wallets'),
      ('scanner_templates', 'wallet_fk', 'wallets'),
      ('category_budget_limits', 'wallet_fk', 'wallets'),
      ('transactions', 'objective_fk', 'objectives'),
      ('transactions', 'objective_loan_fk', 'objectives'),
      ('transactions', 'category_fk', 'categories'),
      ('transactions', 'sub_category_fk', 'categories'),
      ('categories', 'main_category_pk', 'categories'),
      ('category_budget_limits', 'category_fk', 'categories'),
      ('category_budget_limits', 'budget_fk', 'budgets'),
      ('category_envelopes', 'category_fk', 'categories'),
      ('category_envelopes', 'wallet_fk', 'wallets'),
      ('associated_titles', 'category_fk', 'categories'),
    ]) {
      final key = columns[parent]!.keys.first;
      final special = switch (child) {
        'transactions' when field == 'category_fk' => "AND c.$field <> '0'",
        'scanner_templates' when field == 'wallet_fk' => "AND c.$field <> '-1'",
        _ => '',
      };
      if (db.select(
          '''SELECT 1 FROM finance_$child c LEFT JOIN finance_$parent p
          ON c.dataset_id=p.dataset_id AND c.$field=p.$key
          WHERE c.dataset_id=? AND c.$field IS NOT NULL $special AND p.$key IS NULL LIMIT 1''',
          [id]).isNotEmpty) {
        throw LedgerError('missing_${child}_$field', 422);
      }
    }
  }
}

/// The journal entry a schema conversion leaves. Nothing before it can be
/// replayed on top of anything after it.
const schemaMarker = 'schema-8';

const automationKeys = {
  'automaticallyPayUpcoming',
  'automaticallyPayRepetitive',
  'automaticallyPaySubscriptions'
};

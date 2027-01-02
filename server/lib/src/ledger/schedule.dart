import 'package:sqlite3/sqlite3.dart';
import '../sync/sync_hub.dart';
import 'store.dart';

String _nextId(String original) {
  final match = RegExp(r'::predict::(\d+)$').firstMatch(original);
  if (match == null) return '$original::predict::1';
  return '${original.substring(0, match.start)}::predict::${int.parse(match[1]!) + 1}';
}

// Keep the calendar arithmetic used by Flutter. Run the server with the
// household's TZ. Drift's integer timestamp is in seconds.
int? _nextDate(Json row) {
  final d =
      DateTime.fromMillisecondsSinceEpoch((row['date_created'] as int) * 1000);
  final n = row['period_length'] as int?;
  final period = row['reoccurrence'];
  if (n == null || n <= 0 || n > 10000 || ![1, 2, 3, 4].contains(period))
    return null;
  final date = DateTime(
      d.year + (period == 4 ? n : 0),
      d.month + (period == 3 ? n : 0),
      d.day +
          (period == 2
              ? n * 7
              : period == 1
                  ? n
                  : 0),
      d.hour,
      d.minute,
      d.second);
  return date.millisecondsSinceEpoch ~/ 1000;
}

bool postDue(Ledger ledger, DateTime now) {
  final seconds = now.millisecondsSinceEpoch ~/ 1000;
  final settings = ledger.automation;
  final due = ledger.db.select(
      '''SELECT * FROM finance_transactions WHERE dataset_id=?
    AND type IN (0,1,2) AND paid=0 AND skip_paid=0 AND date_created<=?
    AND COALESCE(created_another_future_transaction,0)=0 ORDER BY transaction_pk''',
      [ledger.id, seconds]);
  final changes = <Json>[];
  void add(Json value) {
    changes.add(
        {'table': 'transactions', 'id': value['transaction_pk'], 'row': value});
  }

  // A repeating transfer is two rows a second apart. Both move or neither.
  final archived = {
    for (final w in ledger.rows('archived_wallets')) w['wallet_pk']
  };
  final queue = <String, Json>{
    for (final item in due) item['transaction_pk']: Json.from(item)
  };
  for (final item in queue.values.toList()) {
    final other = ledger.db.select(
        '''SELECT * FROM finance_transactions WHERE dataset_id=?
        AND (transaction_pk=? OR paired_transaction_fk=?)
        AND type IN (0,1,2) AND paid=0 AND skip_paid=0
        AND COALESCE(created_another_future_transaction,0)=0''',
        [
          ledger.id,
          item['paired_transaction_fk'],
          item['transaction_pk']
        ]).firstOrNull;
    if (other != null) queue[other['transaction_pk']] = Json.from(other);
    if (archived.contains(item['wallet_fk']) ||
        archived.contains(other?['wallet_fk'])) {
      queue.remove(item['transaction_pk']);
      queue.remove(other?['transaction_pk']);
    }
  }

  for (final item in queue.values) {
    final row = item..remove('dataset_id');
    final type = row['type'] as int;
    row['amount'] = num.parse(row['amount'].toString());
    final flag = [
      'automaticallyPayUpcoming',
      'automaticallyPaySubscriptions',
      'automaticallyPayRepetitive'
    ][type];
    if (settings[flag] == false) continue;
    // A goal needs an explicit stop decision when conversion is ambiguous.
    if (type != 0 && row['objective_fk'] != null && row['end_date'] == null) {
      final goal = ledger.db.select(
          'SELECT * FROM finance_objectives WHERE dataset_id=? AND objective_pk=?',
          [ledger.id, row['objective_fk']]).firstOrNull;
      if (goal == null || goal['wallet_fk'] != row['wallet_fk']) continue;
      final paid = ledger.db.select(
          'SELECT COALESCE(SUM(amount),0) AS total FROM finance_transactions WHERE dataset_id=? AND objective_fk=? AND paid=1',
          [ledger.id, row['objective_fk']]).first['total'] as num;
      if ((paid + (row['amount'] as num)).abs() >=
          num.parse(goal['amount'].toString()).abs()) {
        add({
          ...row,
          'paid': 1,
          'date_time_modified': seconds,
          'created_another_future_transaction': 1
        });
        continue;
      }
    }
    if (type != 0) {
      final next = _nextDate(row);
      if (next == null) continue;
      final nextId = _nextId(row['transaction_pk']);
      if ((row['end_date'] == null || next <= row['end_date']) &&
          ledger.db.select(
              'SELECT 1 FROM finance_transactions WHERE dataset_id=? AND transaction_pk=?',
              [ledger.id, nextId]).isEmpty) {
        add({
          ...row,
          'transaction_pk': nextId,
          'date_created': next,
          'date_time_modified': seconds,
          'created_another_future_transaction': 0,
          if (row['paired_transaction_fk'] != null)
            'paired_transaction_fk': _nextId(row['paired_transaction_fk'])
        });
      }
    }
    add({
      ...row,
      'paid': 1,
      'date_time_modified': seconds,
      if (type != 0) 'created_another_future_transaction': 1
    });
  }
  if (changes.isEmpty) return false;
  final version = ledger.revision!;
  ledger.commit(0, {
    'requestId': 'schedule-$version',
    'revision': version,
    'changes': changes
  });
  return true;
}

void runSchedules(Database db, {DateTime? now}) {
  final cutoff = now ?? DateTime.now();
  for (final household in db.select('SELECT dataset_id FROM ledger')) {
    final id = household['dataset_id'] as int;
    var changed = false;
    try {
      // A server can be down through several occurrences. The successor from
      // one command may already be due; catch up now instead of one period per
      // minute. Bound the work so a very old daily series cannot hold startup.
      for (var attempt = 0; attempt < 50; attempt++) {
        if (!postDue(Ledger(db, id), cutoff)) break;
        changed = true;
      }
    } catch (_) {
      // A malformed series must not stop the server or another household.
      print('Could not apply scheduled payments for dataset $id');
    } finally {
      if (changed) syncHub.notify(id);
    }
  }
}

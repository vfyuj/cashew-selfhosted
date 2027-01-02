import 'package:sqlite3/sqlite3.dart';

// Column names and nullability follow the v49 file format. Only identifiers
// in this map may be interpolated into SQL. First column is the original id.
const columns = <String, Map<String, String>>{
  'wallets': {
    'wallet_pk': 'TEXT',
    'name': 'TEXT',
    'colour': 'TEXT?',
    'icon_name': 'TEXT?',
    'date_created': 'INTEGER',
    'date_time_modified': 'INTEGER?',
    'order': 'INTEGER',
    'currency': 'TEXT?',
    'decimals': 'INTEGER',
  },
  'categories': {
    'category_pk': 'TEXT',
    'name': 'TEXT',
    'colour': 'TEXT?',
    'icon_name': 'TEXT?',
    'emoji_icon_name': 'TEXT?',
    'date_created': 'INTEGER',
    'date_time_modified': 'INTEGER?',
    'order': 'INTEGER',
    'income': 'BOOL',
    'main_category_pk': 'TEXT?',
  },
  'objectives': {
    'objective_pk': 'TEXT',
    'type': 'INTEGER',
    'name': 'TEXT',
    'amount': 'REAL',
    'order': 'INTEGER',
    'colour': 'TEXT?',
    'date_created': 'INTEGER',
    'end_date': 'INTEGER?',
    'date_time_modified': 'INTEGER?',
    'icon_name': 'TEXT?',
    'emoji_icon_name': 'TEXT?',
    'income': 'BOOL',
    'archived': 'BOOL',
    'wallet_fk': 'TEXT',
  },
  'transactions': {
    'transaction_pk': 'TEXT',
    'paired_transaction_fk': 'TEXT?',
    'name': 'TEXT',
    'amount': 'REAL',
    'category_fk': 'TEXT',
    'sub_category_fk': 'TEXT?',
    'wallet_fk': 'TEXT',
    'date_created': 'INTEGER',
    'date_time_modified': 'INTEGER?',
    'original_date_due': 'INTEGER?',
    'income': 'BOOL',
    'period_length': 'INTEGER?',
    'reoccurrence': 'INTEGER?',
    'end_date': 'INTEGER?',
    'type': 'INTEGER?',
    'paid': 'BOOL',
    'created_another_future_transaction': 'BOOL?',
    'skip_paid': 'BOOL',
    'objective_fk': 'TEXT?',
    'objective_loan_fk': 'TEXT?',
  },
  'scanner_templates': {
    'scanner_template_pk': 'TEXT',
    'date_created': 'INTEGER',
    'date_time_modified': 'INTEGER?',
    'template_name': 'TEXT',
    'contains': 'TEXT',
    'title_transaction_before': 'TEXT',
    'title_transaction_after': 'TEXT',
    'amount_transaction_before': 'TEXT',
    'amount_transaction_after': 'TEXT',
    'default_category_fk': 'TEXT',
    'wallet_fk': 'TEXT',
    'ignore': 'BOOL',
  },
  'category_envelopes': {
    'envelope_pk': 'TEXT',
    'category_fk': 'TEXT',
    'period_start': 'INTEGER',
    'amount': 'REAL',
    'date_time_modified': 'INTEGER?',
    'wallet_fk': 'TEXT',
  },
  'archived_categories': {
    'category_pk': 'TEXT',
    'archived_from': 'INTEGER',
  },
  'attachments': {
    'attachment_pk': 'TEXT',
    'transaction_fk': 'TEXT',
    'file': 'TEXT',
    'date_created': 'INTEGER',
  },
  'archived_wallets': {
    'wallet_pk': 'TEXT',
    'archived_at': 'INTEGER',
  },
};

/// Tables an older export may not have. It has no rows for them.
const optionalExportTables = {
  'archived_categories',
  'attachments',
  'archived_wallets'
};

/// Brings the finance tables of an older version to [columns]. Run it only once
/// everything worth keeping in the other fields has been moved.
void dropOldFields(Database db) {
  for (final table in const [
    'category_budget_limits',
    'budgets',
    'associated_titles'
  ]) {
    db.execute('DROP TABLE IF EXISTS finance_$table');
  }
  for (final entry in columns.entries) {
    for (final field
        in db.select('PRAGMA table_info(finance_${entry.key})').toList()) {
      final name = field['name'];
      if (name == 'dataset_id' || entry.value.containsKey(name)) continue;
      db.execute('ALTER TABLE finance_${entry.key} DROP COLUMN "$name"');
    }
  }
}

void createLedger(Database db) {
  db.execute('''CREATE TABLE IF NOT EXISTS ledger (
    dataset_id INTEGER PRIMARY KEY REFERENCES datasets(id) ON DELETE CASCADE,
    revision INTEGER NOT NULL DEFAULT 0,
    automation TEXT NOT NULL DEFAULT '{}'
  )''');
  db.execute('''CREATE TABLE IF NOT EXISTS preferences (
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    dataset_id INTEGER NOT NULL REFERENCES datasets(id) ON DELETE CASCADE,
    name TEXT NOT NULL, value TEXT NOT NULL, version INTEGER NOT NULL,
    PRIMARY KEY(user_id,dataset_id,name)
  )''');
  db.execute('''CREATE TABLE IF NOT EXISTS ledger_journal (
    dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
    revision INTEGER NOT NULL, actor INTEGER NOT NULL, request_id TEXT NOT NULL,
    command TEXT NOT NULL, created_at INTEGER NOT NULL,
    PRIMARY KEY(dataset_id, revision), UNIQUE(dataset_id,actor,request_id)
  )''');
  db.execute('''CREATE TABLE IF NOT EXISTS removed_transactions (
    dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
    transaction_pk TEXT NOT NULL, deleted_at INTEGER NOT NULL, payload TEXT NOT NULL,
    attachments TEXT NOT NULL DEFAULT '[]',
    PRIMARY KEY(dataset_id, transaction_pk)
  )''');
  for (final entry in columns.entries) {
    final fields = entry.value.entries.map((c) {
      final type = c.value
          .replaceAll('?', '')
          .replaceAll('BOOL', 'INTEGER')
          .replaceAll('REAL', 'TEXT');
      return '"${c.key}" $type ${c.value.endsWith('?') ? '' : 'NOT NULL'}';
    }).join(',');
    db.execute('''CREATE TABLE IF NOT EXISTS finance_${entry.key} (
      dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
      $fields, PRIMARY KEY(dataset_id,"${entry.value.keys.first}")
    )''');
  }
  db.execute(
      'CREATE INDEX IF NOT EXISTS wallet_entries ON finance_transactions(dataset_id,wallet_fk,date_created)');
}

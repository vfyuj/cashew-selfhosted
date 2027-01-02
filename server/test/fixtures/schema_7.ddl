-- The database of 2.4.0, as its own migrations leave it.
CREATE TABLE users (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      email TEXT NOT NULL UNIQUE,
      password_hash TEXT NOT NULL,
      created_at INTEGER NOT NULL
    , name TEXT NOT NULL DEFAULT '', is_admin INTEGER NOT NULL DEFAULT 0);
CREATE TABLE sessions (
      token_hash TEXT PRIMARY KEY,
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      created_at INTEGER NOT NULL,
      expires_at INTEGER NOT NULL
    );
CREATE INDEX idx_sessions_user_id ON sessions(user_id);
CREATE TABLE datasets (
      id         INTEGER PRIMARY KEY AUTOINCREMENT,
      name       TEXT    NOT NULL DEFAULT '',
      created_at INTEGER NOT NULL
    );
CREATE TABLE dataset_members (
      user_id    INTEGER PRIMARY KEY REFERENCES users(id)    ON DELETE CASCADE,
      dataset_id INTEGER NOT NULL    REFERENCES datasets(id) ON DELETE CASCADE,
      joined_at  INTEGER NOT NULL
    );
CREATE INDEX idx_dataset_members_dataset
      ON dataset_members(dataset_id);
CREATE TABLE "sync_records" (
        dataset_id  INTEGER NOT NULL REFERENCES datasets(id) ON DELETE CASCADE,
        table_name  TEXT    NOT NULL,
        pk          TEXT    NOT NULL,
        seq         INTEGER NOT NULL,
        deleted     INTEGER NOT NULL DEFAULT 0,
        modified_at INTEGER NOT NULL,
        device_id   TEXT    NOT NULL,
        payload     TEXT,
        PRIMARY KEY (dataset_id, table_name, pk)
      );
CREATE INDEX idx_sync_records_feed ON sync_records(dataset_id, seq);
CREATE TABLE "sync_state" (
        dataset_id       INTEGER PRIMARY KEY REFERENCES datasets(id) ON DELETE CASCADE,
        next_seq         INTEGER NOT NULL DEFAULT 1,
        min_retained_seq INTEGER NOT NULL DEFAULT 0
      );
CREATE TABLE exchange_rates (
      id         INTEGER PRIMARY KEY CHECK (id = 0),
      rates      TEXT    NOT NULL,
      fetched_at INTEGER NOT NULL
    );
CREATE TABLE exchange_rate_overrides (
      currency   TEXT    PRIMARY KEY,
      rate       REAL    NOT NULL,
      updated_at INTEGER NOT NULL
    );
CREATE TABLE ledger (
    dataset_id INTEGER PRIMARY KEY REFERENCES datasets(id) ON DELETE CASCADE,
    revision INTEGER NOT NULL DEFAULT 0,
    automation TEXT NOT NULL DEFAULT '{}'
  );
CREATE TABLE preferences (
    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    dataset_id INTEGER NOT NULL REFERENCES datasets(id) ON DELETE CASCADE,
    name TEXT NOT NULL, value TEXT NOT NULL, version INTEGER NOT NULL,
    PRIMARY KEY(user_id,dataset_id,name)
  );
CREATE TABLE ledger_journal (
    dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
    revision INTEGER NOT NULL, actor INTEGER NOT NULL, request_id TEXT NOT NULL,
    command TEXT NOT NULL, created_at INTEGER NOT NULL,
    PRIMARY KEY(dataset_id, revision), UNIQUE(dataset_id,actor,request_id)
  );
CREATE TABLE removed_transactions (
    dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
    transaction_pk TEXT NOT NULL, deleted_at INTEGER NOT NULL, payload TEXT NOT NULL,
    PRIMARY KEY(dataset_id, transaction_pk)
  );
CREATE TABLE finance_wallets (
      dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
      "wallet_pk" TEXT NOT NULL,"name" TEXT NOT NULL,"colour" TEXT ,"icon_name" TEXT ,"date_created" INTEGER NOT NULL,"date_time_modified" INTEGER ,"order" INTEGER NOT NULL,"currency" TEXT ,"currency_format" TEXT ,"decimals" INTEGER NOT NULL,"home_page_widget_display" TEXT , PRIMARY KEY(dataset_id,"wallet_pk")
    );
CREATE TABLE finance_categories (
      dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
      "category_pk" TEXT NOT NULL,"name" TEXT NOT NULL,"colour" TEXT ,"icon_name" TEXT ,"emoji_icon_name" TEXT ,"date_created" INTEGER NOT NULL,"date_time_modified" INTEGER ,"order" INTEGER NOT NULL,"income" INTEGER NOT NULL,"method_added" INTEGER ,"main_category_pk" TEXT , PRIMARY KEY(dataset_id,"category_pk")
    );
CREATE TABLE finance_objectives (
      dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
      "objective_pk" TEXT NOT NULL,"type" INTEGER NOT NULL,"name" TEXT NOT NULL,"amount" TEXT NOT NULL,"order" INTEGER NOT NULL,"colour" TEXT ,"date_created" INTEGER NOT NULL,"end_date" INTEGER ,"date_time_modified" INTEGER ,"icon_name" TEXT ,"emoji_icon_name" TEXT ,"income" INTEGER NOT NULL,"pinned" INTEGER NOT NULL,"archived" INTEGER NOT NULL,"wallet_fk" TEXT NOT NULL, PRIMARY KEY(dataset_id,"objective_pk")
    );
CREATE TABLE finance_transactions (
      dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
      "transaction_pk" TEXT NOT NULL,"paired_transaction_fk" TEXT ,"name" TEXT NOT NULL,"amount" TEXT NOT NULL,"note" TEXT NOT NULL,"category_fk" TEXT NOT NULL,"sub_category_fk" TEXT ,"wallet_fk" TEXT NOT NULL,"date_created" INTEGER NOT NULL,"date_time_modified" INTEGER ,"original_date_due" INTEGER ,"income" INTEGER NOT NULL,"period_length" INTEGER ,"reoccurrence" INTEGER ,"end_date" INTEGER ,"upcoming_transaction_notification" INTEGER ,"type" INTEGER ,"paid" INTEGER NOT NULL,"created_another_future_transaction" INTEGER ,"skip_paid" INTEGER NOT NULL,"method_added" INTEGER ,"transaction_owner_email" TEXT ,"transaction_original_owner_email" TEXT ,"shared_key" TEXT ,"shared_old_key" TEXT ,"shared_status" INTEGER ,"shared_date_updated" INTEGER ,"shared_reference_budget_pk" TEXT ,"objective_fk" TEXT ,"objective_loan_fk" TEXT ,"budget_fks_exclude" TEXT , PRIMARY KEY(dataset_id,"transaction_pk")
    );
CREATE TABLE finance_budgets (
      dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
      "budget_pk" TEXT NOT NULL,"name" TEXT NOT NULL,"amount" TEXT NOT NULL,"colour" TEXT ,"start_date" INTEGER NOT NULL,"end_date" INTEGER NOT NULL,"wallet_fks" TEXT ,"category_fks" TEXT ,"category_fks_exclude" TEXT ,"income" INTEGER NOT NULL,"archived" INTEGER NOT NULL,"added_transactions_only" INTEGER NOT NULL,"period_length" INTEGER NOT NULL,"reoccurrence" INTEGER ,"date_created" INTEGER NOT NULL,"date_time_modified" INTEGER ,"pinned" INTEGER NOT NULL,"order" INTEGER NOT NULL,"wallet_fk" TEXT NOT NULL,"budget_transaction_filters" TEXT ,"member_transaction_filters" TEXT ,"shared_key" TEXT ,"shared_owner_member" INTEGER ,"shared_date_updated" INTEGER ,"shared_members" TEXT ,"shared_all_members_ever" TEXT ,"is_absolute_spending_limit" INTEGER NOT NULL, PRIMARY KEY(dataset_id,"budget_pk")
    );
CREATE TABLE finance_category_budget_limits (
      dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
      "category_limit_pk" TEXT NOT NULL,"category_fk" TEXT NOT NULL,"budget_fk" TEXT NOT NULL,"amount" TEXT NOT NULL,"date_time_modified" INTEGER ,"wallet_fk" TEXT NOT NULL, PRIMARY KEY(dataset_id,"category_limit_pk")
    );
CREATE TABLE finance_associated_titles (
      dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
      "associated_title_pk" TEXT NOT NULL,"category_fk" TEXT NOT NULL,"title" TEXT NOT NULL,"date_created" INTEGER NOT NULL,"date_time_modified" INTEGER ,"order" INTEGER NOT NULL,"is_exact_match" INTEGER NOT NULL, PRIMARY KEY(dataset_id,"associated_title_pk")
    );
CREATE TABLE finance_scanner_templates (
      dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
      "scanner_template_pk" TEXT NOT NULL,"date_created" INTEGER NOT NULL,"date_time_modified" INTEGER ,"template_name" TEXT NOT NULL,"contains" TEXT NOT NULL,"title_transaction_before" TEXT NOT NULL,"title_transaction_after" TEXT NOT NULL,"amount_transaction_before" TEXT NOT NULL,"amount_transaction_after" TEXT NOT NULL,"default_category_fk" TEXT NOT NULL,"wallet_fk" TEXT NOT NULL,"ignore" INTEGER NOT NULL, PRIMARY KEY(dataset_id,"scanner_template_pk")
    );
CREATE TABLE finance_category_envelopes (
      dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
      "envelope_pk" TEXT NOT NULL,"category_fk" TEXT NOT NULL,"period_start" INTEGER NOT NULL,"amount" TEXT NOT NULL,"date_time_modified" INTEGER ,"wallet_fk" TEXT NOT NULL, PRIMARY KEY(dataset_id,"envelope_pk")
    );
CREATE TABLE finance_archived_categories (
      dataset_id INTEGER NOT NULL REFERENCES ledger(dataset_id) ON DELETE CASCADE,
      "category_pk" TEXT NOT NULL,"archived_from" INTEGER NOT NULL, PRIMARY KEY(dataset_id,"category_pk")
    );
CREATE INDEX wallet_entries ON finance_transactions(dataset_id,wallet_fk,date_created);
PRAGMA user_version = 7;

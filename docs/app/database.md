# The app's database

Drift over SQLite, `app/lib/database/tables.dart`. It has two uses:

- **the live view**: an in-memory copy of the household that the server sent. Nothing in it is saved on
  the device. Every write goes through `database/onlineProjection.dart`, which sends it to the server as
  a command and keeps it only after the answer;
- **the portable file** that export and backup write and import reads.

The server's own database is described in [../server/ledger.md](../server/ledger.md).

## Tables

`schemaVersionGlobal = 49`.

| Table | Holds |
|---|---|
| `Wallets`, `ArchivedWallets` | accounts, and which are archived |
| `Categories`, `ArchivedCategories` | categories and subcategories, and the first month an archived one has no envelope in |
| `Transactions` | everything recorded or planned |
| `Attachments` | files of transactions, by their name on the server |
| `Objectives` | goals and loans |
| `CategoryEnvelopes` | the plan of one category for one month |
| `ScannerTemplates` | how to read notifications of other apps |
| `AppSettings` | only in files: the personal settings of whoever exported |
| `DeletedTransactions` | only in memory: which transactions were deleted since the app opened |

The first nine are the household. `ledgerTables` in `onlineProjection.dart` and `columns` in
`server/lib/src/ledger/schema.dart` list them, and `app/test/ledger_shape_test.dart` compares the two.

## The format is the fork's own

Up to v48 the shared tables were identical to those of the original Cashew. Since v49 they are not:
budgets, spending limits, title hints, notes and every field the fork never used are gone. What must
keep working is **reading old files**, not equal tables.

`readBackup` in `struct/ledgerBackup.dart` reads files of versions 46–49, the original Cashew's
included. It opens a copy, never the file itself, and never migrates it: it selects the columns that
exist now and converts the rest in memory.

- A table of the fork that the file does not have means no rows. Any other missing table or column
  refuses the file.
- Budgets are left behind. Their number is shown before the restore.
- The version number alone does not say who wrote a file, because the original Cashew also uses 48. So
  conversion looks at the tables that are there.

`test/legacy_backup_test.dart` checks this on files made from the real v48 definitions
(`test/fixtures/file_v48.ddl`).

## Titles and notes

A file without an `attachments` table still has notes. `database/titles.dart` joins each note to the
title as `title — note`, turns addresses of stored files into attachments and keeps other addresses as
text. The server does the same to a stored household with an identical copy of that file, and
`server/test/fixtures/titles.json` holds the examples both are checked against.

## Changing a table

1. Change `tables.dart` and run `dart run build_runner build --delete-conflicting-outputs`.
2. Change `columns` in the server's `ledger/schema.dart`, and add a step to `migrate()` in the server's
   `database.dart` for households that exist already.
3. Raise `schemaVersionGlobal`, and teach both readers about files without the change: `readBackup` in
   the app and `server/lib/src/ledger/migration.dart`.
4. Add the old shape to the tests of both sides.

There are no Drift migrations: the live view is always new, and a file is never opened in place.

---

Why: [the redesign](../../specs/11-redesign.md), [backups](../../specs/10-backups-and-recovery.md).

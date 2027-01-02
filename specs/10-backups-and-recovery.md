# Backups, migration and recovery

Choose the recovery path by what needs to survive. A household file can restore shared transactions without changing anyone's login. An operator recovering a lost server also needs accounts, attachment files and command history.

| Goal | Input | Destination |
|---|---|---|
| Restore one household from one known copy | Cashew SQLite schema 46–48, usually `.sql` or `.sqlite` | A confirmed command on the current ledger |
| Bring old devices onto the online service | Original v48 exports, membership and previous server feed | An uninitialized dataset on a reviewed server copy |
| Recover an installation | Instance archive and optionally a newer, continuous command journal | A new data directory |

## Where the controls belong

**Settings → Backups, Import & Export** is the only backup entry point. It has separate **Backups**, **SQL**, and **CSV** sections. The Russian label is **Настройки → Резервные копии, импорт и экспорт**. Keep profile and user administration on the Account page.

- **Export Cashew Data File** downloads a binary SQLite image with the traditional `.sql` extension. **Import Cashew Data File** opens a local image. CSV is a separate data exchange format.
- **Backup** and **Restore** are separate actions for files stored on the user's own server. **Manage backups** lists files for download or confirmed deletion.
- The [Flutter UI](../app/lib/widgets/ledgerBackups.dart) offers import and restore to a solo member or an administrator of a shared household. It rechecks the user and dataset during preview and confirmation. This is a client restriction. The API handles the resulting write as an ordinary authenticated household command.

## Contents and storage

Every app export and stored copy starts with a fresh authenticated server snapshot. The [portable writer](../app/lib/struct/ledgerBackup.dart) creates a separate v48 database with the ten household tables and the caller's allowlisted display preferences in settings row zero. It excludes other profiles, login credentials, the command journal, exchange rates and attachment bytes. Links to receipts remain in transaction notes. Treat the file as sensitive.

The app stores dated `.sqlite` copies under the caller's `backup/<userId>/` folder via `/backup`. Two members share the transactions but manage their own files; there is no alternate backup destination.

App backups are enabled by default. On startup, the app checks whether 1, 3, 7, 14 or 30 days have elapsed since the last successful manual or automatic stored copy; the initial interval is one day. Automatic backups can be turned off in settings. There is no automatic pruning. The schedule is device-specific and depends on opening the app.

## Restoring a household

1. Read the chosen image in isolation. Check the SQLite header, supported schema, integrity, required tables and columns, unique nonempty keys, readable rows and at least one wallet. The selected file stays unchanged.
2. Prepare compatible rows and show the effect before any replacement. A file without the fork's envelope table supplies an empty plan, and one without the archive table means nothing is archived. Older envelopes with no wallet use the saved primary account or the only available account. A missing transaction budget-exclusion column is treated as null.
3. Compare the proposed rows with a fresh server snapshot. Show the filename and before/after counts for accounts, transactions, categories and envelopes. Report the repairs below. A matching file requires no command, safety copy or automation change.
4. Ask for confirmation that this changes the finances of **every household member**. Rows absent from the chosen file will be deleted. The current personal profiles stay in place. Cancellation leaves the ledger untouched.
5. Recheck membership and revision. Save a safety copy of the current snapshot on the user's own server. Download it and compare the bytes. If this fails, stop before replacing any rows.
6. Submit all changes and the three disabled automatic payment switches in one [revision-checked command](04-stage-2-instant-sync.md#writing-a-change). Never rebase the proposed change on an intervening edit. Reconnect after success to refresh the full view, including trash. Review upcoming payments before enabling automation again.

| Legacy condition | Action disclosed before confirmation |
|---|---|
| Missing parent category, subcategory, goal or loan | Clear the broken optional reference. Preserve the underlying row. |
| Missing category on a transaction, title, envelope or limit | Recreate a temporary category with the old key. The reserved transaction category `0` is allowed without a category row. |
| Spending limit whose budget is gone | Count and omit the detached limit. Keep the transactions. |
| Missing financial account or ambiguous old envelope currency | Ask for an account for each unresolved group. Select the same currency because no amount is converted. Cancelling stops the restore. |
| Missing scanner account | Reset the template to its default account selection. |

### Failures after confirmation

| What happened | What the user can rely on |
|---|---|
| The safety copy could not be saved, downloaded or verified | The app stops before sending the replacement command. Check the connection and private server storage before trying again. |
| A household edit changed the revision before submission or the server returned `409 conflict` | The restore did not apply. Review a fresh preview. A safety copy may already exist. |
| The server rejected the command with `400`, `422` or `409 request_reused` | The current view stays usable. Settings shows the rejection code. The client clears the pending request ID. |
| The server returned `401` or `409 migration_required` | Sign in again or complete [initial migration](#initial-migration), respectively. |
| The restore request timed out or the response was lost | The server may have committed the change. Follow the [unknown-outcome procedure](01-online-ledger.md#what-the-user-sees) before attempting another import. |

The [session client](../app/lib/struct/liveSyncClient.dart) allows 90 seconds for the replacement command. Its ordinary ledger requests, including the snapshot checks, use a 10-second timeout.

## Initial migration

Old clients may each hold unique updates. A single-file restore cannot reconcile them. Freeze entry on all devices, preserve the complete original installation, and collect exports before upgrading. Rehearse with [migrate_ledger](../server/bin/migrate_ledger.dart) on a copy. It requires v48 exports including the envelope table and an existing membership for each source.

Review balances, rows, explicit deletions and differences from the old feed. Select a source for every unresolved key. A missing row alone does not establish deletion. The first export per user supplies allowlisted preferences from row zero and that user's own row. This differs from interactive restore, which preserves live profiles.

The tool checks the input fingerprint and applies the approved import atomically with automation disabled. Repeating the same import is idempotent. A different import cannot overwrite an initialized ledger.

Verify the imported dataset with `LEDGER_READ_ONLY=true` before enabling writes. In this mode the [server](../server/bin/server.dart) accepts reads, login, session refresh and logout. Other writes, including preference changes and backup uploads, return `503 read_only`. Scheduled payments and automatic instance archives are paused. Use the [cutover checklist](../docs/server/ledger.md#moving-an-existing-household) for commands, reconciliation and rollback.

## Instance recovery

[ledger_backup](../server/bin/ledger_backup.dart) archives the server database, including accounts and history, plus the server's `attachments/` and `backup/` trees. Protect the archive outside the live data directory. The restore verifies a SHA-256 manifest and refuses an existing destination. Journal replay requires matching history and continuous revisions per dataset. Recover later profile changes, account changes, files and rates separately.

A writable server with `LEDGER_BACKUP_DIR` configured takes an archive at startup and every 24 hours. This is independent of app backups. Plan storage rotation and a separate off-site copy. See [archives and recovery](../docs/server/ledger.md#archives-and-recovery).

## Acceptance

- [x] [Legacy tests](../app/test/legacy_backup_test.dart) read generated schema 46, 47 and 48 files, preserve the source, check ambiguous wallet selection and detached limits, and reject incomplete or newer schemas.
- [x] [Integration tests](../app/test/online_session_test.dart) cover server storage, independent user lists, restoration, safety copies, a stale preview, rejected commands, link repairs and automatic backup intervals.
- [x] [Migration tests](../server/test/ledger_test.dart) cover conflicting inputs, explicit deletion, isolated settings and idempotency. [Archive tests](../server/test/archive_test.dart) cover attachments, manifest failure, an occupied destination and journal replay.
- [ ] Verify representative historical copies with their owners, including the reported file that reached confirmation and then showed “Error Saving”. Synthetic fixtures do not identify that file's exact cause.
- [ ] Rehearse the real household migration and verify an independent recovery before production cutover.

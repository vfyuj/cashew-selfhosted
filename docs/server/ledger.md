# Online household ledger

This guide covers the source build with server schema 8. Use one server process per data directory and matching Flutter clients. Keep the server on a trusted network or behind HTTPS with WebSocket support. A fresh deployment requires an administrator account. Add the second person under **Account → Manage users → Add user** and choose to share the household. Separate datasets have independent ledgers.

## Runtime contract

- The server authenticates the actor and derives the dataset from membership. The twelve `finance_*` tables, the revision, the command journal and deleted transactions live in `DATA_DIR/db.sqlite`. Attachments live under `attachments/<datasetId>/`. Legacy `backup/` files remain scoped to their owners.
- `GET /ledger?since=N&rateVersion=V` returns the user, personal settings and household automation flags. A changed revision adds all twelve tables, paid balances by wallet and up to 50 recently removed transactions. A changed currency version adds the effective deployment rates, overrides and fetch time. The first client of an empty household submits localized defaults in a single command at revision zero.
- `POST /ledger/commands` takes a unique `requestId`, an expected `revision`, a list of `changes` and optionally `automation`. Each change names an allowlisted table, an id and either a complete row or `delete: true`. The server validates types and core references, then commits the rows, journal and revision together. An identical retry by the same actor returns the original revision. Each change may also carry `was`, the row as the client last saw it, or null for a new one. With it a command from an older revision is still accepted when none of its own rows changed in between, and the answer then skips more than one revision. `409 changed` lists the rows somebody else changed as they are now. `409 conflict` means reload.
- Flutter uses Drift in memory for the current snapshot, filtering and charts. Writes remain provisional until acknowledged. Balances are summed on the server using the decimal representation of the submitted numbers. The client still uses floating point for input, conversions and derived reports. Check historical fractions at the original currency precision. Choose matching filters and timezone when comparing reports.
- WebSocket notifications request a refresh after commit. Active clients also check over HTTP every five seconds and on resume. A lost connection is shown over the open screen, blocks writes and keeps retrying; only a session that never connected shows an error page. A lost write response leaves only an opaque request ID for `GET /ledger/commands/<id>`. A null revision means no confirmation was visible at the time of the check. Review the list before repeating the action. The client never replays a queued offline write.
- `/me/preferences` stores allowlisted fields per user and dataset. A PATCH supplies `values` and expected `versions` for the affected fields. Missing keys start at version zero. Lists are single fields. The server wakes only that user's sessions. Hiding a wallet changes the home view. It remains available to every household member and in the unfiltered balances. System language and color follow the local OS.
- On a writable server, due payments run at startup and once per minute in the server timezone. Each run catches up to 50 missed recurring periods per dataset; a longer backlog continues on the next minute. Set `TZ` to the household's IANA zone before enabling them. A recurring goal without an end date that uses a different wallet from the payment needs manual review. Check month-end and daylight-saving boundaries on representative data.

## Moving an existing household

**Export each device before installing the new client.** The client never opens existing device databases. A previous feed blocks automatic initialization. A device that never uploaded anything cannot be detected from the server. Do not let a new client initialize an empty destination intended for import.

1. Pause entry on every old client, including PWAs. Export each device's complete SQLite database with the old app. Keep the files private. Record the owner, device, build, transaction counts, wallet balances and date range. Include devices with disabled sync. Keep the previous server image and a separate complete copy of its stopped data directory including any historical folders and WebDAV archives. Do not reset the feed.
2. Rehearse on a **copy** of the server data directory. The tools below use an existing server with datasets and membership. Verify IDs with `SELECT dataset_id, user_id FROM dataset_members ORDER BY dataset_id, user_id` on that copy. Use original v48 or v49 files from this fork including the envelopes table. Convert incompatible files separately and verify them before proceeding.
3. From `server/` run the following with the Dart SDK and dependencies installed. The image equivalents are `/app/bin/migrate_ledger` and `/app/bin/ledger_backup`. The example uses dataset 1 and two members. Substitute actual IDs and paths. Repeat user IDs for multiple devices. The first export for each member supplies that person's approved settings from row 0 and their own settings row.

```sh
umask 077
dart run bin/migrate_ledger.dart /work/server-copy 1 \
  1=/work/phone.sqlite 1=/work/laptop.sqlite 2=/work/tablet.sqlite > /work/review.json
```

4. The dry run opens inputs read-only. The report contains sensitive financial rows. Compare `summary`, `profiles`, `versions` and the old files. In `decisions`, replace each null with one source from that key's `options`, such as `"transactions/abc": "device2"`. Device numbers follow argument order. A null **version** represents an explicit deletion. A missing row alone does not prove deletion. Compare legacy deletion logs, category limits, account transfers, goals, envelopes, subscriptions and attachment links with their owners. Preserve a record of decisions. Stop if an export is missing or a difference remains unexplained.
5. Use the same inputs in the same order. The tool checks the fingerprint and choices before importing. Repeating the same reviewed import is idempotent. A different import cannot overwrite an initialized ledger.

```sh
dart run bin/migrate_ledger.dart /work/server-copy 1 \
  1=/work/phone.sqlite 1=/work/laptop.sqlite 2=/work/tablet.sqlite \
  --apply=/work/review.json
```

6. Compare the printed balances and restored rows by wallet, currency and month. Check both legs of transfers and open sample attachments. **All three automatic payment switches are disabled by import.** Check pending dates before re-enabling them. Set any required rate overrides on the server. Verify that a backup restores on an independent installation.
7. For final cutover stop the old service and all input, take fresh copies and repeat the review and verification. Keep the original untouched. Run the migrated copy with `LEDGER_READ_ONLY=true`. This allows sign-in, session renewal, logout and reads, blocks financial writes and stops scheduled payments. It still permits server maintenance such as expired session cleanup. Update all clients and refresh installed PWAs. Check both members and both screen layouts. The legacy push, pull and reset routes return 410 for initialized ledgers.
8. Only after reconciliation restart with `LEDGER_READ_ONLY=false`. Verify one shared edit and one private setting from three sessions. Never run both systems for the same family. Before new writes the old image and untouched volume can be restored together. After new writes preserve the latest database and reconcile confirmed commands before any rollback.

## Upgrading to schema 8

The first start of 3.0 merges every note into its title, moves attachment links into their own table and raises each household's revision, so open apps take the new data. Recently deleted transactions are converted too. Before that the whole database is copied to `DATA_DIR/db-before-v8.sqlite`. To return to 2.x, stop the server, put that file back as `db.sqlite` (removing `db.sqlite-wal` and `db.sqlite-shm`) and start the old image; anything recorded since is lost. The copy holds credentials like the original. Delete it once you no longer need a way back.

## Backups in the app

Open **Settings → Backups, Import & Export**. The page has separate **Backups**, **SQL**, and **CSV** sections. Export downloads a Cashew `.sql` file under **SQL**. It is a binary SQLite database in this fork's v49 format. Each export and backup requests a fresh household snapshot from the server. It includes the twelve financial tables and the signed-in user's synced display preferences. Keep these files private. Attachment references are included, while attachment files, other profiles, account credentials, exchange rates and the server journal are excluded.

**Backup** writes a dated `.sqlite` file to the user's private server folder. **Restore** lists stored copies for recovery. **Manage backups** lets you download or delete files. Automatic copies are enabled by default and run once a day. The app checks at startup on that device; files accumulate until removed.

To restore a local Cashew file, use **Import Cashew Data File**. Both local and stored copies accept SQLite schemas 46–49. The app reads a separate image and shows counts for accounts, transactions, categories and envelopes before confirmation. A v46 file without envelopes restores an empty plan. The app interprets v47 envelope amounts in the backup’s selected account or its only account.

Older installations allowed references to deleted records. The preview reports cleared optional references, temporary names for missing categories and skipped limits whose budget is gone. For an unresolved account, select an account in the same currency or cancel. Amounts are never converted. The original file is unchanged.

In a shared household the app offers restore only to administrators. It saves and verifies a safety copy on the user's own server. A single revision-checked command replaces the household finances and disables automatic payments. If the revision changed, review a fresh preview. Existing user preferences remain in place. Verify balances, linked files and future payments before resuming automation. For an initial migration with multiple sources use the reconciliation steps above.

## Archives and recovery

Use absolute paths and new destination directories. Stop writers during standalone backup, replay and restore. Keep archives on protected storage outside the data directory. They include the complete server database, credentials, journal, attachments and legacy backups.

```sh
dart run bin/ledger_backup.dart backup /work/server-copy /archives/snapshot-01
dart run bin/ledger_backup.dart restore /archives/snapshot-01 /work/restored
dart run bin/ledger_backup.dart replay /work/newer-copy /work/restored 1
```

Restore verifies the SHA-256 manifest and refuses an existing destination. Replay is optional. It requires a newer, intact journal with the same baseline and continuous revisions. Repeat per dataset. The upgrade to schema 8 leaves a marker in the journal, and commands cannot be replayed across it: take an archive before and after that upgrade. It recovers financial commands only. Reconcile newer files, profile changes, user accounts and exchange rates separately. Confirm balances, schedules and receipts in read-only mode before swapping directories. A journal on a lost disk cannot recover later writes.

For automatic snapshots add a separate mount and environment variable to the Compose service. An example override for a host with protected storage mounted at `/mnt/cashew-archives` follows.

```yaml
services:
  app:
    volumes:
      - /mnt/cashew-archives:/archives
    environment:
      LEDGER_BACKUP_DIR: /archives
      TZ: Europe/Belgrade
```

A writable server with that setting takes a snapshot at startup and every 24 hours. The operation is synchronous and can pause requests. Measure it with the expected volume. Configure retention and independent off-site copies, monitor free space and backup age, and alert on backup failures, API failures and elevated conflict rates. Measure restore time and acceptable data loss before relying on this schedule. No automatic rotation or continuous journal replication is included.

# Household commands and device refresh

The unit of agreement is a **committed household revision**. A transaction can change a wallet balance, both legs of a transfer or a related goal. Ordering each row by the writing device's clock could make devices agree on only part of a change. A single SQLite transaction lets the server validate the complete result.

## Reading the household

`GET /ledger?since=N&rateVersion=V` resolves the authenticated actor and dataset. The response always includes the user, financial revision, personal profile with field versions, household automation switches and rate version.

- Omit the query parameters for a complete snapshot. If the financial revision differs, return all nine tables, paid balances per wallet and up to 50 recently deleted transactions. A matching revision omits these sections on an initialized ledger. A new household with no previous feed always receives the empty snapshot at revision zero so the client can [create defaults](01-online-ledger.md#first-connection).
- If the rate version differs, include effective rates, overrides and fetch time. A new rate or [personal setting](06-shared-household-data.md) can arrive without a financial change.
- Replacing a snapshot in Flutter must never send the rows back as edits. Reject obsolete responses. A server revision below the requested revision requires reconnection and a fresh snapshot.

The [server schema](../server/lib/src/ledger/schema.dart) and [Flutter projection](../app/lib/database/onlineProjection.dart) agree on these tables.

| Rows | Purpose |
|---|---|
| `wallets`, `transactions` | Accounts, transfers, income, spending and scheduled entries |
| `categories`, `associated_titles`, `scanner_templates` | Classification, title suggestions and parsing rules |
| `budgets`, `category_budget_limits`, `category_envelopes`, `objectives` | Spending limits, monthly plans, goals and loans |

## Writing a change

1. The client serializes commands. Drift collects affected keys inside the pending transaction. Nested savepoints contribute to the outer command. Replacing the projection bypasses publication.
2. `POST /ledger/commands` carries a new `requestId`, expected `revision`, a `changes` list and optional `automation`. Each item supplies `table`, `id` and a complete `row` or `delete: true`. A settings-only automation command can have an empty list.
3. The server opens a transaction, checks the request identity and revision, validates fields and core references, and requires at least one wallet. Deletes of transactions preserve their previous rows for recovery. Recreating a transaction removes its trash entry.
4. The financial rows, automation changes, journal entry and revision advance together. The server returns the committed revision and paid balances. Only after acknowledgement may the client commit the provisional view.

The [ledger store](../server/lib/src/ledger/store.dart) keys request identity by dataset, actor and request ID. An identical retry returns the original revision. Reusing an ID for different content or submitting a stale revision returns `409`. Even unrelated financial edits can conflict. The losing user reviews a fresh version. There is no last-writer-wins merge.

If acknowledgement is lost, the client keeps only the pending ID for this server and account. On reconnect it queries `GET /ledger/commands/<id>` and reloads the snapshot. A null revision means the server has no visible confirmation at that point. Never send the financial edit again automatically. See [connection states](01-online-ledger.md#what-the-user-sees).

## Keeping devices current

The first message on `/sync-stream` carries the session token. The server replies with `ready` or closes with code 4001. A `changed` message contains no financial or profile data. Household commits wake the dataset. Profile writes wake only the user's sessions. The client refreshes over authenticated HTTP.

The writing device receives its own `changed` message too, usually before the reply to its write. The client holds refreshes until that reply arrives. Otherwise it would still name the old revision, download the full snapshot and rebuild the whole app during the form's closing animation. A snapshot redraws through database streams. Only changed settings or rates rebuild the app. On native platforms SQLite and large JSON decoding run outside the UI isolate. The web build has no such isolate, so another member's edit still loads on its main thread.

The active client also checks every five seconds and on resume. Lost or repeated notifications are harmless because the snapshot is versioned. The interval is a polling schedule, not a delivery guarantee. The [socket registries](../server/lib/src/sync/sync_hub.dart) live in one process. Run one server per data directory.

## Amounts and automation

Server balances sum paid amounts per wallet using their decimal representations. Flutter still uses floating point for input, conversion and derived reports. Compare like currencies, periods, time zones and filters when checking two screens.

On a writable instance, the [scheduler](../server/lib/src/ledger/schedule.dart) runs at startup and once a minute in the server time zone. It respects shared switches for upcoming, subscription and repetitive payments. A due occurrence and its deterministic successor belong to one command. At each run it catches up to 50 missed recurring periods per dataset; older daily series continue on the next minute. An open-ended recurring goal in another wallet needs manual review. A restore that changes finances disables all three switches.

## Migration and previous decisions

A dataset with legacy feed state and no ledger returns `409 migration_required` on normal ledger access. Follow the [initial migration procedure](10-backups-and-recovery.md#initial-migration). After initialization, legacy `POST /sync/push`, `GET /sync/pull` and `POST /sync/reset` return `410 upgrade_required` on a writable server. There is no Reset Sync button or live cursor to rewind.

The [Stage 2 record](history/04-stage-2-instant-sync.md) retains the converter analysis, cursor races and reverted WebSocket attempt. One regression let a peer edit between restore and refresh. The current restore binds confirmation to the previewed revision, including the interval spent saving the safety copy.

## Acceptance

- [x] [Ledger tests](../server/test/ledger_test.dart) cover failed transfers, duplicate requests, competing edits, rate-only changes, isolation, migration, a due subscription and catch-up after downtime.
- [x] [Projection tests](../app/test/online_projection_test.dart) cover batching, rollback and snapshot replacement without an echo.
- [x] [Session tests](../app/test/online_session_test.dart) cover independent sessions, a remote amount change, trash, a stale restore and a stopped server.
- [ ] Measure refresh and full-snapshot costs on representative histories. Verify month-end, time changes and lost socket notifications on real devices.

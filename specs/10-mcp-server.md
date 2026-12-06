# MCP endpoint — agents read and write the household's budget

Lets an AI agent on another machine read and change a household's transactions, wallets,
categories and budgets over the Model Context Protocol. An agent's change reaches every phone and
browser the same way a change from another device does: through the change feed and the WebSocket
wake-up. Read `04-stage-2-instant-sync.md` and `docs/server/sync.md` first; this spec adds a
second writer to that feed and changes nothing about how devices sync.

## Status (last updated 2026-12-06)

Implemented 2026-12-04 on `feat/mcp-server-budget-access`. Agent checks pass; the owner's acceptance
pass is outstanding. Extended 2026-12-06 (issue #5) with the tools an agent needs to set up a
household on its own: balances, transfers, envelopes, budgets, wallet and category edits, repeating
transactions — see "Transfers, corrections and plans".

### Server (`/server`)
- [x] `/sync/push`'s write loop lifted into one function that both `/sync/push` and the MCP call
- [x] v6 migration: `api_tokens`
- [x] `GET/POST/DELETE /auth/me/tokens` (session auth, caller's own tokens only)
- [x] `POST /mcp` (plus `405` for `GET`/`DELETE /mcp`), hand-written JSON-RPC subset
- [x] Read tools, write tools, read-only enforcement
- [x] Tests: payload contract, write path (seq, LWW, wake-up), auth
- [x] `docs/server/mcp.md`, `docs/server/api.md`, `docs/server/database.md`, `docs/server/auth.md`
- [x] `tzdata` in the runtime image, `TZ` passed by both compose files

### App (`/app`)
- [x] "Agent access" screen on the account page: list, create (name, read-only switch, token shown
  once with a copy button), revoke. Translated into all 8 locales
- [x] Contract test that writes the app-side fixture and seeded rows, and applies the server's
  payloads through `processSyncLogs`

### Not done
- [ ] Owner acceptance pass — see "Acceptance criteria". Needs a real agent and a real phone.
- [ ] Owner acceptance pass for issue #5: an agent sets up a new wallet with its balance, pays a card
  from a bank wallet with `transfer`, and sets a monthly envelope, with no step in the app; a
  connected phone shows each within seconds.

## What the server actually holds (checked in code)

The handoff's premise holds. Evidence:

- **No copy of the app's database.** `server/lib/src/database.dart` has `users`, `sessions`,
  `datasets`, `dataset_members`, `sync_records`, `sync_state`, `exchange_rates`,
  `exchange_rate_overrides`. Budget data exists server-side only as `sync_records.payload`, one row
  per `(dataset_id, table_name, pk)`, newest version only.
- **Raw SQL into `sync_records` breaks sync silently.** `seq` comes from `_nextSeq` inside the
  push transaction; LWW, the equal-timestamp no-op and the two-minute clamp live in the push
  handler's loop; `syncHub.notify` runs only from that handler (`sync_routes.dart`). A row written
  around them gets no `seq` above the devices' cursors (pull is `seq > since`), so devices never
  see it, and no wake-up fires.
- **The feed is not the whole database.** See "Seeded rows".

So the MCP reads current state from `sync_records` and writes through the push handler's own code,
as one more device.

## Transport: Streamable HTTP on the existing server

`POST /mcp` on the same shelf router, same port, same container. Agents are on other machines, so
stdio is out; a separate service is out because `seq` allocation and `syncHub` are correct only
inside the one Dart process (`docs/server/sync.md`).

`GET /mcp` and `DELETE /mcp` answer `405`. They must be routed explicitly: anything the router
does not match falls through the `Cascade` to the SPA catch-all, which would answer a legacy
client's `GET` (its server-to-client SSE stream) with `index.html` and a `200`.

### Protocol revisions

Two revisions are in circulation (checked 2026-12-04): **2025-11-25** and earlier use an
`initialize` handshake; **2026-07-28** is stateless (no handshake, no sessions, per-request `_meta`
plus mirrored `MCP-Protocol-Version`/`Mcp-Method`/`Mcp-Name` headers). Claude Code defaults to
2026-07-28 and falls back; Cursor speaks 2025-11-25 only.

**Both eras are served from the one endpoint** (DECISION 1), told apart by the
`MCP-Protocol-Version` header:

- **2026-07-28** (header present and equal to it): validate the header against `_meta`
  `io.modelcontextprotocol/protocolVersion`, `Mcp-Method` against `method`, and `Mcp-Name` against
  `params.name` on `tools/call`; a mismatch or missing header is `400` with `-32020`
  (`HeaderMismatch`). Answer `server/discover`. An unknown method is `404` with `-32601`.
- **2025-03-26 through 2025-11-25** (header absent, or one of those): served statelessly. Answer
  `initialize` with the client's version if supported, else 2025-11-25; never mint
  `Mcp-Session-Id`; answer notifications with `202`.
- Any other version: `400` with `UnsupportedProtocolVersionError` listing the supported ones.

Every response is `application/json`, never SSE: no tool needs streaming. The tools themselves are
the same in both eras; only the envelope differs.

### Library: hand-written, not `dart_mcp`

`dart_mcp` (dart-lang/ai) was checked at 0.5.2 (stable) and 0.6.0-beta.0 (2026-11-18):

- 0.5.2 has no Streamable HTTP server at all.
- 0.6.0-beta.0's `handleStreamableHttpRequest` takes a `dart:io` `HttpRequest`, not a shelf
  `Request`, so it cannot sit on the router; it would need `bin/server.dart` to stop using
  `shelf_io.serve` and dispatch raw `HttpRequest`s itself.
- It speaks **only** 2026-07-28 (`_supportedVersions = {ProtocolVersion.v2026_07_28}`) and its
  changelog says the legacy session routes "land as a separate change". Every 2025-11-25 client,
  Cursor included, would be refused.
- It is a pre-release with a breaking change already queued in `0.6.0-wip`.

The subset this endpoint needs is six JSON-RPC methods (`initialize`, `notifications/initialized`,
`ping`, `server/discover`, `tools/list`, `tools/call`) over a plain POST with a JSON reply, plus the
2026-07-28 header checks: no streaming, sessions or server-to-client requests. Hand-written, in
`server/lib/src/mcp/`. Revisit when `dart_mcp` ships a stable release serving both revisions on a
shelf-compatible API.

## Auth: per-user API tokens

Session tokens are for devices: 30-day sliding expiry, refreshed by the sync cycle. An agent needs
a credential that lasts until revoked and that can be limited to reading.

```sql
CREATE TABLE api_tokens (
  id           INTEGER PRIMARY KEY,
  user_id      INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name         TEXT    NOT NULL,          -- "claude on laptop"
  token_hash   TEXT    NOT NULL UNIQUE,   -- sha256, like sessions
  can_write    INTEGER NOT NULL,          -- 0 = read-only
  created_at   INTEGER NOT NULL,
  last_used_at INTEGER
);
```

- Format `cmcp_<43 base64url chars>` (32 random bytes, same generator as sessions). The prefix
  makes a leaked token greppable and keeps it visibly distinct from a session token.
- **Only `/mcp` accepts API tokens, and `/mcp` accepts only API tokens.** `requireAuth` is not
  touched: an agent token cannot reach `/sync/reset`, `/backup`, `/admin` or the WebSocket.
- **Owned by a user, scoped by that user's dataset, resolved per request** with the same
  `LEFT JOIN dataset_members` that `AuthService.authenticate` uses (`_datasetColumns`,
  `_userFromRow`). Never `datasetId == userId`. Deleting the user cascades their tokens.
- No expiry; revocation is a `DELETE`. A password change or admin reset revokes them too
  (`revokeAllSessions`), so a token minted with a stolen password does not outlive it.
  `last_used_at` is written at most once a minute per token.
- `is_admin` is irrelevant here; the MCP exposes no administration.
- Created, listed and revoked by the signed-in user, for their own account only (DECISION 2):
  `GET /auth/me/tokens` → `[{id, name, canWrite, createdAt, lastUsedAt}]`;
  `POST /auth/me/tokens` `{name, canWrite}` → `201 {token, id, …}`, the raw token returned exactly
  once; `DELETE /auth/me/tokens/<id>` → `204`, `404` if it is not the caller's. On the existing
  session-authenticated account router, so an API token cannot mint or revoke tokens.
  The app screen on the account page drives these.
- Treat the endpoint as exposed: `Origin` present and not same-origin → `403` (the MCP spec's
  DNS-rebinding rule); request body capped at 1 MiB → `413`; bad or missing token → `401` with
  `WWW-Authenticate: Bearer`. No rate limit: a token is 256 random bits and checking one is a hash
  lookup, not bcrypt.

## Reading: current state from `sync_records`

`SELECT pk, payload FROM sync_records WHERE dataset_id = ? AND table_name = ? AND deleted = 0`,
filtered with `json_extract` where it narrows the scan (transaction date range, wallet, category),
decoded in Dart for the rest. No materialized cache: a household's feed is tens of thousands of rows
at most, and a cache would be a second copy of the state that has to follow resets and pushes.
Measured on 20,000 transactions in an in-memory database (2026-12-04): a one-month
`query_transactions` 24 ms, a full-text one over everything 73 ms, a three-year `spending_summary`
66 ms. Reconsider a cache only if a real household passes ~200 ms.

The view is exactly what the feed holds. During the window after a Reset Sync, before devices have
re-pushed, the agent sees an empty or partial household. That is the feed's state, not a bug, and
`docs/server/mcp.md` says so.

### Seeded rows (trap 1)

Confirmed in code: `initializeDefaultDatabase()` creates wallet `"0"` and categories `"1"`–`"11"`
with `dateTimeModified = DateTime(0)`, and the push cursor starts at `DateTime(0) + 1 ms`
(`oldestPushCursor`, `liveSyncClient.dart`), so they are never pushed by themselves.

But they do not stay out for long: `createOrUpdateTransaction` (`tables.dart`) re-saves the
transaction's category and subcategory with `dateTimeModified = now` ("we still need this
category! - for syncing"). **Any default category that has ever had a transaction filed against it
in the app is in the feed.** What is missing is: categories never used, and wallet `"0"` unless it
was edited (nothing bumps wallets).

Handling:

- **Seed definitions ship with the server, generated from the app.** The app contract test runs
  `defaultCategories()` and `defaultWallet()` with English strings and writes them to
  `server/lib/src/mcp/seeded_rows.dart`; the same test fails if the checked-in file is stale. No
  hand-written second copy.
- **Reads** overlay the feed on the seeds: a feed row wins, a feed tombstone hides the seed. Listed
  rows carry `"source": "feed" | "default"`.
- **Wallet `"0"` from the seed has no currency** (the app takes it from the device's locale) and is
  listed with `currency: null`. The MCP never writes it.
- **Writing a transaction against a seed-only category pushes that category** in the same write,
  as the app does the first time it files against one. The pushed row is the seed with its English
  name and `dateTimeModified = now`, so devices replace their locally-named copy with the English
  one — what already happens when an English-language device first uses it (DECISION 3).
- Categories already in the feed are **not** re-pushed. The app bumps them on every save; doing so
  here could overwrite a category edit a phone has made offline and not yet pushed.

## Payload format (trap 2)

Payloads are Drift's generated `toJson()` (`tables.g.dart`) under the default serializer — checked:

| Thing | Encoding |
|---|---|
| Table name | `UpdateLogType.<X>.name`: `Transaction`, `TransactionCategory`, `TransactionWallet`, `Budget`, `CategoryEnvelope`, … Deletes use `DeleteLogType.<X>.name`. |
| Keys | camelCase getter names, every column present, explicit `null`s |
| PK | text; uuid v4 for new rows (`clientDefault(() => uuid.v4())`); `"0"`–`"11"` for seeds; envelopes `"<categoryPk>:<yyyy-MM>"` |
| `DateTime` | epoch **milliseconds** (int), interpreted in the device's local zone; the MCP truncates every one to a whole second, because Drift stores seconds and a device re-sending the row must send what the feed holds |
| `real` (`amount`) | JSON double |
| enum (`intEnum`) | index int: `TransactionSpecialType` upcoming=0, subscription=1, repetitive=2, credit=3, debt=4; `BudgetReoccurence` custom=0 … yearly=4 |
| list columns | JSON arrays (`JsonTypeConverter2` converters) |

**Sign.** `addTransactionPage.dart` stores income as `abs(amount)` and expense as `-abs(amount)`,
with `income` set to match. `createOrUpdateTransaction` forces `credit` negative/expense and `debt`
positive/income. The MCP takes a positive amount plus a direction and applies the same rule.

**`dateTimeModified` in the payload must equal the change's `modifiedAt`.** Devices apply a row
with `processSyncLogs`, which guards on the *feed's* timestamp but writes the *payload's*
`dateTimeModified` into the local row; a mismatch leaves the device holding a timestamp the feed
does not, and LWW then misjudges the next edit.

**New-transaction fields** mirror `createTransaction()` in `addTransactionPage.dart`: `paid` and
`skipPaid` are `true` for an ordinary transaction and `false` for `upcoming`; `methodAdded`,
`shared*`, `objective*`, `pairedTransactionFk`, `budgetFksExclude` null; `note` `""`.
Categories mirror `addCategoryPage.dart`: `order` = number of siblings, `methodAdded` null. Wallets
mirror `addWalletPage.dart`: `decimals` 2, `homePageWidgetDisplay` =
`defaultWalletHomePageWidgetDisplay` (`[0, 1]` in JSON), `order` = one past the highest.

**What a device silently drops**, and the MCP therefore refuses up front:

- an unreadable payload — skipped and counted on every device (`sync-client.md`);
- a transaction whose `categoryFk` is not a main category the device has — repaired if it names a
  subcategory, otherwise **deleted locally on every app start** by `deleteWanderingTransactions`
  (no tombstone, so the feed keeps it and the agent would see a transaction no phone shows). The MCP
  swaps a subcategory into `subCategoryFk` like `createOrUpdateTransaction`, requires
  `subCategoryFk`'s parent to be `categoryFk`, and requires the category to exist (feed or seed,
  not tombstoned). A seed-only category is pushed in the same write, so it arrives with the
  transaction.

### Contract tests

Two checked-in fixtures, each written by one side and read by the other:

- `server/test/fixtures/app_payloads.json` — written by the app test from real data classes
  (expense, income, upcoming, subcategorised transaction, main and sub category, wallet, budget,
  envelope) via `toJson()`. The server test reads every row with the MCP's readers, and asserts the
  MCP's builders produce the **same keys in the same order with the same JSON types** for each
  table.
- `server/test/fixtures/mcp_payloads.json` — written by the server test from the MCP's builders.
  The app test decodes each with `X.fromJson`, asserts `jsonEncode(fromJson(p).toJson())` is
  byte-identical to `jsonEncode(p)` (so a device's re-push is the feed's equal-payload no-op, not a
  conflict), then applies them through `processSyncLogs` into an in-memory database and runs
  `deleteWanderingTransactions`, asserting the transaction survives.

Each side fails when its own fixture is stale (regenerate with `UPDATE_FIXTURES=1`).

## Writing: through the push code, as a device

- The body of the `/sync/push` loop — `_nextSeq`, LWW, the clamp, `appliedCount`, and
  `syncHub.notify` when `appliedCount > 0` — moves verbatim into
  `applyChanges(db, datasetId, deviceId, changes, serverTime)` in `sync/sync_routes.dart`.
  `/sync/push` calls it
  and keeps its HTTP shape; the MCP calls it. No copy.
- `deviceId` is `mcp:<tokenId>`, so `sync_records.device_id` records which token wrote what.
- `modifiedAt = max(now, stored.modified_at + 1)`, rounded up to a whole second. A device may have
  stored a timestamp up to two minutes ahead (the clamp's allowance); a plain `now` would then lose
  LWW and the agent's edit would vanish as a "conflict". The payload's `dateTimeModified` is set to
  the same value.
- Read-modify-write (edit, the seed push) runs synchronously from the read to `applyChanges`'
  `COMMIT` with no `await`, which is what makes it atomic against a concurrent `/sync/push` — the
  same single-isolate argument `_nextSeq` relies on.
- A write tool returns only after `applyChanges` returns, i.e. after the wake-up was sent. A write
  that loses LWW anyway is reported to the agent as an error, not as success.

### Excluded tables (trap 3)

The sync client's table list is `_collectLocalChanges` in `liveSyncClient.dart`, with
`AppSettings` row 0 excluded inside `getAllNewAppSettings` and the other `AppSetting` rows being one
member's view preferences. The MCP does not mirror that list. It has its own, smaller **allow-list
of tables it has tools for** — reads `Transaction`, `TransactionCategory`, `TransactionWallet`,
`Budget`, `CategoryEnvelope`; writes the same five —
and there is no generic "write this payload" tool, so `AppSetting`, `ScannerTemplate`,
`TransactionAssociatedTitle`, `Objective` and `CategoryBudgetLimit` are unreachable by
construction. The table-name strings are pinned to the app's enums by the contract fixtures.

### Deletes (trap 6)

`deleteTransaction` writes a `DeleteLogType.Transaction` tombstone; a device applies it as
`DELETE … WHERE pk = ? AND dateTimeModified < tombstone time`. The MCP's `delete_transaction` pushes
the same: `deleted: true`, `payload: null`, table `Transaction`.

Not exposed: deleting categories or wallets. In the app those cascade — `deleteCategory` deletes the
category's transactions, titles, limits and envelopes, unassigns subcategories and reorders siblings
— and reproducing that server-side is a second implementation of app logic.

`update_transaction` and `delete_transaction` refuse transactions in category `"0"` or with a
`pairedTransactionFk`: those are transfers and balance corrections, created in pairs by
`addWalletPage.dart`, and changing one side leaves the other wrong. They have their own tools that
change both sides together (next section).

## Transfers, corrections and plans (issue #5)

Every one is built field for field from the app function named, through the same `applyChanges`.

- **Category `"0"` travels with the first row filed in it.** `initializeBalanceCorrectionCategory`
  creates it on a device the first time one is needed, so the feed may not have it. When it is
  absent (or tombstoned), the first correction or transfer pushes it — English name "Balance
  Correction", `0xff607d8b`, `charts.png`, `order` = number of categories — the same way seeded
  categories travel (DECISION 3). Once in the feed it is never re-pushed.
- **Second 30 / 31.** `createOrUpdateTransaction` moves a category `"0"` row to second 30 of its
  minute when negative and 31 when positive. A device applying a pulled row does not run that, so the
  MCP writes the row already moved. It is what keeps a transfer's two sides within the one-second
  window `getCloselyRelatedBalanceCorrectionTransaction` falls back on.
- **`correct_wallet_balance`** — `correctWalletBalance`/`createCorrectionTransaction`: one category
  `"0"` row for the difference, no pairing, `paid: true`, `skipPaid: false`, note
  `"Updated Total Balance\n<wallet>: <new total> <CURRENCY>"`. Takes `newBalance` *or* a signed
  `difference`, because the balance it subtracts from is only as fresh as what devices have pushed;
  the agent can work from a number it already checked.
- **`transfer`** — `TransferBalancePopup.transferBalance`: the receiving side at `date + 1s`, then the
  paying side with `pairedTransactionFk` = the receiving pk. Same-currency only: the app converts
  with each device's own rates (`getAmountRatioWalletTransferTo/From`), which the server does not
  have. The default wallet `"0"` before a device has pushed it has no known currency, so it is
  refused too. `upcoming: true` makes both sides `upcoming` and unpaid; `markUpcomingAsPaid` marks
  each overdue upcoming row on its own and `markAsPaid` follows the pairing, so a scheduled pair is
  paid as a pair.
- **`update_transfer` / `delete_transfer`** take either side's pk and find the other the way
  `getCloselyRelatedBalanceCorrectionTransaction` does: the pairing in either direction, then a
  category `"0"` row of the opposite direction and same type within a second (transfers older app
  versions saved unpaired). Amount, date and `paid` change both sides, name and note only the side
  given — `updateCloselyRelatedBalanceTransfer`. A row with no other side is a balance correction:
  `delete_transfer` deletes it alone, `update_transfer` refuses it.
- **`set_envelope`** — `newCategoryEnvelope`: row `"<categoryPk>:<yyyy-MM>"`, `periodStart` the
  month's first day at local midnight, `walletFk` the wallet whose currency the amount is in
  (required, as the app requires it). Main categories only, never `"0"` (`isEnvelopeEligible`).
- **`add_budget` / `update_budget`** — `createBudget()` in `addBudgetPage.dart`: pinned,
  `budgetTransactionFilters: [defaultBudgetTransactionFilters]`, starting on the first of the month,
  `order` = number of budgets. `limitBudgetPeriod`'s caps are refused rather than clamped, and a
  `custom` budget needs an `endDate`.
- **`update_wallet`** changes name and decimals, never currency. The seed-only default wallet is
  refused: its currency is `null` here, and writing the row would erase the device's.
- **`update_category`** changes name, colour and icon. A new colour on a main category is pushed to
  its subcategories too (`createOrUpdateCategory`); a subcategory has no colour of its own. Choosing
  an icon clears the emoji, as the category page does.
- **`list_wallets`** adds `balance`: the sum of paid rows per wallet, transfers and corrections
  included — `watchTotalOfWalletNoConversion` — rounded to the wallet's decimals.
- **`add_transaction`** takes `type: "subscription" | "repetitive"` with `periodLength`,
  `reoccurrence` and `endDate`, saved unpaid like the app's own (`createTransaction()`); the app
  creates the next occurrence when one is paid. `upcoming` stays for the instalment recipe.

## Tools

All take and return JSON; every tool validates its input and answers a bad argument with a tool
error the agent can read (`isError: true`), never a partial write. Dates in are ISO 8601; a bare date
means local midnight in the server's zone (DECISION 4). Dates out are ISO 8601 with offset. Amounts
out are signed as stored, with the wallet's currency.

| Tool | Token | Does |
|---|---|---|
| `list_wallets` | read | pk, name, currency, decimals, balance (sum of paid rows), source |
| `list_categories` | read | pk, name, income, mainCategoryPk, colour, iconName, source; category `"0"` flagged as transfers/corrections |
| `list_budgets` | read | upstream budgets (non-archived unless asked), and for a given month each category's envelope plan, resolved by carrying the nearest earlier month forward as `struct/categoryEnvelopes.dart` does |
| `query_transactions` | read | `from`, `to`, `walletPk`, `categoryPk` (matches category or subcategory), `text` (name/note, case-insensitive), `direction`, `includeUnpaid`; newest first; `limit` default 100, max 500 |
| `spending_summary` | read | totals for `[from, to)` grouped by category or wallet, **per currency** (no conversion); paid rows only; category `"0"` excluded |
| `add_transaction` | write | `name`, `amount` (> 0), `direction` (defaults to the category's `income`), `categoryPk`, `subCategoryPk?`, `walletPk`, `date?` (now), `note?`, `upcoming?`, or `type` (`subscription`/`repetitive`) with `periodLength?`, `reoccurrence?`, `endDate?` → pk |
| `update_transaction` | write | `pk` plus any field of `add_transaction` |
| `delete_transaction` | write | `pk` |
| `add_category` | write | `name`, `income`, `mainCategoryPk?`, `colour?`, `iconName?` → pk |
| `add_wallet` | write | `name`, `currency` (ISO 4217), `decimals?` → pk |
| `update_wallet` | write | `pk`, `name?`, `decimals?` |
| `update_category` | write | `pk`, `name?`, `colour?` (main categories; carried to subcategories), `iconName?` |
| `correct_wallet_balance` | write | `walletPk`, `newBalance` or `difference`, `date?`, `title?` → pk, difference, balance |
| `transfer` | write | `fromWalletPk`, `toWalletPk` (same currency), `amount`, `date?`, `title?`, `upcoming?` → pk (paying side), pairedPk |
| `update_transfer` | write | `pk` of either side, `amount?`, `date?`, `paid?` (both sides), `name?`, `note?` (that side) |
| `delete_transfer` | write | `pk` of either side of a transfer, or of a balance correction |
| `set_envelope` | write | `categoryPk` (main), `month` (`YYYY-MM`), `amount` (≥ 0), `walletPk` → pk |
| `add_budget` | write | `name`, `amount`, `walletPk`, `reoccurrence?`, `periodLength?`, `startDate?`, `endDate?` (custom), `categoryPks?`, `walletPks?` → pk |
| `update_budget` | write | `pk` plus any field of `add_budget` |

Read-only tokens do not see write tools in `tools/list`, and calling one is refused before any
database access. Tool annotations: reads `readOnlyHint`, `delete_transaction` and `delete_transfer`
`destructiveHint`.

No SQL tool. There is no relational view to point it at (the state is JSON blobs keyed by dataset),
and a query over `sync_records` would need its own sandbox to stay inside one dataset. The typed
query tools cover the questions an agent asks.

## Installments (taksit)

No new feature. An `n`-installment card purchase is recorded as `n` `add_transaction` calls with
`upcoming: true`, one per month on the card's billing day, `amount` = total / `n` (the last one
absorbing rounding), named e.g. `"Laptop (3/6)"`, all on the card's wallet. That is what the app's
own "upcoming" type is for: each month counts in that month's spending, each can be edited or
skipped individually, and a device with **Automatically pay upcoming** on marks it paid when due.
The alternative — one `repetitive` monthly transaction with an `endDate` — makes the app generate the
next month only once the current one is marked paid, so future months are invisible in summaries.

The recipe goes in the server's `instructions` string returned by `initialize`, so an agent learns
it without reading this file.

## Decisions (settled 2026-12-04 by the owner)

1. **Protocol revisions: both.** Legacy (2025-03-26 – 2025-11-25) and 2026-07-28 from the start.
2. **Token management: HTTP routes plus an app screen**, not a CLI, translated into all 8 locales
   like any other text.
3. **Seed-only category on first agent use: push the English default row** with the transaction.
4. **Bare dates: server-local midnight**, with `TZ` set in `docker-compose.yml` and `tzdata` added
   to the runtime image (the current `debian:bookworm-slim` image has no zone data, so `TZ` alone
   would silently mean UTC).

## Non-goals

- Deleting categories or wallets; transfers between currencies; objectives, scanner templates,
  titles, category limits, per-user view settings.
- Currency conversion in summaries.
- Any change to the app's tables, the sync client or `processSyncLogs`. The token screen is the
  only app code.
- A second process, a materialized copy of the data, or SSE streams.

## Acceptance criteria

Agent-checked:

- [ ] `cd server && dart analyze && dart test` clean; `cd app && flutter test test/<contract test>`
  passes; `api_docs_test` passes with `/mcp` documented.
- [ ] Tests show an MCP write: gets the next `seq`; wins LWW against a stored row up to two minutes
  ahead; is a no-op when a device re-pushes the same payload; fires `syncHub.notify` for that
  dataset and not for another; lands in the caller's dataset for a second household member.
- [ ] Tests show: a read-only token gets no write tools and is refused on calling one; a session
  token is refused on `/mcp`; an API token is refused on `/sync/*`; a revoked token is refused; a
  foreign `Origin` gets `403`; a 2026-07-28 request with a mismatched header gets `400`/`-32020`;
  token routes reject an API token and refuse to revoke another user's token.
- [ ] Both contract fixtures round-trip as described.
- [ ] `docker compose up --build` serves `/health` and answers both `initialize` and
  `server/discover` on `/mcp`.

Owner-checked:

- [ ] An MCP client on another machine connects with a token, lists wallets and categories, and
  adds a transaction.
- [ ] The transaction appears on a connected phone within a couple of seconds, with no manual sync.
- [ ] A read-only token cannot write.

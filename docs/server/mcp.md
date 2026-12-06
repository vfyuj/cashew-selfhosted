# MCP: AI agents read and write the budget

Files: `server/lib/src/mcp/` (`mcp_handler.dart` transport, `mcp_tools.dart` tools,
`budget_data.dart` reading and writing the feed, `seeded_rows.dart` generated). Route in
[api.md](api.md); tokens in [auth.md](auth.md#api-tokens).

`POST /mcp` speaks the Model Context Protocol so an agent on another machine can read and change a
household's wallets, categories, budgets and transactions. It runs inside the one server process —
it has to, for the same reason the feed does ([sync.md](sync.md)).

## There is no server-side copy of the budget

The server holds the change feed, not the app's database. So the MCP:

- **reads** current state from `sync_records` (`deleted = 0`, newest version per record), decoding
  each JSON payload; transaction queries narrow by `json_extract` on date and wallet first. No cache:
  a household's feed is small, and a cache would be a second copy to keep in step with pushes and
  resets.
- **writes** through `applyChanges` in `sync/sync_routes.dart` — the body of `/sync/push` — as one
  more device (`device_id = mcp:<tokenId>`). The write gets a `seq`, last-write-wins, the clamp, and
  the `syncHub` wake-up exactly as a phone's would, so it shows on every device within seconds.

What follows from reading the feed: the agent sees only what devices have pushed. A phone's offline
edits appear once it reconnects, and right after a Reset Sync the household looks empty until
devices re-upload.

## The defaults the feed does not have

Every device creates wallet `"0"` and categories `"1"`–`"11"` itself, stamped `DateTime(0)`, and
never pushes them (`docs/app/sync-client.md`, push cursor). A default *category* reaches the feed
the first time the app files a transaction under it (`createOrUpdateTransaction` re-saves the
category). One nobody has used is unknown to the feed.

`seeded_rows.dart` is those rows, **generated** by `app/test/mcp_contract_test.dart` from the app's
own `defaultCategories()`/`defaultWallet()` with English names; that test fails when it is stale.
Reads overlay it under the feed (a feed row or tombstone wins; listed rows say `"source"`). When an
agent files a transaction under a default category the feed lacks, the category row goes in the same
write, named in English — what an English-language device would push. The default wallet is never
written; its currency is unknown here (`null`) because devices take it from their locale.

## Payloads

Built field for field as the app's own pages build them, in Drift `toJson` order, so a device
decodes them with `fromJson` and, if it ever sends one back, sends identical bytes (a no-op push).

- Expense amounts are stored **negative**, income positive; tools take a positive amount and a
  `direction`. A credit stays expense and a debt income, as `createOrUpdateTransaction` pins them.
- Every DateTime is epoch milliseconds **truncated to a whole second** — Drift stores seconds, and a
  device that re-sends a row must send what the feed holds. `modifiedAt` is
  `max(now, stored + 1)` rounded up, so an edit wins against a device clock up to two minutes ahead,
  and the payload's `dateTimeModified` equals it.
- `categoryFk` must name a live **main** category; a subcategory is swapped into `subCategoryFk`.
  Anything else is refused, because `deleteWanderingTransactions` would delete the row on every
  device while the feed kept it.
- Bare dates are midnight in the server's zone, which `TZ` sets (`tzdata` is in the image).

The contract is pinned from both sides through `server/test/fixtures/`: `app_payloads.json` (app
writes, server checks its builders match key for key) and `mcp_payloads.json` (server writes from
real tool calls, app decodes, applies through `processSyncLogs`, and checks every row arrives
byte-identical and survives `deleteWanderingTransactions`). Regenerate both with
`UPDATE_FIXTURES=1`: app test first, then `dart test test/mcp_test.dart`, then the app test again.

## Tools

Reads: `list_wallets` (with each wallet's balance: the sum of its paid rows, transfers and corrections
included), `list_categories`, `list_budgets` (with each category's envelope plan for a month, carried
forward like `struct/categoryEnvelopes.dart`), `query_transactions`, `spending_summary` (paid only,
transfers excluded, per currency — nothing is converted). Writes: `add_transaction` (`upcoming: true`
for a future unpaid one, `type: subscription | repetitive` for a repeating one),
`update_transaction`, `delete_transaction` (the same tombstone the app records), `add_category`,
`update_category` (a main category's colour carries to its subcategories), `add_wallet`,
`update_wallet` (not currency, not the never-synced default wallet), `set_envelope`, `add_budget`,
`update_budget`.

Transfers and balance corrections — category `"0"` rows — have their own tools, because the app
creates them in pairs and `update_transaction`/`delete_transaction` refuse them:
`correct_wallet_balance` (one row for the difference), `transfer` (the receiving side a second after
the paying side, which points at it with `pairedTransactionFk`; same currency only, since only
devices have exchange rates), and `update_transfer`/`delete_transfer`, which find the other side by
the pairing or, for rows older app versions saved unpaired, by the second next to it. Each row is
written at second 30 (negative) or 31 (positive) of its minute, as `createOrUpdateTransaction` files
it. Category `"0"` itself is pushed, in English, with the first such row if the feed lacks it.

Not exposed: deleting categories or wallets (the app cascades those through transactions, limits
and envelopes), transfers between currencies,
and every other table — `AppSettings` (row 0 is device-local, other rows are one member's view
preferences), objectives, titles, scanner templates, category limits. There is no generic "write a
payload" tool, so those tables are unreachable by construction.

A read-only token does not see the write tools, and calling one is refused before any database
access. Installments: the `initialize`/`server/discover` instructions tell the agent to record *n*
upcoming transactions, one per month.

## Transport

One JSON-RPC message per POST, one JSON reply; no sessions, no SSE, `GET`/`DELETE` are `405`.

| `MCP-Protocol-Version` | Served as |
|---|---|
| `2026-07-28` | Stateless revision: `Mcp-Method`, `Mcp-Name` and `_meta` protocol version must match the body (`400`/`-32020`); `server/discover`; unknown method `404`/`-32601`. |
| absent, `2025-03-26`, `2025-06-18`, `2025-11-25` | `initialize` handshake answered statelessly — no `Mcp-Session-Id` is minted. |
| anything else | `400`/`-32022` with the supported list. |

An `Origin` header naming another host is `403` (the spec's DNS-rebinding rule); bodies over 1 MiB
are `413`; a missing, revoked or non-API token is `401` with `WWW-Authenticate: Bearer`.
Hand-written rather than `dart_mcp`, whose Streamable HTTP server needs a `dart:io` request and
speaks only 2026-07-28.

---

Why: `specs/10-mcp-server.md`.

# How it works now

Current-state reference, one page per module. **Open the page you need, not the set** — that is the
point of splitting them.

Two shelves, and they answer different questions:

- **`docs/` (here) — how it works now.** Read from code. If it disagrees with the code, it is a bug.
- **[`specs/`](../specs/README.md) — why it was decided, and what is planned.** Design intent,
  rejected alternatives, postmortems. If it describes something that is not built yet, that is normal.

Each page ends with a pointer into `specs/` for its reasoning. Nothing is documented twice: if a fact
belongs to another page, this one links it.

## Server

Start with the [online ledger, migration and recovery guide](server/ledger.md).
For the decisions behind the current behavior, see [online access](../specs/01-online-ledger.md), [commands and refresh](../specs/04-stage-2-instant-sync.md), [personal views](../specs/06-shared-household-data.md) and [backup compatibility](../specs/10-backups-and-recovery.md). Pages marked historical document the earlier implementation for migration work.

| Page | Open it when |
|---|---|
| [server/api.md](server/api.md) | You need the HTTP surface — every route, its auth level, its scope. Guarded by a test, so it cannot silently rot. |
| [server/sync.md](server/sync.md) | **Historical.** You are touching push/pull, sequence numbers, the wake-up socket, or Reset Sync. |
| [server/auth.md](server/auth.md) | Sessions, passwords, rate limiting, first-run setup, roles, provisioning. |
| [server/storage.md](server/storage.md) | **Historical.** Files on disk: the two namespaces, and why backups are scoped differently from attachments. |
| [server/database.md](server/database.md) | **Historical.** SQLite tables and migrations before server schema 6. |
| [server/rates.md](server/rates.md) | **Historical.** Currency rates: why the server holds them, and why they are instance-wide rather than per household. |

## App

| Page | Open it when |
|---|---|
| [app/database.md](app/database.md) | **Historical.** Anything near the Drift schema. Explains the upstream-compatibility invariant and the tables the fork owns. |
| [app/sync-client.md](app/sync-client.md) | **Historical.** The device side of sync: cursors, the cycle, triggers, rebootstrap. |
| [app/attachments.md](app/attachments.md) | Attaching files to transactions, authenticated preview, and why PDFs cannot currently open through the browser fallback. |
| [app/budgets.md](app/budgets.md) | Short: budgets are upstream's, unmodified. Read it to find out what used to be here and where it went. |
| [app/accounts.md](app/accounts.md) | Short: the page behind one account (pinned balance over its transactions) and how it differs from All Spending. |
| [app/envelopes.md](app/envelopes.md) | The monthly plan per category — the fork's own table, how a month resolves, and the one-shot conversion from the old envelope budgets. |
| [app/loans.md](app/loans.md) | How a loan is stored, what remains, when one counts as closed, paying it off or forgiving it. |
| [app/settings.md](app/settings.md) | Current personal preferences and the historical `AppSettings` sync rules. |

## Operations

Not in here — these are for the person running the server, and they live at the repo root:

- [`DEPLOYMENT.md`](../DEPLOYMENT.md) — deploying on a home server, upgrading, administrator bootstrap.
- [`RUNNING_LOCALLY.md`](../RUNNING_LOCALLY.md) — building and running the app locally to test a change.
- [`README.md`](../README.md) — what the fork is, and how someone installs it.
- [2.3.1 release notes](releases/v2.3.1.md) — the animation stutter fix.
- [2.3.0 release notes](releases/v2.3.0.md) — redesigned envelopes and cash flow, matching envelope totals.
- [2.2.1 release notes](releases/v2.2.1.md) — the Android system bar fix.
- [2.2.0 release notes](releases/v2.2.0.md) — the new home page defaults.
- [2.1.0 release notes](releases/v2.1.0.md) — the new account page.
- [2.0.0 release notes](releases/v2.0.0.md) — the upgrade warning, visible changes and operator checklist.

## Adding a page

Keep pages in the 60–200 line band. Finer than that and a reader pays for an index lookup plus
several reads to learn one thing; coarser and they load a module's worth of text to check one fact.
Add the row here at the same time, with a real "open it when" — an index nobody trusts sends people
back to reading the source.

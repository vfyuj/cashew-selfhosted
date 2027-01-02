# The connection to the household

`struct/liveSyncClient.dart` holds the session with the ledger, `struct/selfHostedClient.dart` the
requests, and `database/onlineProjection.dart` turns writes of the app into commands.

## Reading

`connectLedger` opens an empty in-memory database and fills it from `GET /ledger`. Later answers
replace the tables whose rows changed. The client asks again after a WebSocket notice, every five
seconds while the app is active, and when it comes back to the front.

## Writing

Every write inside one `database.transaction` is one command. `OnlineProjection` collects the changed
rows, sends them with the revision they were based on and each row as it was, and lets the local
transaction finish only after the server has agreed.

| Answer | Thrown | What the app does |
|---|---|---|
| Accepted | — | keeps the rows and takes the new balances |
| Somebody changed another row | — | the server accepts it; the app reloads |
| Somebody changed the same row | `WriteConflict` with both versions | the form asks which one to keep |
| The command is wrong | `WriteRefused` | the form stays open |
| Nothing was sent | `WriteNotSent` | the form stays open, "no connection" |
| The answer was lost | `WriteLost` | the app asks `GET /ledger/commands/<id>` once the connection is back, and only then lets the person repeat |

A command is never repeated without the person, and nothing waits in a queue.

## States

`ledgerState` is `checking`, `login`, `ready`, `offline`, `unknown`, `conflict` or `migration`. Once the
household has been shown, `offline` and `unknown` lie over the open screen (`ledgerKeepsScreen`).
Before that they have a page of their own (`ui/entry/entry.dart`).

---

The rules: [online ledger](../../specs/01-online-ledger.md),
[commands and refresh](../../specs/04-stage-2-instant-sync.md). The server's half:
[../server/ledger.md](../server/ledger.md).

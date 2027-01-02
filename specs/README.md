# Project specifications

These decisions describe the **online source build**. An installed release may still use the earlier change feed. Check the [migration guide](../docs/server/ledger.md) before upgrading a household with existing data. The [module index](../docs/README.md) and [HTTP reference](../docs/server/api.md) cover implementation details.

## Current decisions

| Spec | Use it to decide |
|---|---|
| [00 · Overview](00-overview.md) | What the fork owns, which data is shared and what stays out of scope |
| [01 · Online ledger](01-online-ledger.md) | When the app may open, what counts as saved and how to handle a lost connection |
| [03 · Self-hosted services](03-stage-1-kill-google.md) | Where files and services live, and which external dependencies were removed |
| [04 · Commands and refresh](04-stage-2-instant-sync.md) | How to change a balance, handle concurrent edits, run scheduled payments and update other devices |
| [05 · Accounts and administration](05-accounts-and-admin.md) | How first login, role changes and membership work |
| [06 · Shared finances and personal views](06-shared-household-data.md) | Which settings follow the user and how two members can see different home screens |
| [10 · Backups, migration and recovery](10-backups-and-recovery.md) | How to recover one household, reconcile old devices or restore an entire server |
| [11 · Redesign](11-redesign.md) | What version 3.0.0 changes in the interface and the household format, and which rules it replaces |

Checked criteria describe implemented behavior with the indicated evidence. Unchecked items still need verification. The [implementation plan](../IMPROVEMENT_PLAN.md) tracks longer-term goals, including per-record conflicts and server-side reports. The current client checks one financial revision per household and calculates some reports from the full snapshot.

## Delivery and history

- [02 · Foundations](02-stage-0-foundations.md) records the initial environment and packaging decisions.
- [07 · Versioning](07-versioning.md), [08 · Release notes](08-release-notes-style.md) and [09 · Releases](09-releases.md) cover numbering, communication and publication.
- [Backlog](backlog/README.md) distinguishes active proposals, completed work and superseded designs.
- The [snapshot transport](history/03-stage-1-kill-google.md) and [row feed and race analysis](history/04-stage-2-instant-sync.md) explain the old clients. Their acceptance criteria are historical. Old references to [local-first behavior](01-local-first-invariant.md) point to the decision that replaced it.

Update the relevant spec and its acceptance criteria when a decision changes. Keep runnable migration and recovery commands in the [operator guide](../docs/server/ledger.md).

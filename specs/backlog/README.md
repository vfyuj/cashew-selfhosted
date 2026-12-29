# Product backlog

These entries record requests and their outcomes. A proposal requires a separate decision before implementation. Refer to the [current specifications](../README.md) for runtime behavior, especially where an older entry describes offline work.

## Rules for new work

1. Financial reads require an authenticated [online ledger](../01-online-ledger.md). A new write must participate in the command, validation and confirmation flow.
2. If a financial table changes, check the [server and projection](../04-stage-2-instant-sync.md), migration, [portable files](../10-backups-and-recovery.md) and existing data together.
3. Decide whether each new setting belongs to the household, the user or the device. Add personal fields to both [profile allowlists](../06-shared-household-data.md#personal-interface).
4. Keep changes focused and test failure as well as success. The [former race analysis](../history/04-stage-2-instant-sync.md) explains why.

## Items

| ID | Title | Status | Blocked on |
|---|---|---|---|
| [BL-001](BL-001-category-locked-budgets.md) | Category budgets, percent-of-income entry, share-of-plan labels | **Superseded 2026-08-17** by Envelopes (1.2.0) — see `docs/app/envelopes.md` | — |
| [BL-002](BL-002-onboarding-create-main-account.md) | Onboarding rework: accounts, income, categories, envelope explainer, skippable steps | Earlier client only. Replaced by online bootstrap | — |
| [BL-003](BL-003-upstream-legacy-translations-and-docs.md) | Reminder: decide what to do with upstream-origin translations pipeline and in-app doc/policy links | §2A resolved by BL-007; §2B still open | §2B per-item decisions |
| [BL-004](BL-004-public-readme-for-selfhosted-deploy.md) | Public README.md for the GitHub repo describing self-hosted deployment | Implemented 2026-08-11 | — |
| [BL-005](BL-005-imap-receipt-scanning.md) | Receipt scanning over IMAP, replacing the deleted Gmail version | Not started | Web-vs-Android decision in §4 |
| [BL-006](BL-006-per-period-budget-amounts.md) | Per-period budget amounts, so changing a budget stops rewriting finished periods | **Superseded 2026-08-17** by Envelopes (1.2.0) — one row per month instead | — |
| [BL-007](BL-007-fork-owned-translations.md) | Fork-owned translations + in-app translation editor, dropping the last upstream dependency | **Implemented 2026-08-12**, needs owner acceptance pass | — |

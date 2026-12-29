# Shared household data and personal views

Two family members can enter expenses against the same accounts without sharing a login. The same person should recover their chosen layout on a second device. A different person should inherit the household's financial facts and start with their own preferences.

## Ownership

| Scope | Data | What an edit affects |
|---|---|---|
| Instance | Exchange rates and administrator overrides | Every dataset using the rate table. Rate versions change independently of the ledger. |
| Dataset | Nine financial tables, paid balances, recently removed transactions, command journal, payment switches and attachment files | Every member of that household |
| User and dataset | Allowlisted profile fields with individual versions | That user's sessions in that household, including a household of one |
| User | Account name, email and the server backup namespace | That account. A private backup can contain shared household finances. |
| Device or session | Server address, session, permissions, translation overrides and backup interval | The current installation. Backup configuration is further scoped to server, dataset and user. |

[Administration](05-accounts-and-admin.md#provisioning-and-membership) controls account management. Membership determines access to financial data. Every household member can edit shared rows. For independent finances, provision a separate dataset.

## Personal interface

- Home widget visibility and ordering have separate compact and full-screen values. The versions travel across devices. Different screen widths may select different layouts.
- Wallet order, selected account, hidden accounts, supported chart filters and periods follow the user. Hiding an account changes the home view. It remains available in account management, transactions and unfiltered balances. If the selected account no longer exists, the client selects an available wallet.
- Language, theme, accent preference, supported number and time formatting, and other allowlisted controls follow the user. A system-controlled choice can render differently on different operating systems.
- The home greeting uses the account display name until that person chooses a nickname. The nickname is a personal profile field, so it survives a restart and does not appear when another member signs in on the same device.
- In light mode the page background, canvas and Material surface are white, including grayscale and custom accents. Controls can still use the chosen accent. Dark mode retains its own palette.

The [Flutter field list](../app/lib/struct/perUserViewSettings.dart) and [server validator](../server/lib/src/ledger/preferences.dart) define supported fields. Change them together. Local translation overrides are independent of the selected language.

## Changing a preference

`GET /me/preferences` and the profile in `GET /ledger` return `values` and `versions`. A missing field starts at version zero. `PATCH /me/preferences` sends just the affected values and their expected versions. The server validates the entire patch before committing it. A stale field returns `409`. An unsupported name or invalid value returns `400`.

Two sessions can update different fields without competing for one profile revision. A list such as `homePageOrder` or `hiddenWalletPks` has one version for the entire list. Concurrent list changes require review. The server wakes only that user's sessions. Financial revisions and other members' profiles remain unchanged.

The three automatic payment switches change what the household will pay. They travel through [financial commands](04-stage-2-instant-sync.md#amounts-and-automation) and apply to everyone. [Interactive restore](10-backups-and-recovery.md#restoring-a-household) keeps each current profile, even when the file includes display settings from its creator.

## Earlier decisions

The [original household design](https://github.com/vfyuj/cashew-selfhosted/blob/f5b20e83b3c4b6665389f232c940b7a3ace1d6b6/specs/06-shared-household-data.md) records the earlier alternatives. Personal budgets and the rule summing subcategory budgets into a parent plan were withdrawn in 1.2.0. A hidden transaction would make a shared balance misleading. Budgets remain shared, and monthly envelopes have their own rows. An envelope takes its income or expense direction from its category. See [BL-001](backlog/BL-001-category-locked-budgets.md) and [BL-006](backlog/BL-006-per-period-budget-amounts.md) for the rejected storage designs.

## Acceptance

- [x] [Server tests](../server/test/ledger_test.dart) check independent profile versions, stale updates, unsupported fields and an isolated dataset.
- [x] [Session tests](../app/test/online_session_test.dart) check persisted layout and style choices, hidden accounts, separate profiles, and a shared transaction updated by another member.
- [x] [Theme tests](../app/test/light_theme_test.dart) cover white light surfaces with multiple accents and Material You settings, and ensure dark mode stays dark.
- [ ] Verify two members and three real sessions. Compare the same unfiltered wallet balance after a shared edit. Change language, accent, widget order and account visibility for one person. Confirm their other device receives the choices while the second member retains theirs.

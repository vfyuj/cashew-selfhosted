# Current personal settings

The signed-in app loads an allowlisted profile from `GET /ledger`. Each field has its own version under `GET /me/preferences`. An edit sends its expected version to `PATCH /me/preferences`; a stale edit is rejected and needs a refresh. The values belong to the user and dataset, so the same person sees their choices on another device while another member keeps their own layout.

The allowlist covers language, theme, accent, home sections, chart choices, hidden and selected accounts, account order, and the home greeting. The greeting defaults to the server account name. An edited nickname stays in the personal profile across restarts and account switches. Device settings such as the server address and session token are not profile fields. The three automatic payment switches belong to the household ledger and require a financial command.

Defaults are in [`defaultPreferences.dart`](../../app/lib/struct/defaultPreferences.dart) and are not stored on the server. A field the person never changed follows the app's current default, so changing a default also changes the home page of existing accounts. The home page starts with envelopes and the pie chart on, and pinned budgets and the spending graph off. Every home section with a period picker starts on the last 30 days, except overdue and upcoming: it stays on all time, because a window over past days would hide future transactions. The All Spending page has its own period, which still starts on all time.

The field list is in [`perUserViewSettings.dart`](../../app/lib/struct/perUserViewSettings.dart), with matching validation in [`preferences.dart`](../../server/lib/src/ledger/preferences.dart). The [online ledger guide](../server/ledger.md) covers connection and migration behavior; [personal views](../../specs/06-shared-household-data.md) explains the ownership decision.

---

> **Historical reference.** The rules below describe the previous local-first implementation and its `AppSettings` rows. They are retained for migration work.

## Previous settings and sync

File: `app/lib/struct/perUserViewSettings.dart`.

## The `AppSettings` table has two kinds of row

| Row | Contents | Synced |
|---|---|---|
| `0` | the whole shared-preferences blob written by `backupSettings()` — server URL, signed-in email, the cached copy of the server's rate table | **never** |
| `<userId>` | that member's view preferences, allow-listed keys only | yes |

**Row 0's exclusion from the change feed (`getAllNewAppSettings`) is the safety property that makes
syncing this table acceptable at all.** It carries the server URL and the signed-in email, neither of
which should travel to another person's device. A change here that syncs the table "consistently, all
rows" is a data leak, not a cleanup.

### The exchange rates used to be filed here, and that was a bug

Row 0 also holds a copy of the currency table, and for a long time that copy was the *only* one:
every device fetched the published feed itself, cached it here, and never shared it. Filed alongside
the server URL and the email as "obviously device-local" — but it is not the same kind of thing at
all. A URL and an email are **identity**. A rate is a **reading of shared data**, and two people
looking at one household have to read it the same way or their budgets stop reconciling. They
didn't: the same 18 950 ₽ transaction showed as 22 594 in one account and 22 837 in the other,
because the two devices had last launched days apart.

The table now comes from the server ([../server/rates.md](../server/rates.md)) and what sits in row 0
is a cache of that, so it is genuinely device-local again — it is a copy of something everyone
already agrees on, kept so an unreachable server does not blank the screen. The lesson worth keeping:
**"lives in `appStateSettings`" is not a reason to call something device-local.** Ask whether it is
identity or interpretation.

## What is allowed to travel

A short allow-list (`syncedViewSettingKeys`), not the whole settings map: hidden wallets, home-page
section order and visibility, the wallet switcher, and the selected account. Most of
`appStateSettings` is device-local (server URL, which platform's icons to draw) or account-wide, and
syncing it wholesale would move all of that too. **Add keys one at a time** — each
addition is a decision that the setting follows the person rather than the device.

**Note what this mechanism cannot do**, because it has been reached for and turned down twice: it has
no *household-wide* setting. Rows are keyed by user id, so a preference everyone sharing the data
should agree on has nowhere to live here. Two worked examples, and they went different ways:

- The envelope order wanted one order for the whole household, so it is `Categories.order`, an
  ordinary synced column, and not a setting at all. See [envelopes.md](envelopes.md).
- The currency table wanted one reading for the whole *deployment*, which is wider still than a
  household — so it went to the server instead of into any table. See
  [../server/rates.md](../server/rates.md).

The same shape rules out per-account order today for a different reason: a row only exists when the
signed-in profile shares a household (see below), so on a solo account these keys never leave the
device. Anything that must follow one person between their own phone and laptop, household or not,
needs that rule revisited first.

Shared preferences was not an option: it is per device, so a member's phone and laptop would never
agree. A column on `Wallets` was not either — unlike `Budgets`, `Wallets` has no dead column to
borrow, so it would have been the first deliberate break of the schema-identical invariant. A row in
a table that already exists costs neither.

## Only on shared accounts

A row exists only when the signed-in profile actually shares a household. On a solo account there is
nobody to differ from, so a synced row would be pure overhead — and it would start being pushed the
moment a second member joined, without anyone asking for it.

## Two details that look like noise and are not

- **`_applyingStoredViewSettings`.** `updateSettings` mirrors every allow-listed key into the
  member's row, which is right when a person changes something and wrong when the change arrived from
  their other device: keys apply one at a time, so each write would store a half-applied mixture
  under a fresh timestamp and push it back. It settles on its own, but the round trip is pointless,
  so it is suppressed.
- **Comparing values as encoded JSON.** These values include lists, and two equal lists are not `==`
  in Dart — a plain comparison reports every list-valued preference as changed on every sync.

A malformed row is logged and ignored rather than thrown: these are screen preferences, and they must
not stop the app starting or a sync completing.

`applyStoredViewSettings()` runs after a sync cycle applies an `AppSetting` change, so a preference
changed on this member's other device shows up without a restart.

## Translations

Not here — the fork's own 8 locales, the in-app editor and the merge tool are described in
`app/assets/translations/README.md`.

---

Why: `specs/06-shared-household-data.md` (per-user views),
`specs/backlog/BL-007-fork-owned-translations.md` (locales).

# Screens

The interface lives in `app/lib/ui/`. Calculations and commands are in `app/lib/struct/`, tables in
`app/lib/database/`. A screen never writes to the database by itself: it calls a command and shows the
result.

## Where things are

| Folder in `lib/ui/` | Screens |
|---|---|
| `shell.dart`, `side_nav.dart` | The frame: bottom bar on a phone, menu on a wide window, and `UiGo`, the one way to open any screen |
| `home/` | The deck of accounts, the home blocks, and choosing them |
| `record/` | Recording and editing a transaction, its regularity, account and files |
| `transactions/` | The month list, search, filters, actions on several at once |
| `accounts/` | The accounts list, one account on a phone and on a wide window, the primary account, fixing a balance |
| `categories/` | Categories and subcategories, merging, moving, archiving |
| `envelopes/` | The monthly plan, one envelope, entering a plan |
| `loans/`, `goals/`, `scheduled/`, `reports/`, `split/` | One section each |
| `more/` | The list of sections, own account, people, settings, backups, CSV, exchange rates, history, about, translations |
| `entry/` | Address, sign-in, first administrator, and every state without a connection |
| `parts/` | What screens are built from: sheets, cards, rows, buttons, keypad, month strip |

`theme.dart` holds every colour, size, text style and duration. A screen does not define its own.

## How a screen is put together

- **Three layers.** A black base, a light page on it, and sheets over both. `UiGo.layer` opens a page,
  `showUiSheet` a sheet, `showUiMenu` a list of actions, `askUi` a question with consequences.
- **A wide window** (from 1000 points) keeps the menu on the left. `UiPage` is the same widget on
  both: a layer on a phone, a page beside the menu on a wide window. A layer opened from a page
  stands on the right. A sheet comes up from the bottom at any width, in the middle of the window.
- **Data** comes from `Ledger.of(context)` (`ui/ledger.dart`): one immutable picture of the household,
  rebuilt when a table or a setting changes. Totals, loans, goals and plans are worked out there once,
  so two screens cannot disagree.
- **Saving** goes through `uiCommit` (a financial command) or `uiSetting` (a personal setting). Both
  report a failure and leave the form open. The record form also checks whether a lost answer had been
  saved after all before it offers to repeat.
- **Losing the connection** shows a strip over the open screen and blocks saving. It does not close
  anything.

## Entrances from outside

- **Links** (`struct/appLinks.dart`): `/addTransaction?amount=-12&category=Food` saves when the amount
  and category are known and opens the filled form otherwise. `/addTransactionRoute` always opens the
  form. `JSON={"transactions":[…]}` brings several.
- **Keyboard** (`struct/keyboardIntents.dart`), **notifications** (`struct/notifications.dart`), and, in
  an Android build only, quick actions, home screen widgets and reading notifications of other apps
  (`struct/notificationScanning.dart`). The last one has no screen for its templates: see
  [the redesign](../../specs/11-redesign.md#left-for-later).

## Tests and pictures

`app/test/ui/` draws the screens with an invented household. See
[checking a screen](../../specs/11-redesign.md#checking-a-screen).

---

Why: [the redesign](../../specs/11-redesign.md).

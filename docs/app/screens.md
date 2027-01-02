# Screens

The interface lives in `app/lib/ui/`. Calculations and commands are in `app/lib/struct/`, tables in
`app/lib/database/`. A screen never writes to the database by itself: it calls a command and shows the
result.

## Where things are

| Folder in `lib/ui/` | Screens |
|---|---|
| `shell.dart`, `side_nav.dart` | The frame: bottom bar on a phone, menu on a wide window, and `UiGo`, the one way to open any screen |
| `home/` | The deck of accounts, the home blocks, and choosing them |
| `record/` | Recording and editing a transaction, its type, account and files |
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
- **Sideways swipes** of a trackpad never reach the browser, which would leave the page: see the
  `wheel` listener in `web/index.html`. Flutter itself lets them through at the end of a row.
- **Data** comes from `Ledger.of(context)` (`ui/ledger.dart`): one immutable picture of the household,
  rebuilt when a table or a setting changes. Totals, loans, goals and plans are worked out there once,
  so two screens cannot disagree.
- **Saving** goes through `uiCommit` (a financial command) or `uiSetting` (a personal setting). Both
  report a failure and leave the form open. The record form also checks whether a lost answer had been
  saved after all before it offers to repeat.
- **Losing the connection** shows a strip over the open screen and blocks saving. It does not close
  anything.

## The record form

- **One form for every transaction.** An ordinary one, a planned one, a loan payment, a side of a
  transfer and a corrected balance all open in `RecordPage`, and each can get another category.
  Category, direction, account, type, loan and goal are separate choices in `RecordDraft`; none of them
  makes the transaction another kind of thing.
- **Expense, income or transfer** is a switch at the top, as in the original Cashew. Transfer is there only
  for a new transaction. The names are the same everywhere, in a loan and a corrected balance too.
  Changing it keeps what was typed. Turning a stored transfer around changes both sides, and a question
  says so.
- **Tags** under the sum hold the day, type, goal, loan and files. A tag with a value is white,
  one without is an outline.
- **Type** is one choice, as it is stored: ordinary, upcoming, subscription, repeating, lent, borrowed.
  A new subscription or repeating transaction counts at once and plans the next one
  (`startRepeating`); with a day ahead it waits for that day. Upcoming is not counted until it is paid. A
  day ahead makes an ordinary transaction upcoming.
- **A category brings its direction** until the direction was chosen by itself. In a loan, a transfer or
  a corrected balance another category never turns the money around.
- **A loan payment** is the same form, filled in with what is left and with the account and category of
  the last payment.
- **A new transfer** is filled in as a pair. A stored one opens as the side that was tapped. When its
  sum, day or category changed, saving asks whether to change the other side too
  (`RecordDraft.otherChange`). The sum is then converted at the usual rate. Account, title and goal
  belong to one side.
- **Deleting a transfer** asks about both sides too. A side that stays alone is a balance correction and
  can become an ordinary transaction. A planned transfer, and several selected at once, go whole.
- **A side of a transfer may have a category.** It then counts as an expense, or as income for the
  receiving side, in totals, reports and envelopes. It is still a transfer: the other side, payment and
  deletion follow the stored link, never the category. `Ledger.isPlainTransfer` is the question to ask
  when only moved money must be left out.
- **Some things belong to both sides** and are not asked about: how the transfer repeats, whether the
  money has moved, and the day of a transfer that is still planned.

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

# 11. Redesign (3.0.0)

The interface is rebuilt in `app/lib/ui/` and the old one is removed. The household ledger, its commands and the calculations stay; this spec lists what the redesign changes and the older rules it replaces.

## Decisions

1. **Minimal first.** Every screen shows one main action. Rare actions sit at the top, explanations only where an action has consequences.
2. **Three layers.** A black base, a light page with rounded bottom corners, and sheets that come up over the base. Four destinations at the bottom: Home, Transactions, Envelopes, More.
3. **One light theme.** No dark theme, accent colours, Material You, font, contrast or keypad layout settings. The palette is black, white, lilac, mint and peach; red marks overspending, destructive results and errors. Values live in `app/lib/ui/theme.dart`. Accounts are the exception: see [account colours](#account-colours).
4. **Accounts first.** Home opens with a deck of account cards. The other blocks are switched on and ordered per person, separately for phones and wide screens.
5. **The primary account is the first one.** It is chosen explicitly and its currency is used for every total. Opening an account in another currency converts nothing. Releasing it returns it to its earlier place. Sums in other currencies carry a small caption in the primary one, except on the page of an account, which stays in its own currency.
6. **A title is the note.** Notes merge into the title as `title — note`, without truncation. Attachments become records of their own instead of links inside text.
7. **Budgets are removed.** Goals stay and follow the look of loans. Envelopes remain the only monthly plan.
8. **Accounts can be archived**, for the whole household, like categories.
9. **A category's type can change.** Its transactions change with it, after a question that says so.
10. **Typed title suggestions are removed.** A category is chosen by its picture.
11. **Decimal places belong to a currency** and to a person. The default follows the exchange rate.
12. **Web app only.** Releases no longer include an APK. Functions that work only on Android stay in the code but are not offered where they do nothing.
13. **A failed save never closes a form.** The form waits, and the app finds out whether the command was recorded before repeating it.
14. **The app is called Keshew** and was created by Kesha. Inside the app nothing refers to the original Cashew; the GitHub README names it once, in the licence section. Its backups still import.
15. **The icon is the glass pig of the empty screens, on a gold coin.** `app/tool/make_icons.sh` makes every size. Where a background is required it is white, and black in Android's dark theme. A version without colour serves launchers with themed icons. This does not bring Material You into the app.
16. **Technical names stay**: the Dart package `cashew_selfhosted`, the Android id `com.selfhosted.cashew`, the image `ghcr.io/vfyuj/cashew-selfhosted` and the `CASHEW_*` settings. Changing them would break installed copies and running servers.
17. **The record form has no card.** The sum lies on the page, and everything optional is a tag below it: white when it has a value, an outline when it does not. Actions on a stored transaction are icons at the top. A single transaction cannot be duplicated; several selected ones can.
18. **The other side of a transfer never changes silently.** Banks keep fees and use their own rates, so the form asks whether to change, or delete, both sides or one.
19. **Every transaction is changed in one form and belongs to a category that can be changed**, as in the original Cashew. Loan payments, sides of a transfer and corrected balances have no forms of their own.
20. **A transfer can count as spending.** Topping up savings moves money between own accounts and is still a planned use of it, so a side of a transfer may have a category. Deleting that category leaves a plain transfer.
21. **The type is one choice**: ordinary, upcoming, subscription, repeating, lent, borrowed. Belonging to a loan with payments is a separate tag. The first payment of a subscription or a repeating transaction counts at once.
22. **“Balance correction” is an ordinary category tile.** It is only left out of totals, and it cannot be deleted.

## Account colours

- **The main account is always black.** Its own colour stays in the upper ray, and the lower one is almost white. Any other account is drawn in its colour.
- **The ready-made account colours follow banks**, so that a card can look like the one in the wallet. Brand colours of large European and American banks were collected and close shades merged into fourteen. These are shown as they are, not softened. The codes came mostly from third-party lists, so they are approximate on purpose.
- **Categories and goals offer the fourteen colours of the original Cashew.** Their cards show them softened, because black text and pictures lie on top. Loans have no colour to choose: it shows the direction.
- **The colours scroll sideways**, and the custom colour is the last one on the right.

| Colour | Banks it stands for |
|---|---|
| Black | Revolut |
| Red | Santander, HSBC, Bank of America, Wells Fargo, UniCredit |
| Coral | Monzo |
| Orange | ING |
| Yellow | Raiffeisen |
| Lime | Wise |
| Green | OTP, TD Bank |
| Dark green | Lloyds, BNP Paribas |
| Teal | N26, Starling |
| Sky blue | Barclays |
| Blue | Chase, Erste |
| Navy | Bank of America, Deutsche Bank, BBVA, Capital One |
| Purple | NatWest |
| Pink | Klarna |

## Rules this replaces

| Before | From 3.0.0 |
|---|---|
| Upstream's tables stay identical, column for column | The household file has its own format, v49. Files of the original Cashew and of versions 46–48 are converted on import |
| A conflict appears whenever another person changed anything | The app refreshes and repeats the command when the edited record itself did not change; otherwise it shows both versions |
| The app migrates a device database with Drift | The live database is always new. A file is read, never opened in place |
| Losing the connection replaces the whole app with an error screen | The state lies over the open screen |

The [online rule](01-online-ledger.md) is unchanged: only commands confirmed by the server change finances.

## Checking a screen

`app/test/ui/` draws each screen with an invented household (`support/demo_household.dart`) on a fixed day, 18 January 2027. The tests check sizes, gestures and behaviour. Pictures are written only on request, because fonts are drawn differently on other systems:

```bash
cd app && REDESIGN_SHOTS=/tmp/shots flutter test test/ui
```

Each screen is also checked at a width of 360, with a large system font, with long German text, without data and as an ordinary member.

## Left for later

- **Reading notifications of other apps** works only in an Android build, which is no longer released. Its core stays in [`notificationScanning.dart`](../app/lib/struct/notificationScanning.dart), and its templates stay in the household data. The two pages that managed the templates (`autoTransactionsPageNotifications.dart` and `addEmailTemplate.dart`) were removed with the old interface. They are in the history of version 2.4.0. Returning the feature means drawing one page for the templates and deciding how an Android app is distributed.

## Acceptance

- [x] Theme and shared parts
- [x] Format v49, server schema 8 and conversion of existing households
- [x] Shell and home
- [x] Recording a transaction
- [x] Transactions
- [x] Accounts and categories
- [x] Envelopes
- [x] Loans, scheduled payments, reports, goals, splitting a bill
- [x] Management and sign-in
- [x] Wide screens
- [x] Old interface removed
- [ ] Rehearsal on a copy of real data, accepted by the owner

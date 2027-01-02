# Accounts

Tables `Wallets` and `ArchivedWallets`. Screens in `app/lib/ui/accounts/`, commands in
`struct/ledgerActions.dart`.

- **The primary account** is the first one. Its currency is the currency of every total. It is a
  personal setting (`selectedWalletPk`), so two people can have different ones. Opening an account
  converts nothing. Releasing the primary account returns it to its earlier place
  (`mainWalletPlace`).
- **The balance** of an account is counted by the server from paid transactions and sent with the
  snapshot. Unpaid ones are listed but not counted.
- **Hiding** an account takes it off the person's home screen. It stays in the list of accounts and in
  the totals.
- **Archiving** is for the whole household. An archived account leaves the lists and pickers, and its
  transactions stay. It can be returned.
- **Merging** moves the transactions, plans, goals and loans to another account and converts them to its
  currency. **Deleting** removes the transactions. Both ask first and say how many are affected.
- **Fixing a balance** shows the current balance, the new one being typed and the difference. A switch
  makes the new one negative. It adds a transaction in category `0`, “Balance correction”. That category is an
  ordinary tile, the last one when choosing, and its name and icon can be changed. It is in no total and
  cannot be deleted. A transaction can leave it for another category, or go back, and the balance does
  not move.
- **A transfer** is two transactions, normally in category `0`, that point at each other through
  `pairedTransactionFk`. They are paid, changed and deleted together.

## Decimal places

They belong to a currency and a person (`currencyDecimals`). Without a choice, the number follows the
exchange rate, so a coin worth thousands shows more digits than a euro.

---

Why: [the redesign](../../specs/11-redesign.md), [personal views](../../specs/06-shared-household-data.md).

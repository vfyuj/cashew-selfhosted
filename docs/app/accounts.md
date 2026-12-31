# One account's page

`pages/walletTransactionsPage.dart`, opened by tapping a selected account on the home page. It exists
for one job: checking the account against a bank statement.

- **The balance is pinned.** It stays on screen while the list scrolls, and it is a live stream, so
  adding, editing or deleting a transaction moves it without leaving the page. The box is not a link.
- **Below it is every transaction in the account**, newest first, with no period applied. Rows marked
  unpaid are listed but do not count towards the balance.
- **Search** is the first button in the app bar. It opens the ordinary search page filtered to this
  account. The button is forced out of the overflow menu because small headers, which iOS always
  uses, would otherwise hide it there.
- **Edit, correct total balance and transfer balance** are in the menu next to it.

## Not here

The period picker, income and expense summary, graph and category charts were removed from this page.
They are on All Spending (`pages/walletDetailsPage.dart`), which covers every account and can be
filtered to one.

Upstream serves both pages from `WalletDetailsPage`, switching on a nullable `wallet`. The fork split
them, so `WalletDetailsPage` is All Spending only and takes no account.

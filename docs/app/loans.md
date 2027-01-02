# Loans

What is owed, and how a loan is finished. Upstream's model, with the fork's closing step
(`struct/loans.dart`).

## One list, two ways of storing

The reader sees one kind of loan: one list, one total, one way to add. A new loan from the loans page
or the add menu always gets a page of its own. A transaction given the type Lent or Borrowed, and one
made by the bill splitter, is still a loan kept as that single transaction. It becomes one with a page
when part of it is paid back.

| | Single transaction | Own page |
|---|---|---|
| Stored as | one transaction of type `credit` (lent) or `debt` (borrowed) | an `Objective` of type `loan`, with transactions pointing at it through `objectiveLoanFk` |
| Open while | `paid` is true: the money is still out | something remains |
| Settled by | `paid` becoming false | an opposite transaction |

On a loan with its own page `Objective.income` means **lent**, so a repayment is income. On a borrowed one a
repayment is an expense. An amount of `-1` marks a running tab, which can be owed either way.

`watchLoanBalances` is the one place that says what remains, and `LoanBalance.isClosed` the one answer
to whether a loan still belongs on screen: paid off, or archived by hand. The loan lists and the home
page hide closed loans. The button under the loan list shows them.

## Finishing one

- **Pay or collect in full** opens a new transaction for the remainder, filled in like the last
  payment. The loan is archived only if what was saved settles it. A running tab is left open.
- **Forgive** records nothing. A loan with its own page is archived and can be reopened there. A
  single-transaction loan loses its type and becomes an ordinary expense or income, because that money did
  move. Account balances stay as they are in both cases.

## Income or expense

Picking a category sets the type only until the type has been chosen: by the income/expense switch, by
a loan, or by the transaction being edited. Before 2.4.0 the category always won, so a repayment
recorded in a category marked as income was saved as income.

Any category may hold loan transactions. Deleting it deletes them, and the confirmation says so
([envelopes.md](envelopes.md#archived-categories)).

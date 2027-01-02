# Loans and goals

Both are rows of `Objectives`. `type` says which. Commands are in `struct/loanActions.dart`, screens in
`ui/loans/` and `ui/goals/`, and what remains is worked out in `ui/ledger.dart` (`LoanLine`,
`GoalLine`).

## Two ways of storing a loan

The reader sees one list. Underneath there are two kinds:

| | Single transaction | With payments |
|---|---|---|
| Stored as | one transaction of type `credit` (lent) or `debt` (borrowed) | an `Objective` of type `loan`, with transactions pointing at it through `objectiveLoanFk` |
| Open while | `paid` is true: the money is still out | something remains |
| Made by | older versions | every new loan |

A single one turns into a loan with payments on its first payment or edit (`splitSingleLoan`), under
the same key. No balance moves.

On a loan with payments `Objective.income` means **lent**, so a repayment is income. On a borrowed one a
repayment is an expense.

## Finishing one

- **A payment** is an ordinary transaction. The loan closes by itself when nothing remains.
- **Closing with a remainder** records nothing and marks the loan as closed. Balances stay, and it can
  be opened again.
- **Deleting** takes the payments recorded only for the loan with it. A transaction that has a category
  of its own stays and just leaves the loan.

Any category may hold loan transactions. Deleting it deletes them, and the question says so.

## Goals

A goal is money to put aside or to spend on one thing. Transactions point at it through `objectiveFk`.
Its page shows what is done and what is left, and, with an end date, how much a month that takes. A
repeating payment into a goal without an end date stops when the goal is full.

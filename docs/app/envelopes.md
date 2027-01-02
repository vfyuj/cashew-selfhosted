# Envelopes

How much each category is meant to get in a month. `struct/categoryEnvelopes.dart` holds the rules as
pure functions (`test/category_envelopes_test.dart`), `ui/envelopes/` the screens.

## The model

One row per category and month in `CategoryEnvelopes`. Everything else is derived:

| | |
|---|---|
| Period | One calendar month |
| Which categories | Main categories, except the reserved category `0` and those archived by that month. Subcategories count towards their parent. |
| Income or expense | Read from `Categories.income`. **Never stored on the envelope.** |
| Order | `Categories.order`, the same for the whole household |
| Amount | A number and the account whose currency it is in (`walletFk`). Zero means "nothing planned". |

## Rules worth knowing

**Every main category has an envelope, always.** The screen is built from the categories. A row carries
an amount and nothing more.

**A month with no row of its own is not empty.** It takes the nearest earlier month that has one, so
"the same every month" costs one row. Nothing is written in the background, and a later month never
changes an earlier one.

**The key is derived, not generated:** `"<categoryPk>:<yyyy-MM>"`. Two devices that plan the same
category and month write the same row.

**An amount is converted for reading only.** `EnvelopePlan` shows it in the currency of the primary
account. The stored number stays in the currency it was typed in.

**The plan follows its category.** When a category is merged into another or becomes a subcategory, its
plan is added month by month to the category that took its transactions (`foldEnvelopes`), if both have
the same type. Deleting a category deletes its plan.

## Archived categories

A category nobody uses any more is archived instead of merged or deleted, which would rewrite past
months. `ArchivedCategories` holds the first month it has no envelope in: this month, or the next one if
this month has transactions already.

- Earlier months keep their envelopes. Later ones show the category only if money moved in it.
- Pickers leave it out, except where the edited row already has it. Filters still list it.
- Returning it deletes the row, and the plan goes on from its last amount.

**Moving transactions to another category gives the unnamed ones its name**, because an unnamed
transaction is shown under the name of its category.

## The screens

The page opens with the month's figures, planned and real, then the envelopes that are in use, then the
categories without a plan. Spending above the plan is red. Income above the plan is not. The home page
can show the same cards.

A plan is typed in `askPlan` (`ui/envelopes/plan.dart`) for the month on screen, and holds for the
months after it until another one is typed.

---

Why: [BL-001](../../specs/backlog/BL-001-category-locked-budgets.md), on what envelopes replaced.

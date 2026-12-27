# Money: how the finance pages fit together

Five pages share one set of books. The **Ledger** is the book; **Invoices** and **Bills** write into it when
something is paid; the **Budget**, the **Reports** and the **Dashboard** only read it.

```
Invoices ──Mark paid──▶                      ┌──▶ Dashboard (this year at a glance)
Bills    ──Mark paid──▶   L E D G E R   ─────┼──▶ Budget (planned beside actual)
Bank statement ──review─▶                    └──▶ Reports (profit and loss, tax estimate, 1099 list)
Typed by hand ─────────▶
```

## The Ledger

- One line per amount of money: a date, a kind, who it was with, the amount, a category, notes, receipts.
- The **kind** decides the sign. Income adds; an expense takes away. Money an owner puts in (a capital
  contribution) adds to the balance but is **not income**: it is shown apart everywhere and is left out of the
  tax estimate.
- The **category** is what the Budget and the Reports go by. A transaction with no category still counts in the
  totals but belongs to no budget line; the Ledger has a chip that lists those.
- **Receipts** are files kept with the transaction.

## Bringing in a bank statement

The app **never asks for, stores or types your bank's user name or password**, and it does not connect to your
bank by itself. You download the statement; the app reads the file.

1. In **Settings › Bank**, give the bank's name and the address of its website (one bank for each resource).
2. On the Ledger, **Get from bank** opens that website in a window. Sign in there as you always do and use the
   bank's own download button (CSV, OFX, QFX or QBO). The app catches the file and the window closes.
   For a bank that won't work in that window, **Use My Browser Instead** opens your own browser and watches
   your Downloads folder. **Import statement** reads a file you already have.
   A file whose amounts carry no minus sign but that has a column saying **Debit** or **Credit** is read by
   that column. A file that lists what you spent as plus amounts (some card statements do) has a switch in
   the review: **turn every line round**.
3. **Review the statement** always comes next. It sorts every line into:
   - **New**: not in the Ledger yet. Give each a name of your own and a category.
   - **Already in the Ledger**: recognised, and left alone.
   - **Only in the Ledger**: in your Ledger for those dates but not on the statement. You may tick any to delete;
     none is ticked to begin with.
4. Finish the review and a **report** says what was added, what was skipped and what was deleted. You can save it.

A line's **kind** brings its sign: call a line Income and it is money in, on the sheet, in the report and in
the Ledger alike. The whole statement goes in together or not at all: one line that can't be added stops it
before anything is written.

How a line is recognised as already there: first by the bank's own number for it, then by the bank's wording on
the same day, then by the same amount within four days (never between two lines the bank numbered differently,
and a transaction that itself came from a statement only counts on its own day: the four days are for what
you typed in by hand before the bank posted it). Your own name for a transaction never gets in the way:
the bank's wording is kept beside it, and the name and category you gave are offered the next time the same
wording comes up.

## Invoices and bills

- An **invoice** has a number, a customer, dates and lines; a **bill** has a vendor, an amount and a due date.
  Both carry a Ledger category.
- **Mark paid** writes exactly one line into the Ledger and remembers which. **Mark unpaid** takes that same
  line out again.
- **The amount of a paid invoice or bill can't be changed** (Mark unpaid first), so the Ledger never says one
  figure and the invoice another. Its customer, dates, notes and category can.
- An invoice paid in parts uses **Payments…**. Each payment writes its own Ledger line; when the payments reach
  the total, the invoice is paid. To reopen it, delete a payment. A payment can't be more than what is owed.
- **Deleting an invoice, a bill or a template never touches the Ledger.** Money that was recorded stays recorded.
- **Recurring** templates make an invoice or a bill on a schedule (weekly, monthly, quarterly, yearly). The app
  makes what is due when you open your data and when the day changes. A paused template makes nothing.
- An unpaid invoice or bill past its due date is **overdue**, on its page, the Dashboard and the Calendar.

## Budget

A plan for the year by category, beside what the Ledger says happened. **Spending by month** compares like
with like: with a line for all expenses the bars are all spending; with lines for some categories only, the
bars are the spending of those categories. **Copy from** last year starts a new
year's plan. Deleting a budget line removes the plan, never the transactions.

## Reports

Everything here is worked out from the Ledger each time you look; nothing is stored except the tax rate.

- **Profit and loss** by category, with last year beside it. Click a category to see its transactions.
- By month, by quarter, every year, where the income came from, and what is owed today.
- **1099-NEC prep**: what was paid to each vendor in the year (one payee whatever the capitals, spaces and
  marks of the name: "Jane Doe" and "Jane doe" are added together), with those at or above the year's reporting line
  marked: $600 up to 2025, $2,000 for payments made in 2026, $2,100 for 2027 (the IRS names it anew each year from
  2027; for a year the app does not know yet it uses the last one it knows and says so).
- **Tax estimate**: income less expenses, times the rate you type. It is a planning figure, not a tax return.
- **Save PDF** and **Print** make a report to keep or send.

## Keeping the books right (the Ledger's Books menu)

- **Split over several categories…** (in a transaction's sheet): one payment divided into parts that add up to
  it. Every sum by category sees the parts.
- **Rules for bank lines**: "when the bank's words contain X, name it Y and file it under Z" (X as whole
  words: "UBER" does not fit "HUBERT'S DELI"). Made from a line
  in the statement review (**Always file it like this**) or in **Rules for Bank Lines…**. A rule's line is
  still shown in the review before anything is added; the most particular rule wins.
- **Reconcile With a Statement…**: the statement's last day and its closing balance against the Ledger (an
  opening balance, set once, plus every transaction to that day). They agree to the cent or the difference is
  shown with where it may come from (a line that is exactly the difference, half of it, or two digits swapped).
  **Mark as Reconciled** records that they agreed; the next one starts from there.
- **Lock the Books…**: no transaction dated on or before a day can be added, changed or deleted, by hand, by a
  statement or by marking an invoice paid. **Unlock** opens them again for a correction; both are written
  into the history.
- **History of Changes…**: every transaction added, changed (with how it was before) or deleted, every
  statement, every lock, unlock, reconciliation and undo.

## Taxes

- **By tax line** (Reports): each category on the line of the return it is tied to, with a CSV. **Tax
  Lines…** chooses the return (Schedule C, Form 1065, Form 1120-S) and each category's line; the app's own
  categories have a suggested line. Schedule C's lines carry their numbers; the other two are named. On a
  line of income, money out under the same category takes away from it (a refund to a customer), and the
  other way round on a line of expenses; what has no line yet is shown as income and as expenses, apart.
  A category that is on transactions but was deleted from the category list can still be given a line.
- **Worksheet…** on the tax estimate: self-employment tax (15.3% of 92.35% of the profit, the Social Security
  part up to the year's base), half of it off, the 20% business-income deduction, the year's standard
  deduction and brackets, on top of the household's other income. It gives the year's total, the four payments
  and their dates, last year's tax in four parts as the other safe figure, and keeps count of the payments you
  record. The app has the figures for 2026 and 2027; for a later year it uses the last it has and says so. It
  is an estimate, not a return and not advice.
- **1099-NEC prep** marks who will need a 1099 and has no W-9 on file under Vendors on the Info page.
  The Check-up and the tax paperwork count as needing a form only those who are under Vendors: that is how
  the app is told who did work for you (a landlord, a utility or a shop gets no 1099-NEC). The others paid
  as much are named, for a look.
  **File for the IRS…** makes the file the IRS's own website takes (IRIS, "Upload CSV with Form Data"): it
  asks for your tax number and address and each payee's, says what is missing, and writes one line for each
  form you tick. The columns are the IRS's for 2025 forms, the newest it had published in December 2026.
  When the IRS's website gives a template for the year you are filing, choose it with **Use the IRS's
  Template…**: the file is then written with that template's first line and in its order, and any new
  column the app keeps nothing for is left empty and named. The tax numbers are kept privately (see
  Data_and_Safety.md).
- **Mileage**: a trip with no rate typed gets the IRS rate for its day (2026 has two); a trip has a
  destination; trips driven again and again can be saved and used with one click. When the IRS names a rate
  the app does not have (2027's was not out in December 2026), add it under **Settings › Mileage rates**.
- **Budget**: month by month against a twelfth of each plan, and a warning when a line is nearly used up.

## Invoices: from a quote to the last payment

- **More › New Estimate…**: a price offered. Nothing is owed on it and it is in no total; **Make invoice**
  turns it into a draft invoice (the estimate's number is kept with it).
- **A deposit** is a payment recorded early; the invoice and its PDF show what was received and the balance.
- **Add a Late Fee…** on an overdue invoice: one more line on it.
- **Give a Credit Note…**: comes off what is owed, puts nothing into the Ledger, and opens as a PDF to send.
- **More › Statement for a Customer…**: everything one customer still owes, as a PDF.

## Forecast

Where the Ledger's balance is likely to stand in 30, 60 and 90 days. It counts invoices customers owe (on
their due day; an overdue one today), unpaid bills, what recurring templates will make (a recurring invoice
is counted as paid as slowly as your invoices usually are, 30 days when none was ever paid), the Info page's
recurring expenses and renewals that have a price, the estimated-tax dates once the worksheet is filled in,
and anything already in the Ledger with a later date. Untick a line to see the forecast without it.
**Everyday Money…** adds a monthly figure for what has no entry anywhere. Nothing here changes the Ledger.

## Check-up: closing a month or a year

The **Month** and **Year** tabs each have two lists. **The books** are checks the app works out: every
transaction has a category; the Ledger was reconciled with a statement dated in the month or later; expenses
from $75 (you set the amount) have a receipt; nothing was entered twice; no invoice is more than 30 days
late or still a draft; no bill is past due; and, when you switch them on, the books are locked through the
end and a backup was made in the last week. (Reconciled means a statement that reaches the END of the month
or year; a bill's own attached paper counts as the receipt of the expense that paid it.) A year adds: a W-9 from everyone who gets a 1099, and the
estimated payments up to date. **Your steps** are ticked by hand. **What Counts…** switches each check on
or off and edits your steps, so "healthy" means what you decide it means. **Mark … Closed** is a note; to
stop changes, lock the books in the Ledger.

**Tax paperwork** lists what to gather, send and file for a tax year: the last estimated payment (January
15), W-9s and 1099-NEC forms (January 31), the return for the kind of business (March 15 for a partnership
or an S corporation, April 15 with Schedule C), the first estimated payment of the next year, and the things
without a date (mileage, depreciation, the home office, the year-end package, your state). Dates that land
on a weekend are moved to the Monday; a holiday can move one by another day. The dates that are not ticked
also show on the Dashboard and the Calendar as reminders (a switch under the list turns that off), and
marking one complete there ticks it on the list. A project has no lines but your own.

## Tax Tools

- **Depreciation**: everything in the Info page's asset register with what it writes off in a year. **Set…**
  chooses how: all in the first year (Section 179 or bonus), the IRS's 3, 5, 7, 10 or 15 year table (half a
  year counted in the first), or the same amount every year from the month it was bought. Business use
  under 100% writes off only that share; something sold or scrapped takes half of that year's amount and
  nothing after.
- **Home office**: $5 a square foot (300 at most) beside the office's share of the home's costs, for the
  months it was used. The home's own depreciation is left out.
- **Sales tax**: the tax on invoices dated in each period (monthly, quarterly or yearly), the Ledger's
  payments in the category you choose, what is still held, and a mark for each return filed.

Each is a worksheet to take to an accountant: the pages say what they leave out.

## At the end of the year

**Backup › Save the Package…** gathers one year for your accountant into a single file: every transaction, the
profit and loss, the 1099 list, the mileage log, invoices and bills, and the receipts.

## Not in the app, on purpose

- No connection to a bank that signs in for you, and no stored bank password.
- One bank per resource; a transaction does not belong to an account.
- No double-entry accounts: this is a cash book for a small business, not an accounting system.

# The pages, one by one

This is the help the **?** button at the top right of each page shows, gathered into one document. It is
written for a business; a project and a personal workspace have the same pages with a few left out
(a project has no Products / Services; a personal workspace has no Meeting Minutes, Invoices or
Products / Services) and a word changed here and there.

*This file is made from the app's own help text. Do not edit it by hand: change
`Sources/MyBusinessManagerCore/PageHelp.swift` and run `MBM_WRITE_DOCS=1 swift test --filter PageHelpTests`.*

## Contents

- [Dashboard](#dashboard)
- **Workspace:** [Notes](#notes) · [Meeting Minutes](#meeting-minutes) · [Documents](#documents) · [Images](#images) · [Lists](#lists)
- **Finances:** [Ledger](#ledger) · [Invoices](#invoices) · [Bills](#bills) · [Budget](#budget) · [Reports](#reports) · [Forecast](#forecast) · [Check-up](#check-up) · [Tax Tools](#tax-tools)
- **Your records:** [Business Info](#business-info) · [Products / Services](#products--services) · [Contacts](#contacts) · [Bookmarks](#bookmarks) · [Logins & Secrets](#logins--secrets)
- **Tools:** [Calendar](#calendar) · [Search](#search) · [History](#history) · [Backup](#backup)
- [Settings](#settings)

## Dashboard

The first page of a business: where its money stands this year, what is due soon, and what changed lately. Nothing is entered here; every figure comes from the other pages.

![The window, with the example business the app shows these pictures with. The menu on the left leads to every page; the Dashboard on the right is the year at a glance, what is due, and the things done most often.](../Help/pictures/the-window.jpg)

**What you see**

- **Net income** is this year's income less its expenses, from the Ledger. **Open reports** leads to the full figures.
- **Upcoming due dates** lists what is due soon from every page: invoices, bills, renewals, events, action items from meetings.
- **Recently updated** shows the last things you added or changed. Click one to go to it.

**What you can do**

- Click the tick at the end of a due date to mark it **complete**. Something that repeats moves on to its next date.
- **Quick actions** start the usual things: a transaction, a note, a document.
- **Ask the Assistant** opens the chat, when the assistant is switched on in Settings.

**Good to know**

- How many days ahead a due date starts to show is set in **Settings › Reminders**.
- A page that is turned off in Settings › Features is left out of every card here.

## Notes

Free writing: ideas, call notes, things to remember. Each note has a title, optional tags, and text you can format.

**Write a note**

- Click **New note**, give it a title, and write.
- The bar above the text formats what is selected: **bold**, italic, underline, headings, bullet and numbered lists, a quote, a link.
- A web address you type (starting with http:// or https://) becomes a link by itself. The link button lets you give a link a friendly name.
- **Save** keeps the note at once, without asking. **Close** leaves it; if there are unsaved changes you are asked first, and so does closing the window or quitting.
- **New note** can start from a template (a meeting, a call log, a decision, or one of yours). **Save as a Template…** under a note keeps its words as one of yours.

![A note open beside the list. The bar above the words gives the selection its look; the tags under the title are the words to find the note by.](../Help/pictures/notes.jpg)

**Link a note to a record**

- The bar's last button links to a record of this business: another note, a contact, an invoice, a bill, a transaction, a document, a picture, minutes, an entry of the Info page, a list, a bookmark, a calendar event. Type a few words to find it and click it.
- With words selected, they become the link; with nothing selected, the record's name is put in. A click on the link opens the record.
- Under the note, **Links to** names what it links to and **Linked from** names the notes that link to it; each is a click away.
- Logins & Secrets are never offered to link to.

**Find a note**

- Type in **Filter notes** to narrow the list by title or text.
- Tags are typed with commas between them (ideas, tax, 2026). Click a tag above the list to see only its notes.

**Good to know**

- **Versions** shows how the note was before each change, to look at and restore. **Delete** moves it to the Mac's Trash; the History page puts it back.
- Each note is a plain text file in this business's folder. **Show in Finder** takes you to it.
- With the assistant switched on, **AI Polish** tidies the wording and **AI Assist** answers a question about the note. Nothing changes until you accept it.

## Meeting Minutes

The record of a meeting: who was there, what was said, what was voted on, and who has to do what by when.

**Record a meeting**

- Click **New minutes**. Give the meeting a title, a date and a place.
- Add the **attendees** one by one, or pick them from **Add a member** (the owners and members on record). Guests have their own list.
- **Called to order** and **Adjourned** are chosen from a clock; the first opens on the time it is now.
- Type the discussion in the **Minutes** box. Start a line with a dash for a point; Tab moves a point in, Return starts the next one.

![A meeting as it reads once it is recorded: who was there, the notes, a motion with its vote, and what is to be done by whom.](../Help/pictures/meeting-minutes.jpg)

**Motions and action items**

- **Add a motion** opens its own window: the wording, who moved it, who seconded it, and how each person voted.
- The mover and the seconder are two different people, and neither is listed again under For, Against or Abstained.
- **Everyone** puts all remaining attendees on one side at once; **No One** clears a side.
- **Add an action item** records a task, its owner and a due date. The due date then shows on the Calendar and the Dashboard.

**Good to know**

- **Save** asks before it writes. **Close** leaves without saving, after asking if there are changes.
- **PDF** gives the minutes as a document to look at, save or print.
- **Delete** moves the meeting to the Mac's Trash.

## Documents

The filing cabinet: contracts, letters, statements, anything kept as a file. Each document has a title, a category, tags, and a folder if you want one.

**Add and arrange**

- Click **Add document** and choose one or more files, or drag files onto the page. **More ways** takes a picture or a PDF from the clipboard, from an inbox folder you choose, or from an iPhone used as the scanner.
- **New folder** makes a folder on the left; a folder can hold folders. Drag a document onto a folder to file it.
- **Edit…** changes a document's title, category, tags and folder.

![Folders on the left, the documents of the one chosen on the right. The four small buttons on a line look at it, file it in a folder, change what the list says about it, and delete it.](../Help/pictures/documents.jpg)

**Find and use**

- Type in **Filter documents**, or click a folder, to narrow the list.
- **Look** shows the document without opening another app. **Open** opens it in its own app.
- **Save a Copy…** puts a copy somewhere else. **Show in Finder** takes you to the file itself.
- **Export CSV** saves the list (not the files) as a table for a spreadsheet.

**How long to keep it**

- **Edit…** has **Keep until**: a day, **Forever**, or nothing. Tax returns, statements and 1099 papers are offered seven years after their year; formation papers, licences and minutes, forever.
- **What can go** lists the documents whose day has passed. Tick the ones that may really go and delete them; their files go to the Trash. Nothing is ever deleted by itself.
- **Give Them the Usual Rule**, there, gives the documents that say nothing the usual rule for their category.

**Good to know**

- The file is copied into this business's folder; the one you chose stays where it was.
- The Search page also finds words inside PDF and Word documents, and in scans and photographs once the Mac has read them (it does that by itself, in the background, and nothing leaves the Mac).
- The list of categories is yours to change in **Settings › Only for this business**.
- **Delete…** moves the file to the Mac's Trash.

## Images

Pictures kept with this business: logos, photos of receipts or equipment, screenshots. Each has a title, tags, and a folder if you want one.

**Add and arrange**

- Click **Add pictures** and choose them, or drag pictures onto the page.
- **More ways** has three others: **Paste from the Clipboard** (a screenshot, a picture copied anywhere); **From the Inbox Folder…**, which lists what is waiting in a folder you choose (the Downloads folder, where AirDrop from a phone lands) to tick and add; and **From iPhone or iPad**, which uses a phone near the Mac as the camera.
- **New folder** makes a folder on the left. Drag a picture onto a folder to file it.
- Right-click a picture for **Edit…** (title, tags, folder), **Save a Copy…** and **Delete…**.

**Find and use**

- Type in **Filter pictures**, or click a folder, to narrow what is shown.
- **Look** shows a picture large. **Show in Finder** takes you to the file itself.

**Good to know**

- The picture is copied into this business's folder; the one you chose stays where it was.
- **Delete…** moves the picture to the Mac's Trash.

## Lists

Checklists: things to do, things to bring, steps to follow. A list has items you tick off, and an item can have items of its own.

**Make a list**

- Click **New list** and name it. The lists are on the left; the chosen list's items are on the right.
- **Add an item** (the button above the list) puts a new, empty line at the bottom of the list and shows it: type it and press Return.
- Point at an item for its buttons: **Add a sub-item**, **Move up**, **Move down**, **Delete item**.

**Use a list**

- Click the box to tick an item off, and again to untick it.
- Click an item's words to change them. What you type is kept a moment after you stop, with or without Return.
- **Rename** and **Delete** above the items act on the whole list.

![A list with an item that has items of its own under it. The count beside a list's name is how many are ticked.](../Help/pictures/lists.jpg)

**Good to know**

- Ticking, editing and moving are kept at once, without asking. Deleting a list asks first.

## Ledger

Every amount of money that came in or went out, one line each, with a running balance. The Dashboard, the Budget and the Reports are all worked out from this page.

![The Ledger: the balance on top, the boxes that narrow the list under it, then every transaction with the balance after it.](../Help/pictures/ledger.jpg)

**Add what happened**

- Click **Add transaction**: the date, the kind (income, expense and so on), who it was with, the amount and a category.
- Type the amount as a plain number. The kind decides whether it adds or takes away.
- **Attach receipts…** keeps the receipt's file with the transaction.
- **Split over several categories…** divides one payment into parts that add up to it.

**Bring in a bank statement**

- **Get from bank** opens your bank's own website in a window. You sign in there and use the bank's download button; the app picks up the file.
- **Import statement** reads a statement file you already downloaded (CSV, OFX, QFX or QBO).
- Either way you get **Review the statement**: what is new, what is already in the Ledger, and what is only in the Ledger. Nothing is added until you finish the review, and a report at the end says what was done.
- Give a line **your name for it**; the bank's own wording is kept beside it, so the next statement still recognises it.
- A file that lists what you spent as plus amounts (some card statements do) has a switch in the review that turns every line round.
- **Always file it like this**, under a line, makes a rule that names and files such lines next time.

![The review of a statement. Nothing is added until the button at the bottom is pressed: what is new is ticked, each line can be given your own name and a category, and what the Ledger already has is on its own tab.](../Help/pictures/statement-review.jpg)

**The Books menu**

- **Reconcile With a Statement…** holds the Ledger against a statement's closing balance, to the cent.
- **Rules for Bank Lines…** lists your rules. A rule fits whole words: "UBER" does not fit "HUBERT'S".
- **Lock the Books…** stops changes on or before a day (a filed year); **Unlock** opens them again.
- **History of Changes…** lists everything done to the Ledger.

**Find and fix**

- Narrow the list by time, kind or category, or type in **Find**.
- The chip for transactions **with no category** shows what still needs one; the reports go by category.
- Right-click a line, or use its pencil, for **Edit…**, **Receipts…** and **Delete…**.
- **Books › Export the Transactions Shown as CSV…** saves what is listed as a table.

**Good to know**

- The app never asks for or keeps your bank's user name or password.
- The bank's address and name are set in **Settings › Bank**; there is one bank for each business.
- Marking an invoice or a bill paid writes its line here by itself.

## Invoices

What customers owe you. An invoice has a number, a customer, dates, and lines that add up to its total.

**Make an invoice**

- Click **New invoice**. The next number is offered; change it if you number differently.
- **Add a line** for each thing charged: what it is for, how many, and the price of one.
- **Look at the PDF** shows the invoice as the customer will get it; **Save the PDF…** saves it to send.

**Getting paid**

- **Mark paid** closes the invoice and writes the income into the Ledger. **Mark unpaid** takes that same line back out.
- The amount of a paid invoice can't be changed: use **Mark unpaid** first, so that the Ledger and the invoice go on saying the same.
- **Payments…** records money as it arrives when an invoice is paid in parts. When the payments reach the total, the invoice is paid.
- Right-click an invoice for **Mark as Sent**, **Mark as Draft**, **Mark as Void**, **Make a Copy…** and **Files…**.
- A deposit is a payment recorded before the work is done: the invoice and its PDF then show what was received and the **balance due**.

![What customers owe, by how late it is, and every invoice with its state. The thin bar under an amount is what has been paid of it so far.](../Help/pictures/invoices.jpg)

**Estimates, late fees, credits, statements**

- **More › New Estimate…** makes a price offered: nothing is owed on it and it is in no total. **Make invoice** on its row turns it into a draft invoice with the same lines.
- Right-click an overdue invoice for **Add a Late Fee…**: one more line on the invoice (1.5% of what is owed is offered).
- Right-click an invoice that is owed for **Give a Credit Note…**: its amount comes off what is owed, nothing goes into the Ledger, and the credit note opens as a PDF to send.
- **More › Statement for a Customer…** lists everything one customer still owes, as a PDF.

**Invoices that repeat**

- **Recurring** holds templates for invoices sent on a schedule. The app makes each one when its day comes.
- **Run Due Now** makes any that are due without waiting.

**Good to know**

- An unpaid invoice past its due date shows as **Overdue**, here and on the Dashboard.
- Deleting an invoice never removes money already recorded in the Ledger.
- **More › Export the Invoices Shown as CSV…** saves the list as a table for a spreadsheet.

## Bills

What you owe: who to, how much, and by when, so nothing is paid late.

**Keep track of a bill**

- Click **New bill**: the vendor, the amount, the due date and a category.
- **Mark paid** closes the bill and writes the expense into the Ledger. **Mark unpaid** takes that same line back out.
- Right-click a bill for **Mark as Scheduled** when the payment is set up but has not left yet.

**Bills that repeat**

- **Recurring** holds templates for bills that come on a schedule, such as rent or insurance. The app makes each one when its day comes.

**Good to know**

- A bill's due date shows on the Calendar and the Dashboard.
- Deleting a bill never removes money already recorded in the Ledger.
- **Export CSV** saves the list as a table for a spreadsheet.

## Budget

What you planned to spend and earn this year, category by category, beside what the Ledger says really happened.

**Plan the year**

- Choose a category and type the amount planned for the year, then **Save Budget Line**.
- **Copy from** last year starts this year's plan from the last one.
- **Spent with no budget line** lists categories with spending but no plan. **Plan It** fills the form with one of them.

**Read it**

- Each line shows what was planned, what was spent so far, and what is left.
- **Spending by month** draws each month's spending against the planned monthly amount.
- **Month by month** shows what each budget line took in each month, against a twelfth of its plan.
- A line that is **Nearly used up** (nine tenths of its plan with the year still running) or over is marked, and named at the top of the page.

![A year's plan against what happened. The small mark on each bar is today: a bar past its mark is ahead of the year.](../Help/pictures/budget.jpg)

**Good to know**

- The spent figures come from the Ledger's categories: a transaction with no category counts toward no line.
- The trash can on a line removes the plan for that category, never the transactions.

## Reports

The year in figures, worked out from the Ledger: profit and loss, where the money came from and went, and what to set aside for tax.

**Read the year**

- Choose the year at the top. Every chart and table follows it.
- **Profit and loss** lists income and expenses by category, with last year beside them.
- Click a category to see its transactions in the Ledger.
- **By quarter**, **Every year** and **Owed today** give the same money cut other ways.

![The year in figures, each beside last year's. A category under the ring leads to its transactions in the Ledger.](../Help/pictures/reports.jpg)

**Take it with you**

- **Save PDF** makes a report to keep or send. **Print** prints it.
- **1099-NEC prep** adds up what was paid to each vendor in the year (one name whatever its capitals and marks) and marks those at or above that year's reporting line ($2,000 for 2026, $2,100 for 2027); **CSV** saves that list. Someone who will need a 1099 and has no W-9 on file (on the vendor's entry of the Info page) is marked.
- **File for the IRS…** makes the file the IRS's own website takes. It asks for your tax number and address and each payee's, from their W-9; those are kept privately and never shown to the assistant. **Use the IRS's Template…** there takes the template you download from the IRS for the year, and writes the file in exactly its columns.
- **By tax line** puts each category on the line of the return it belongs to. **Tax Lines…** chooses the return and each category's line; **Save the Tax Lines** there keeps what you chose.

**Good to know**

- **Tax estimate** is income less expenses, times the rate you type. It is a rough figure to plan with, not a tax return.
- **Worksheet…** works the estimate out the way Form 1040-ES does (self-employment tax, the business-income deduction, the year's brackets), gives the four payments and their dates, and keeps count of the payments you record.
- Money an owner puts in is shown apart and is not counted as income.
- Nothing is typed on this page except the tax rate: to change a figure, change its transaction in the Ledger.

## Forecast

Where the Ledger's balance is likely to stand over the next 30, 60 and 90 days, from what is already known to be coming. It is a look ahead, not a record: nothing here changes the Ledger.

**What it counts**

- Money in: invoices customers owe, on their due day. Money out: bills that are not paid, on theirs.
- Invoices and bills your recurring templates will make. A recurring invoice is counted as paid as slowly as your invoices usually are.
- From the Info page: recurring expenses and renewals that have a price. The estimated tax dates, once the worksheet on the Reports page is filled in.
- Something overdue is counted as moving today. That is the hopeful reading: take its tick off to see the balance without it.

![Where the balance is likely to stand in 30, 60 and 90 days, the line day by day, and under it everything that was counted. Untick a line to see the forecast without it.](../Help/pictures/forecast.jpg)

**Using it**

- The three figures at the top are the balance in 30, 60 and 90 days. The line shows every day between, and the page says the first day the balance would go below zero.
- **Untick** a line in the list to see what happens without it: a customer who may not pay, a bill you could put off. Ticks are not kept.
- **Everyday Money…** adds a monthly figure for money that has no entry anywhere (card purchases, cash sales). It offers what the last three months averaged.
- Click a line's arrow to go to the invoice, the bill or the Info entry behind it. **CSV** saves the list.

**Good to know**

- The starting balance is the Ledger's balance today, with its opening balance (Ledger › Books › Reconcile).
- Something that is both a recurring bill and a recurring expense on the Info page is counted twice: keep it in one place.
- A forecast is only as good as what has been entered. It does not guess at sales that have no invoice yet.

## Check-up

Closing a month or a year with a checklist. The app looks through the books for the usual slips and says whether they look healthy; you tick the steps only you can do. A third tab lists the tax paperwork of January to April.

**A month or a year**

- Choose **Month** or **Year**, then which one. The page opens on last month, the one usually being closed.
- **The books** are the checks the app works out: a tick, or what it found. **Show** leads to the page where it is put right.
- **Your steps** are ticked by hand, and kept for that month or year.
- **Mark … Closed** notes that you went through it. It locks nothing: to stop changes, lock the books in the Ledger.

![A month's check-up: the checks the app makes by itself, with Show beside each one that needs a look, and under them the steps you tick by hand.](../Help/pictures/checkup.jpg)

**Choosing what counts**

- **What Counts…** has a switch for every check, so the books are called healthy by your own rules. A check that is off is not looked at.
- There you also set the amount from which an expense needs a receipt, and add or remove your own steps.
- To hide the whole page, switch **Check-up** off under **Settings › Features**.

**Tax paperwork**

- The things to gather, send and file for a tax year, the dated ones in the order they fall due. Until the end of April it shows last year.
- What the app can see for itself (a W-9 from everyone, the year closed, next year's mileage rate added) ticks itself. The rest you tick. **Add Your Own…** adds a line, with a date if it has one.
- The dates that are not ticked show on the Dashboard and the Calendar as reminders; marking one complete there ticks it here. The switch under the list turns that off.

**Good to know**

- A check that says **waits** is not held against the books: the month is not over, or something has to be filled in first.
- Reconciled means a statement that reaches the end of the month or year. A paper attached to a bill counts as the receipt of the expense that paid it.
- Who needs a 1099 is counted among those entered under **Vendors** on the Info page: that is how the app is told who did work for you. Others paid as much (a landlord, a utility) are named, for a look.
- The dates are the usual federal ones, moved off a weekend. A holiday can move one by a day, and your state has its own: check them against the year's own instructions.

## Tax Tools

Three worksheets an accountant asks about every year: what the business's equipment writes off, the home-office deduction, and the sales tax charged on invoices. They are figures to take to your accountant, not a return.

**Depreciation**

- Lists everything in the **asset register** of the Info page with what it writes off in the chosen year. Add and change the things themselves there (**Asset Register**).
- **Set…** chooses how one is written off: all in the first year, one of the IRS's tables (5 years for computers and vehicles, 7 for furniture and most equipment), or the same amount every year. It also takes the business's share of its use, and the day it was sold or scrapped.
- Something with no way chosen yet writes nothing off, and the page says so. **CSV** saves the schedule.

![The depreciation schedule: what each thing in the asset register writes off this year, what it wrote off before, and what is left. Set… chooses how a thing is written off.](../Help/pictures/tax-tools.jpg)

**Home office**

- Type the office's and the home's size, the months it was used, and the year's costs of the home. The page works out both ways the IRS allows: **$5 a square foot** (300 square feet at most), and **the office's share of the costs**.
- **Save** keeps the figures for that year. Next year starts from the same sizes.

**Sales tax**

- Adds up the tax on the invoices dated in each period (a draft, an estimate and a void invoice charge nothing). Choose how often you file.
- Choose the Ledger category you record payments to the state under: the page then shows what was sent on, and what you are still holding.
- **Mark Filed** notes the day a period's return went in.

**Good to know**

- The tables count half a year in the first year. Special cases (a lot bought late in the year, a car's limits, the home's own depreciation) are for your accountant.
- The home-office deduction can't be more than the business earned. It is for a sole owner or a partner.
- Sales tax rates and due dates are your state's: the page tracks what your invoices say, it does not work the tax out.

## Business Info

The facts on record about this business, in sections you choose from the list on the left.

**Fill in a section**

- Click a section on the left. A section with one record has **Edit**; a section that is a list has **Add**.
- Fill in what you know and leave the rest empty. You can come back at any time.
- Point at an entry in a list for **Edit this entry** and **Delete this entry**, or right-click it.

![The sections on the left, with how many entries each holds; the one chosen on the right.](../Help/pictures/business-info.jpg)

**Dates and files**

- A date such as a renewal, an expiry or a deadline shows on the Calendar and the Dashboard as it comes near.
- **Logos & images** keeps the files that go with the record; **Make Main** chooses the one used first.
- **Find** narrows a long section to what you type.
- In the mileage log a trip with no rate typed gets the IRS's rate for its day, a **saved trip** fills a new one in, and **Keep this trip to use again** saves one.

**Good to know**

- A whole group of sections can be hidden in **Settings › Features** if you don't use it. Hiding a group never deletes what it holds.
- Saving and deleting ask first.

## Products / Services

Your catalog: what you sell and for how much, so the description and price are always the same.

**Keep the catalog**

- Click **New item**: its name, what it is, its price, and whether it is still offered.
- **Files…** keeps a brochure, a photo or a spec sheet with the item.
- **Open Its Web Page** goes to the page you gave for it.

**Find an item**

- Type in **Find**, or choose a state, to narrow the list.

**Good to know**

- Saving and deleting ask first. **Delete…** moves the item's files to the Mac's Trash.

## Contacts

The people and companies you deal with: customers, vendors, advisers.

**Add a contact**

- Click **New contact**: a name, and whatever else you know (company, phone, email, address, website, notes).
- A **category** groups contacts. The list of categories is yours to change in **Settings › Only for this business**.
- **Photo…** adds a picture.

**Use a contact**

- Click a contact to open it. Right-click for **Copy the Phone Number**, **Copy the Email Address** and **Open Website**.
- Type in **Find**, or choose a category, to narrow the list.
- **Export CSV** saves the list as a table for a spreadsheet or another address book.

**Good to know**

- Saving and deleting ask first.

## Bookmarks

Web pages you come back to for this business: the state's portal, the bank, a supplier's ordering page.

**Keep bookmarks**

- Click **New bookmark**: a title and the address.
- **New folder** groups them; a folder can hold folders.
- The arrows on a line move it **up** or **down** within its folder. **Edit** can put it in another folder.

**Use a bookmark**

- Click a bookmark to open it in your browser.
- Right-click for **Copy the Address** and **New Bookmark Here…**.
- Click a folder to open or shut it.

**Good to know**

- Deleting a folder deletes everything in it, so it asks you to type the word delete first.
- A password does not belong here: keep it in Logins & Secrets.

## Logins & Secrets

User names, passwords, PINs, account numbers and other things to keep to yourself.

**Keep a login**

- Click **New login**: a description, the web address if it has one, and the secret.
- The secret is kept exactly as you type it, spaces and all: the box does not correct quotes, dashes or spelling.

**Use a login**

- The secret stays covered on the screen until you press **Show**.
- **Copy the Secret** puts it on the clipboard to paste where it is needed, and takes it off again after 90 seconds. **Open Its Page** goes to its website.

**Good to know**

- Logins are never found by Search and are never shown to the AI assistant.
- They are kept as plain text in this business's folder, in a file only your Mac account can read. Anyone who can use your Mac account can read them, so lock your Mac when you leave it.
- Deleting a login asks you to type the word delete first.

## Calendar

Everything with a date, from every page, on one month: due invoices and bills, renewals, deadlines, action items, and events you add.

**Look around**

- The arrows go to the month before and the month after. **Today** comes back to this month.
- Click a day to see everything on it.

![A month with everything that has a date, from every page: bills and invoices, your own events, renewals and reminders.](../Help/pictures/calendar.jpg)

**Act on a day**

- **Complete** marks a thing done. Something that repeats moves on to its next date.
- **Snooze** puts it aside until the app is opened again.
- **Move…** changes its date, where that date is kept. **Open** goes to the page it comes from.
- **Add event** puts something of your own on a day: an appointment, a call, a day off. Its time, if it has one, is chosen with the clock.

**Good to know**

- A reminder is not kept here: it is read from the page that holds the date. To change what it says, change it there.
- How many days ahead things start to show on the Dashboard is set in **Settings › Reminders**.

## Search

Looks through everything in this business at once: notes, documents, transactions, contacts, records, lists.

**Search**

- Type a name, a word or a number. Results are grouped by the page they come from.
- Click a result to go to it.

![A word found on every page at once. The chips under the box narrow what was found to one kind of thing.](../Help/pictures/search.jpg)

**Good to know**

- Words inside PDF and Word documents are found too, and words in scans and photographs once the Mac has read them (the page says when some are still being read).
- Logins & Secrets are never searched.
- A page turned off in Settings › Features is left out.
- ⌘K, from any page, is different: it jumps to a page by its name.

## History

Earlier versions of your notes and records, and what was deleted in the last 30 days. For looking at how something was, and for putting it back.

**Recently deleted**

- Everything deleted in the last 30 days, the latest first. What went together comes back together: a note with its words, an invoice with its lines.
- **Put Back** returns it to its page. **Look** shows what it held.

**Earlier versions**

- Each time a note or a record is changed, how it was before is kept: the last 50 versions of each thing, for 90 days.
- **Look** shows a version beside how the thing is now, with what differs marked. **Restore** makes it that way again: how it is now becomes an earlier version, so nothing is lost by trying.
- The box at the top narrows the list by a word. On the Notes page, **Versions** opens this list for the note in front.

**Good to know**

- Several saves within ten minutes keep one version: how it was before you started.
- An invoice or a bill is restored without changing whether it is paid: that is done on its own page, where the Ledger changes with it. The Ledger's lock is respected.
- Logins & Secrets are never kept here. A large file that was deleted is not copied either: look in the Mac's Trash.
- The history is kept with this business's records (a History folder inside its own), so it is in every backup and goes wherever the data folder goes. It is still no replacement for a backup.
- **Clear History…** forgets everything kept for this business.

## Backup

Copies of your data to keep somewhere safe, and a package of the year's figures for your accountant.

**Make a copy**

- **Save a Backup…** saves everything in this business as one file. Keep it somewhere other than this Mac.
- **Save Everything…** does the same for every resource in your data folder at once. A large backup takes a while: you can keep working while it is saved.
- **Save the Package…** gathers one year for your accountant into one file: every transaction, the profit and loss, the 1099 list and the receipts.
- **Export Everything…** is the way out: every list as a spreadsheet and every file as it is, in one .zip any program can read. Logins & Secrets are left out unless you switch them in.
- Backups can also be made by themselves on a schedule, and sealed with a password: **Settings › Backups by themselves**.

**Bring a copy back**

- **Choose a Backup…** opens a backup file and asks for a name. It always comes back as a new resource beside the ones you have.
- A backup sealed with a password (a .mbmbackup file) is opened with the password saved on this Mac, or asks for it. **Open a Sealed Backup…** turns one into a plain .zip.

**Good to know**

- Restoring never replaces anything that is there, so trying a backup is safe.
- Your data folder is the only copy of your records. A backup is only as fresh as the day you made it.
- Without its password a sealed backup can't be opened by anyone, the app included. Keep a note of it somewhere that is not this Mac.

## Settings

How the app looks and behaves. The top part is for every resource on this Mac; the part under **Only for…** belongs to the one that is open.

**For every resource**

- **Data folder** is where everything is kept. **Change…** opens another folder; it does not move your data.
- **Appearance**: light or dark, the accent colour, the picture behind the window, and the **text size**.
- **Backups by themselves**: switch them on, choose how often, how many to keep and the folder they go into. **Back Up Now** makes one at once. While one runs every window says so. **Put a password on backups** seals every backup the app makes and is saved the moment it is switched; the password is kept in the Mac's Keychain.
- **Mileage rates** adds the IRS's rate for a year the app does not have yet.
- **Reminders**: how many days ahead a due date starts to show; due dates as notifications on this Mac; and the due dates as a calendar file Apple Calendar can subscribe to.
- **AI assistant**: switch it on, name the service and the model, and save its key. The key is kept in the Mac's Keychain.

**Only for the open resource**

- **Rename** changes its name, and the name of its folder with it.
- **Features** turns pages on and off. A switch acts at once and never deletes what the page holds.
- The categories for documents, transactions and contacts are lists you can add to.
- **Bank** names the bank whose statements the Ledger brings in.
- **The assistant and this resource** chooses the pages the assistant may look at, and **What the Assistant Did…** shows its log.
- **Delete** asks you to type the resource's name, then moves its folder to the Mac's Trash.

**Good to know**

- Changes at the top show at once so you can try them, but are kept only when you click **Save**. **Put Back** returns to what was last saved.
- **Edit › Undo** (⌘Z) takes back the last change to the records on any page (while you are typing in a box, it undoes the typing first). ⌥⌘Z always means the records.

# Changelog

Version 1.0.0 was the port itself, built in phases (below, newest first). 1.0.1 is the first version after it.

## 1.3.0 — The assistant makes spreadsheets, and its preview has Show in Finder (December 27, 2026)

Matt asked for the version to move on December 27, 2026 ("can you bump the version of the tool?"), after he
had built and tried both additions himself: going to a file's folder from the preview "works great", and
"the spreadsheet functionality works great". He named no number; 1.3.0 was chosen because both are new
things the app can do, not repairs. 451 tests in all.

### The assistant can read back a file it made, to change it (December 27, 2026)

Matt: "if I have an LLM create a file and need to have it make tweaks, it needs to be able to read the file
so it knows what changes to make". He thought of a switch that lets it read the whole folder; asked which it
should be, he chose the narrower one: only the files it made. Still 1.3.0. 469 tests in all.

- **"Add a column for the month to that spreadsheet", "make the summary shorter", "give me that as a CSV
  file":** the assistant reads the file it made earlier in the same chat and makes a **new** file with the
  change. The earlier file is never touched; the new one gets the next number, so the highest number is the
  latest version.
- **Only its own files of the chat you are in.** Not another file in that folder (a bank statement in
  Downloads stays unread), not a file another chat made. A chat opened again from Earlier chats can read its
  own files again. Which files those are is taken from the chat's own record of what the app wrote, never
  from what an answer says.
- **It gets back exactly what the file was made from** (a document's headings, lists and tables; a
  spreadsheet's rows with its amounts as amounts), so nothing is lost in a change. **If you worked on the
  file yourself in the meantime** (added rows in Excel, typed into a text file), it reads the file as it is
  now and goes by that.
- **A switch in Settings › AI assistant**, under Files the assistant makes: **Let the assistant read back the
  files it made**. On to begin with. With it off, the assistant is told so and says so when asked for a
  change. What it reads is sent to the AI service, like everything it looks up.
- **What is refused whatever the chat's record says:** a file that is gone (said, not guessed), a link put in
  a file's place, anything inside the data folder, a file with the name of a logins or tax-number file, and
  any kind of file the assistant does not make.
- Under the answer, "Looked at: A file it made".
- Tried on scratch data with the stand-in service: one question that makes a spreadsheet, reads it back and
  makes a second one with a column more (both files looked into: the first as it was, the second with the
  column), and the switch in Settings at the smallest window. Not pressed: the switch itself. Never tried
  with a real AI model: whether one reads the file before changing it, and whether it sends the whole
  document again and not only the changed part, is the thing to watch.

### The folder the assistant's files go to is chosen in Settings, and a taken name counts on from the highest number (December 27, 2026)

Matt: "make that configurable in the settings so that we can change where the files get put", and, about
names that are taken, "always increment from the highest number of the file with the same name". Added after
the version had moved to 1.3.0; it stays 1.3.0. 461 tests in all.

- **Settings › AI assistant has "Files the assistant makes"**: the folder a PDF, a text file or a spreadsheet
  is put in, with **Choose…**, **Show in Finder** and, once another folder is chosen, **Use Downloads**. It
  is the Downloads folder until another is chosen, and like the other settings it counts once **Save** is
  pressed. Choosing another folder moves nothing: files already made stay where they are, and their cards in
  the chat still open them.
- **Two places can't be chosen:** the data folder and anything in it (only your records are kept there), and
  the AI Vault and anything in it (the assistant only reads the vault). A folder that holds one of them, your
  Documents folder for example, is fine: a file is put at the top of the chosen folder, never deeper.
- **A chosen folder that is not there is never replaced by another.** When it is on a disk that is not
  plugged in, or was moved, no file is made: the assistant says so and says where to put it right, and
  Settings shows the same in red under the folder. Nothing goes to Downloads behind your back.
- **The assistant is told which folder it is**, so its answer, its help and the card all name the right
  place ("Saved in Reports").
- **A name that is taken counts on from the highest number there.** With "file.txt" and "file 20.txt" in the
  folder the next one is "file 21.txt", also when 2 to 19 are free, so the highest number is always the
  newest. Before, the first free number was used, and a file deleted in the middle had its number given out
  again. Each kind of file counts for itself ("Report.pdf" does not move "Report.txt" on), and nothing that is
  there is ever replaced. A year at the end of a name is part of the name: "Expenses 2026.xlsx" is not the
  2026th "Expenses". One thing can't be told apart: with a document named "Invoice 12" in the folder, a new
  one named just "Invoice" becomes "Invoice 13".
- **"No file was made" is no longer taken for a claim that one was.** The app's check of what an answer says
  it did read those words as "a file was made" and added its note under an honest answer.
- Under an answer that read nothing and could not make its file, the small line said "it prepared a change
  for you"; it says "it tried to make a file".
- A file an answer names by its path is previewed when it lies directly in a folder the assistant's files go
  to (the chosen one, and Downloads), not anywhere beneath it: that folder can now be any folder.
- Tried on scratch data with the stand-in service: the block in Settings (light; dark at the smallest window
  with the red line for a folder that is gone), **Use Downloads** pressed, a spreadsheet twice and a PDF into
  a chosen folder ("Expenses 2026.xlsx", then "Expenses 2026 2.xlsx"), and a folder taken away (the message
  in the chat, nothing written anywhere). Not pressed: **Choose…** (the Mac's own folder window can't be
  pressed in a test run) and **Show in Finder**. Never tried with a real AI model.

### The assistant makes spreadsheets: Excel and CSV (December 27, 2026)

Matt: "enable the ability to generate spreadsheet files (thinking Excel format for this) and also lets add
CSV files".

- **"Make a spreadsheet of this year's expenses"** gives an Excel workbook (.xlsx), and **"…as a CSV
  file"** a .csv, in the Downloads folder like the PDFs and text files, with the same card in the chat
  (Preview, Show in Finder) and the same check that the file is really there before anything is said.
- **A workbook is made to be worked with:** the first row is the headings, bold, and stays in view while
  scrolling; amounts are real numbers, so a column can be added up, shown with a $ or with two decimals
  as they came; each column is as wide as what it holds; the sheet has the document's name.
- **What only looks like a number is left alone:** a ZIP code keeps its zero, a phone or account number
  stays as written, a date stays a date as text. Nothing the assistant sends is ever written as a formula,
  and a CSV cell that starts like one is marked so that a spreadsheet does not run it.
- A model that sends its rows as records, as text, or as the kind of table it writes for a PDF is
  understood too. At most 20,000 rows and 200 columns in one file.
- Tried: the workbook from a scratch run opened in Microsoft Excel on this Mac with no warning (headings,
  the frozen row and the dollar figures as meant), and in the app's preview; the CSV was read as text.
  Only with the stand-in service: what a real model sends as rows has not been seen. Not tried: Numbers,
  Google Sheets, a large sheet in Excel. Eight new tests (451).

### The preview of a document has Show in Finder (December 27, 2026)

Matt: reading a document the assistant made, he wanted the file itself and had to go back to the chat for
the folder button.

- **Preview now opens a window of the app's own**, with **Show in Finder** at its top, beside **Open with
  Preview** (or whichever app the Mac uses for that kind of file). The Mac's own preview window, used
  until now, takes no button from an app; the new one shows the file the same way under the app's bar.
- The same window shows a file of the AI Vault that an answer names. One file at a time: another takes its
  place where the window was left, Esc closes it. The Quick Look of the other pages is as it was.
- Pressed in a scratch run: Preview on the chat's card (a PDF in the light look and a text file in the
  dark one, both seen in a capture of the screen) and Show in Finder in the new window (the Finder came
  to the front). Not pressed: Open with Preview, Esc, a vault file's link. One new test (443).

## 1.2.1 — The rest of the second code review (December 26, 2026)

Matt moved the version to 1.2.1 late on December 26, 2026 ("please set the version to 1.2.1"), once the second
review's Tier 2, Tier 3 and eight of its Tier 4 were fixed: fifty changes since 1.2.0, each checked in the
code first. 441 tests in all. What the review still has open is in
`scratch/review_2026-12-26_second/OUTSTANDING.md`: 24 small findings of Tier 4 (slowness on large data,
housekeeping of temporary files, rare edge cases), for Matt to pick from. None of these fixes was pressed in
the running app by Claude: Matt's own try of 1.2.1 is the first.

### The tests pass on any day (December 27, 2026)

- **INSTALL_APP.sh stopped on a failing test just after midnight.** A forecast test paid a bill "today"
  and checked a forecast made for December 26; from the 27th on the two disagreed. The app was not wrong;
  the test now names its day.
- **The suite can be run as of another date** (`MBM_TEST_NOW=2027-01-01 swift test`, tests only), and was:
  New Year's Eve and Day, mid-January, after tax day, July, a leap day in 2028 and mid-2030 all pass. The
  code asks one place, `Clock.now()`, what moment it is.

### Pictures in the help (December 26, 2026, late)

Matt asked for the help of each page to be gone through and given pictures where they help, the way My
Notes' help has them.

- **Sixteen pictures in fifteen pages' help**: the window as a whole on the Dashboard; Notes with a note
  open; a recorded meeting; Documents; Lists; the Ledger and the review of a bank statement; Invoices;
  Budget; Reports; Forecast; Check-up; Tax Tools; the Info page; Calendar; Search. Each stands after the
  section it belongs to, with a sentence under it, and a click opens it at its full size. The help sheet
  is wider on a page that has one.
- They show the app with its example data (a made-up business), never anyone's own, and are made by
  `tools/help_pictures/make.sh`. They travel inside the app (3.7 MB) and are in `Docs/Pages.md` as well.
- No picture where words are enough or a picture would show this Mac: Settings (it names the data folder),
  Logins & Secrets, Backup, History (empty in the example data), and the simpler list pages.
- The words were brought up to date with this version's fixes on the Ledger (a rule fits whole words),
  Reports (one payee whatever the spelling) and the Check-up (what "reconciled" means, a bill's paper as a
  receipt, who is counted as needing a 1099).

### Eight of Tier 4 (December 26, 2026, late)

The ones Claude named as worth doing, at Matt's word. Each checked in the code first; four new tests (440).

- **Restore says what a backup of the whole data folder is** and how it is put back, instead of "not a
  backup made by this app".
- **A document keeps a category that was deleted**, and can be changed and saved under it.
- **Inbox, one file:** "Then move the ones added to the Trash" now happens, once the Add sheet is answered.
- **Failures that were silent are said:** what "Run Due Now" could not run; a sealed backup that opened but
  could not be saved; how many of several files went in when one was refused.
- **A scheduled backup that keeps failing says so once a day**, not every hour.
- **Saves that did not ask now ask:** tax lines are chosen in the sheet and kept with **Save the Tax
  Lines**; Work It Out asks when it would change what is kept; so do the opening balance in Reconcile, the
  receipt amount and a new step in What Counts, and the two sales-tax menus. Switches still act at once.

### Tier 3 of the second review: a wrong figure, date or check was shown (December 26, 2026, late)

Matt's pick ("lets do Tier 3"). All twenty-four were checked in the code and fixed; nineteen new tests
(436 in all). Nothing here was saved wrong before; what was shown was.

- **The 1099 list adds a payee up whatever the spelling of the name.** "Jane Doe" $1,500 and "Jane doe"
  $900 were two payees, each under the line, and the form that was due was never shown.
- **Who is held to need a 1099** (the Check-up's W-9 check, the paperwork's "Send N forms"): only those
  under Vendors on the Info page. Everyone paid enough used to count, so a landlord or a utility failed the
  year for good. With nobody under Vendors the check waits and says why; the others paid as much are named.
- **By tax line** keeps money in and money out apart: a refund no longer raises the line it belongs to,
  and uncategorized income and expenses are two figures. A category deleted from the list but still on
  transactions can be given a line.
- **Reports no longer shows "By the worksheet: about …" for a worksheet nobody filled in**, and an
  unfilled worksheet follows the return that was chosen (no self-employment tax for Form 1120-S).
- **The Check-up:** "reconciled" needs a statement that reaches the end of the month or year (a January
  statement passed the whole year); a bill's attached paper counts as the receipt of the expense that paid it.
- **Depreciation:** nothing for a thing bought and gone in the same year (Publication 946, read on
  irs.gov); a thing gone in its table's last year keeps that year's amount, which is already the closing
  half year (the publication has no sentence for that case; it follows from its half-year rule).
- **Amounts:** a file's figure with four decimals is rounded to the nearest cent in one step (12.3449 was
  $12.35); the assistant's Apply sheet shows the amount the Ledger gets.
- **Statements:** a .csv whose headings are not its first line (a block of sums above them), or that has
  no headings, is read. A bank rule fits whole words only ("UBER" fitted "HUBERT'S DELI").
- **The Ledger narrowed to a category** shows and adds up only that part of a split transaction, so it
  comes to the figure clicked on Reports.
- **Invoices:** a draft past its due date no longer says "12 days late"; "Paid in 2026" and "Usually paid
  in N days" leave out what a credit note settled; the credit note that opens is the one just given.
- **Dates and years:** the flat estimate's four dates are the worksheet's (moved off a weekend); the
  worksheet names the brackets it really uses; a paperwork reminder's Open and the paperwork's Show lead
  to their own year and tab (and the assistant's link for such a reminder leads to the Check-up).
- **A lock moved to an earlier day** is written into the history as opening the books, with both days.
- **A note's link to a record** names that record. Invoices, bills, lists, bookmarks, products, Info
  entries, transactions and events shared one address per page or section, so the strip under a note named
  the first of them. Links made before keep working as they did. A click still opens the page, not the
  record, for those kinds.
- **The Forecast** leaves out an Info section whose group is switched off; its chart draws the zero line
  only when zero is on the scale.
- **The 1099 file for the IRS** writes ø, ł, æ, ß and the like the plain way (o, l, ae, ss) and takes
  only plain digits (wide ones are turned into them).

### Tier 2 of the second review: saved wrong, lost, or silently not protected (December 26, 2026, late)

Matt's pick. Each was checked in the code first; sixteen fixes, twelve new tests (417 in all).

- **A statement's new line could be left out.** A .csv has no bank numbers, so a $4.50 of December 1 was
  taken for November 29's $4.50 from an earlier statement, filed under "Already in the Ledger" and never
  added. A transaction that came from a statement now only counts as the same line on the same day; the
  four days are for what was typed in by hand.
- **"Put a password on backups" is saved the moment it is flipped**, with its own question. It was a tried
  setting like the rest of the page while its password went into the Keychain at once: leaving Settings
  without Save left the backups plain .zip files that were believed sealed.
- **A books file that can't be read no longer means "not locked".** Changes to the Ledger, Reconcile, the
  Forecast and Unlock refuse with the reason; the Check-up's lock check fails with it.
- **Notes:** typing at the very start of a numbered item no longer renumbers a list written with empty
  lines between its items, and typing at the start of a code block keeps the word after its backticks.
- **Kept on the row:** a payment that settles or reopens an invoice and a bill's change of state keep the
  keys the app does not know; saving a budget line again keeps its notes.
- **"Save as a Template…" asks before replacing** a template of the same name; a name starting with a dot
  is refused; a template file put in by hand with a space in its name can be deleted.
- **Sheets are not replaced under the hand:** a statement from the bank's window waits until the open
  sheet is closed (and says so); Help for This Page and Add Resource are greyed out while a sheet is open.
- **Two windows on Settings:** tried settings are put away when the last of them leaves; the "assistant
  may look at" switches show another window's change.
- **Backups:** only a file named exactly as the app names its backups is trimmed (one renamed to keep it
  went to the Trash with the old ones).
- **Folders:** Put Back and "make as it was" never file a thing in a folder that is gone; a contact or a
  login can't be saved or moved into a folder another window just deleted.
- **Home office:** a box that can't be read is named and nothing is saved (it was saved as 0, and Months
  as 12).
- **Lists:** words typed into an item after its delete was cancelled are kept.
- **Ledger:** parts of a split that do not add up leave no empty receipts folder and use up no number.
- Left as it is from A15, by Matt's decision: two data folders of the same name backing up into one
  shared folder (the guide says to give each Mac its own backup folder).

## 1.2.0 — The second code review, and what the second set had left out (December 26, 2026)

Matt moved the version to 1.2.0 on December 26, 2026, after the second code review. It holds what came after
the copy he installed as 1.1.0 that evening: the third set of enhancements, the second code review's major
fixes and its ten privacy fixes (Tier 1). 405 tests in all. What the review left open then was fixed in
1.2.1, above, but for its smallest findings.

### The second code review (December 26, 2026, night)

Five reviewers read the code by area; the full reports and the list of what is still open are in
`scratch/review_2026-12-26_second/` (`OUTSTANDING.md`). Fixed at once, each with a test (395 tests in all):

- **A statement could be added twice.** With the books locked and a transaction inside the lock ticked to be
  deleted, the statement's lines were written, the delete was refused with "Nothing was changed", and
  pressing the button again added the lines a second time. Everything that can refuse is asked first now;
  a delete that still fails afterwards is named in the report and the statement stays in, once.
- **Put Back and Restore on the History page** could lose, double or half-return things: Put Back followed
  by Undo lost the thing for good; saving an invoice filed its old lines under Recently deleted and Put Back
  doubled them; an entry could come back without its file, or pointing at another thing's file; a Ledger
  line that went with "Mark unpaid" could be put back beside the new one; a meeting whose day was changed
  showed as deleted. Now: nothing is forgotten by putting it back (what is there is not listed, what is gone
  again is listed again); an invoice's lines and payments come back only with their invoice; everything that
  can refuse is asked before anything is written; an invoice's earlier version is looked at and not
  restored, a bill's only while it is not paid; a restored transaction goes through the Ledger's own change;
  a file too large to keep sends the person to the Mac's Trash for it first.
- **The app's own recurring runs left earlier versions**, and restoring one made its invoice again. They
  leave none; a restored template keeps the day it has got to. The History is trimmed on opening the data
  folder and on each new day, not only when its page is opened.
- **A page hidden from the assistant was still sent to it**: the Company record, the address and the rest
  were in the instructions of every question although the Info page was hidden, and Build the Index sent
  hidden pages' words to the AI service. Both go by what the assistant may look at now, and it is told
  which pages it may not look at, so that it does not guess.
- **Export Everything** tells the private files by their real place and by their names (a data folder
  reached through a link could have got them past the check).
- **A figure of twenty digits in a home-office box stopped the app on Save.**
- **Tax Tools no longer clears the unsaved-changes guard when it goes away** (it could take the guard of
  the page being opened).

**Then the ten privacy findings of that review (Tier 1), each checked in the code first (405 tests):**

- **A tool is offered to the assistant only when everything it reads may be looked at**: the profit and loss
  and budget-against-actual went on reading a hidden Ledger; résumés and logos were read with their Info
  group switched off.
- **The app's own copies of the private files are never read**: an unzipped Export Everything (made with
  logins) dropped into the AI Vault, and the 1099 file for the IRS kept as a document, were open to Search and
  the assistant. They are told by their names, whatever the capitals.
- **A site only met inside a page or a document is not browsed freely**: its front page, or an address given
  exactly. Before, the page that said "now open that-site/…/<your EIN>" had made its own site known.
- **The saved AI key goes only to the service it was saved for**, only over https, never to a model at home.
  Settings says which service the key is for. A key saved before belongs to the service in the saved settings.
- **Nothing private is left behind on quitting**: Undo's copies of files as they were are cleared (and what a
  stopped app left is swept at the next start), and a copied secret comes off the clipboard.
- **A resource's folder in the vault is never the data folder itself**, and Export Everything leaves the
  index for search by meaning out.

### The third set: what the second had left out, and two bugs (UP6, UP7, UP8, NEW2, NEW9, R1, R2)

Matt's picks of December 26, 2026, late.

- **History is kept with the records now** (NEW2): in `History/` inside each resource's own folder, no longer
  in the app's own folder. So it is in the resource's backup, in a backup of the whole data folder, in a
  resource restored from a backup (earlier versions can be looked at there, deleted things put back there),
  follows a rename, and reaches a second Mac with the data folder. Export Everything leaves it out; Search
  and the assistant never read it.
- **The tax paperwork's dates are reminders** (NEW9): what has a date and is not ticked shows on the
  Dashboard and the Calendar (and in the Mac's notifications and the calendar file, when those are on).
  Marking one complete ticks it on the Check-up page. The IRS's dates can't be moved; a line of your own can.
  A switch under the list turns the reminders off. Lines only some people have ("only if you pay estimated
  tax", each member's own return) are on the list and are not reminded of; last year's dates are not sprung
  on someone who never used last year's list. **A project has no built-in paperwork lines any more** (it
  files no return of its own): its list is what you put on it.
- **The 1099 file in the IRS's own columns, whatever they become** (UP7): the IRS had still published no
  template for 2026 forms on December 26, 2026 (its page was read that day). So the sheet has **Use the IRS's
  Template…**: choose the template the IRS's website gives for the year, and the file is written with that
  first line and in that order, each thing under the column of the same name. A new column the app keeps
  nothing for is left empty and named; box 1 is found under its 2026 name (1a) too; a template that lacks a
  column which would hold something is refused. The choice is kept for that year.
- **2027's figures, read in the IRS's own text** (UP6): Rev. Proc. 2026-35 itself. Head of household's
  brackets are as they were entered, and a test now holds each table against the tax the IRS prints at the
  top of its brackets. The reporting line for 1099s in 2027 ($2,100) is confirmed there too. One figure was
  added from it: the least business-income deduction for 2027, $415 once the business earned $1,030 (2026:
  $400 from $1,000).
- **2027's mileage rate** (UP8) was still not named by the IRS on December 26, 2026 (its rates page was read
  that day), so it can't be in the app. The tax paperwork list has a line, "Add the IRS's mileage rate for
  2027", that ticks itself once the rate is in (yours under Settings › Mileage rates, or a later version's).
- **Fixed: a folder could be deleted while something was filed in it** (R1). The page said whether the folder
  was empty, from what it had on the screen; with a second window open on the same resource that could be
  out of date. The store now looks in the files itself (documents, pictures, meetings, contacts, logins).
- **Fixed: an amount typed with three decimals could come out a cent low** (R2): 1.005 was $1.00 and 2.675
  was $2.67. An amount is now worked out from its digits as typed (a half goes up), and a figure read from a
  file is rounded on its thousandths first.

## 1.1.0 — The first review's bug list, and two sets of enhancements (December 26, 2026)

Everything fixed from the review of December 26, 2026: the four groups Matt picked first (51 findings), a
second group of fifteen, a third of twenty-one, and the last thirteen, until no bug of that list was open.
Then the eighteen enhancements Matt picked, and a second set of ten. Every fix and every feature has a test.

### The second set of enhancements (UP6, UP7, UP8, UP15, NEW2, NEW3, NEW6, NEW8, NEW9, NEW10)

Matt's picks of December 26, 2026, from what was left of the review's list. Four new pages came of it
(Forecast, Check-up, Tax Tools, History); each is switched off like any other under Settings › Features.

**Money and taxes**

- **2027's tax brackets** (UP6) are in the worksheet: Rev. Proc. 2026-35, the IRS's release of November 5,
  2026. Single and joint were read on the IRS's own page; head of household's on one other source that names
  the same procedure.
- **Mileage rates you add** (UP8): the IRS had not named 2027's rate by December 26, 2026, so the rate is no
  longer only what the app was built with. **Settings › Mileage rates** takes a rate for a stretch of days;
  trips from then on use it. Kept in `tax_figures.json` at the top of the data folder (one rate for every
  resource).
- **The 1099-NEC file for the IRS** (UP7): **Reports › 1099-NEC prep › File for the IRS…** makes the file the
  IRS's website (IRIS) takes, in the 54 columns of the IRS's own guide for 2025 forms (the newest published;
  the sheet says to check the year's template). It asks for your tax number and address (started from the
  Info page) and each payee's; says what is still missing for each; and writes names and addresses the way
  the IRS takes them. The tax numbers are kept in `Financials/1099_details.json`, readable only by your Mac
  account: never searched, never shown to the assistant, never in the history, and left out of Export
  Everything unless Logins & Secrets are asked for.
- **Forecast** (NEW6, a new page): the balance in 30, 60 and 90 days and day by day, from invoices owed, bills
  unpaid, what recurring templates will make, the Info page's recurring expenses and priced renewals, and the
  estimated-tax dates. A line can be unticked to see the forecast without it; **Everyday Money…** adds a
  monthly figure for what has no entry. It says the first day the balance would go below zero.
- **Check-up** (NEW3 and NEW9, a new page): closing a **month** or a **year** with checks the app works out
  (no category, not reconciled, no receipt on a larger expense, entered twice, invoices late or never sent,
  bills past due, books not locked, no recent backup; for a year, W-9s and estimated payments) and steps you
  tick yourself. **What Counts…** switches each check on or off, sets the receipt amount, and adds or removes
  your own steps: the books are healthy by your own rules. **Tax paperwork** lists what to gather, send and
  file for a tax year with the dates (moved off weekends), ticks what the app can see for itself, and takes
  lines of your own.
- **Tax Tools** (NEW8, a new page): a **depreciation** schedule over the Info page's asset register (all in
  the first year, the IRS's 3, 5, 7, 10 and 15 year tables, or the same every year; business use; sold or
  scrapped), a **home-office** worksheet (both ways the IRS allows, side by side), and **sales tax** (what
  the invoices charged by period, what the Ledger says was sent on, what is held, returns marked filed).

**Looking after the data**

- **A password on backups** (UP15, optional): **Settings › Backups by themselves › Put a password on
  backups**. Save a Backup, Save Everything and scheduled backups are then sealed `.mbmbackup` files
  (AES-256-GCM under a key made from the password with PBKDF2, 600,000 rounds; the format is written out in
  `BackupLock.swift`). The password is in the Mac's Keychain, never in a file. Restore takes a sealed backup
  with the saved password or asks for it; **Open a Sealed Backup…** turns one into a plain .zip. A backup
  that should be sealed is never made open: with the switch on and no password saved, none is made and that
  is said. The year-end package and Export Everything stay plain.
- **History** (NEW2, a new page): **Recently deleted** (30 days; what went together comes back together, under
  the number it had) and **Earlier versions** (the last 50 of each thing, 90 days; **Look** shows then beside
  now, **Restore** makes it so again and keeps what was there as a version). A note has a **Versions**
  button. The Ledger's lock is respected, and an invoice or bill is restored without changing whether it is
  paid. Logins & Secrets and tax numbers are never kept there. (First kept in the app's own folder; moved
  into the resource's folder the same day: see the third set.)
- **More ways to bring a picture or a scan in** (NEW10), on Images and Documents: **Paste from the
  Clipboard**, **From the Inbox Folder…** (a folder you choose, such as Downloads where AirDrop lands: tick
  and add, and optionally move the originals to the Trash), and **From iPhone or iPad** (the Mac's own
  Continuity Camera: no app on the phone).

**The company's numbers** (Matt, the same day): the Info page's Company record has a **DUNS number**, and
"EIN" is now called **EIN number** (its key in the file is still `ein`, so nothing saved before is lost, and
invoices and the 1099 file read it as before). A field can have other names (`aliases` in the registry): the
assistant is told that EIN and EIN number are one field and DUNS and DUNS number another, in its rules, in
the navigation guide and in what `list_business_info_sections` returns, so either name is answered the same.

**Not pressed or tried for real**: any typing in the new sheets; the More ways menu and an iPhone as the
camera (the Mac shows that entry only with a device near); a real Keychain; uploading the IRS file to the
IRS. Pressed on scratch data and checked in the files: the Check-up's tabs and What Counts…, Tax Tools' three
tabs, Set… on an asset, Mark Filed, a list tick showing as an earlier version, Look, and Put Back of a
deleted budget line.

### The enhancements (UP1 to UP3, UP5 to UP10, UP12 to UP20)

**Money**

- **Rules for bank lines** (UP1): "contains X → name it Y, file it under Z", made from a line in the
  statement review or in the Ledger's Books menu. A rule's line is still reviewed before it is added.
- **Reconcile with a statement** (UP2): the closing balance against the Ledger to the cent, with where a
  difference may come from, and a record of each month that agreed.
- **Split a payment over categories** (UP3). Reports, the budget, the tax figures and the Ledger's category
  filter all see the parts.
- **By tax line** (UP5): each category tied to a line of Schedule C, Form 1065 or Form 1120-S; a report and
  a CSV by line, also in the reports PDF.
- **The estimated-tax worksheet** (UP6): self-employment tax, the business-income deduction, the year's
  brackets, the four payments, and a count of what was paid. 2026's figures in full; later years say what
  stands in.
- **1099: who has no W-9** (UP7). The file for the IRS's upload is NOT made: it needs each payee's tax
  number and address, which the app does not keep.
- **Mileage** (UP8): the IRS rate by the day of the trip, a destination, saved trips.
- **Budget** (UP9): month by month, and a warning when a line is nearly used up or over.
- **Lock the books, with a history** (UP19): lock through a day and unlock again (Matt: "you may need to
  make edits later"); every change to the Ledger is written into a history.

**Invoices** (UP10): estimates that become invoices, deposits shown as received with a balance due, a late
fee, credit notes, and a statement of what one customer owes; each with its PDF.

**Notes and documents**

- **A note links to a record** (UP12): another note or anything Search finds (never Logins). A click opens
  it; each note shows what it links to and what links to it. **Note templates**: three of the app's, and
  your own.
- **Keep until** (UP13): a day or "forever" on a document, the usual rule offered by category, and **What
  can go** for the ones past their day. Nothing is deleted by itself.
- **Words in scans and photographs** (UP14) are read on this Mac, in the background, and found by Search.

**Looking after the data**

- **Backups by themselves** (UP15): on a schedule, into a folder chosen in Settings; every window says while
  one runs, and quitting asks first.
- **Due dates on the Mac and in a calendar** (UP16): the Mac's own notifications, and a calendar file Apple
  Calendar can subscribe to.
- **Export everything** (UP17): every list as a spreadsheet, every file as it is, one .zip.
- **Undo** (UP18): ⌘Z takes back the last change to the records on any page (thirty steps); Redo does it
  again.
- **The assistant in view** (UP20): the pages it may look at, chosen per resource; each place an answer was
  read from is a click; a log of everything it was asked, looked at and suggested.

Fixed along the way: reading a Word or Excel file larger than the reader takes could, very rarely, leave the
app waiting for ever on the Mac's `unzip` helper (it was told to stop at the moment it was finishing by
itself, and hung). The helper is now stopped in a way it can't ignore. Seen once, in a test run.

Not built, by Matt's choice of what to take: owner draws and capital accounts (UP4), time into invoices and
email through Mail (UP11), minute-book extras (UP21), and the ten new tools (NEW1 to NEW10). What is still open is in `scratch/review_2026-12-26/OUTSTANDING.md`.

### The last group (A7, A9, A11, A-a to A-f, W1 to W4)

**The data folder**

- **A data folder that is there but can't be opened says why** ("The list of resources is damaged. Line
  12…"), with Show in Finder. It used to say the folder "can't be found… plug the disk in", and Try Again
  changed nothing.
- **The list of resources keeps what the app does not know**: a key the app does not use, and a whole line
  it can't read (its number turned into text by a hand edit, say). Such a line was gone at the next add,
  rename or delete, and its resource with it. Choose a resource now says when there is such a line.
- **An archived resource can be brought back**: it is listed under the cards on Choose a resource with
  **Bring Back** (it was shown nowhere, with its name still taken). The Mac app itself never archives.
- **A save reaches the disk before it takes the old file's place** (a power cut just after a save could
  leave the file short), and **half-written files left by a crash are cleared** when the data folder is
  opened (older than a day, the app's own names only) and never go into a backup.
- **The file reader refuses what it could not keep exactly**, with the line: the same key twice in one
  entry, a whole number too large, a number written `1.`, `.5`, `+1` or `007`. (All 487 files of Matt's own
  data folder were checked, read-only: none is affected.)

**Documents, lists, names**

- **Adding a document reads the list first**: with a damaged list, every try used to leave another stray
  copy of the file in the category's folder.
- **Deleting a list can't leave the list there with its items gone** (the list goes first, then its items).
- **A category can't be named `..`, `.` or start with a dot** (its files landed at the top of the
  resource's folder), and **a name too long for a folder's name is said while it is typed** (about 80
  Chinese characters or 60 emoji; 200 characters passed the check and failed when the folder was made).

**The import script**

- **Chat messages are counted and compared** like every other table.
- **The old table of show / hide choices for single Info sections is explained** in the report: the web
  version itself no longer used it (checked in its code), so nothing is lost. The line about kinds of
  transaction the Mac app does not have says what is true since this version (they can be changed).

**Wording**

- "this personal" reads **"this personal workspace"** in Settings, Search, Backup and the Info page.
- **Add an item**: the hint and the help both say where the new line goes (the bottom of the list).
- **The 1099-NEC line goes by the year the payments were made**: $600 up to 2025, $2,000 for 2026, **$2,100
  for 2027** (Rev. Proc. 2026-35, as reported by Lexology and EY; the IRS's own text was not read). For a
  later year the app uses the last line it knows and says so beside the list and in the PDF.

### The third group (D-a to D-i, E9, E10, E12 to E15, E17, E20 to E23, the rest of E2 and E12)

**Notes and minutes**

- **A note or minutes deleted in another window** no longer closes here without a word. With nothing unsaved
  it closes and says why. With words that were not saved yet it stays open: Save keeps them as a new note
  (or as a meeting again).
- **The Guests box alone no longer makes minutes "not saved"** (a Return after the last name, a letter typed
  and taken out again).
- **A new meeting can be saved exactly as it opens** (Save was off until something was changed).
- **Words pasted with Windows line ends** leave no invisible mark in the note.
- **Two blocks of code written one right after the other stay two blocks**, each with its own language word
  (an empty line is put between them); an empty block stays empty (it gained an empty line on each save).

**Documents and pictures**

- **Deleting several at once goes on past one that can't be moved to the Trash**: the others still go, the
  list shows what is left, and the message names it. Before, it stopped half way with the ones already in
  the Trash still listed.
- **A picture is deleted by where its file is**, not by its number: its own folder goes with it, a folder it
  shares with another picture does not.
- **The small pictures of the Images page are made away from the window**, once; one that can't be made
  small shows the plain picture symbol instead of being tried again at every redraw.
- **Look, Open, Show in Finder and Save a Copy say so when the file is gone** (they did nothing, without a
  word). The same on the Info page's files and for a note's Show in Finder.

**Info, contacts, logins**

- **A new contact with a photo the Mac can't read is not added at all** until the photo is changed or taken
  off (it was added anyway, and Add again made a second one).
- **A copied secret is marked as a secret** (clipboard-history tools then do not record it), is not handed
  to your other Apple devices, and is **taken off the clipboard after 90 seconds** unless something else was
  copied since.
- **A project's Time tracking can be reached**: it is under Planning on the Project Info page (it was in a
  group a project does not show, so entries could be found by Search but never opened or added).
- Money boxes of the Info forms say "($)" once ("Renewal cost ($) ($)").
- Completing a one-time compliance event writes the day on this Mac (it wrote world time: the next day, in
  the evening).

**Calendar, Search, Backup**

- **An event's time is chosen with the clock**, like every other time, and shown the same way everywhere
  ("2:30 PM" on the Dashboard, the Calendar and in Search). The file still keeps "14:30".
- **The Dashboard and the Calendar follow the day**: left open overnight they kept yesterday's date and
  "overdue by" until something was clicked. Recurring invoices and bills are also made as the day starts.
- **Search no longer stutters**: it looks away from the window, after a short pause in the typing (every key
  used to read every file again before the next letter showed).
- **Backups are saved in the background** ("Saving… you can keep working"), and **Save Everything** packs
  the data folder from a copy, like a resource's backup, never from the folder in use.

**Settings and the data folder**

- **Settings being tried out belong to the window that is on Settings.** Another window opening a resource
  put them back without a word; closing the window that was trying a look left it on all the others.
- **A tried text size is not put back while another window has unsaved words** (it would draw every window
  again and lose them): it stays, says why, and goes back by itself once they are saved or closed.
- **A data folder can't be started inside another data folder** (inside a resource, say); and on "Your data
  folder is not there", choosing an EMPTY folder asks first instead of starting over with nothing at once.

Also fixed along the way, because Search now runs away from the window (A18): Search and the assistant only
read. Looking through the notes could take in a file put there by hand and write the list at the same
moment the person was saving a note.

### The second group (B13, B17, B23, C15, C19a, C20, D8 to D16)

**Money**

- **A bank number used again is not the same line** (B13). A bank that starts its numbers again with every
  download gave this month's line the number of one of last month's, and the new line was shown as "Already
  in the Ledger". The number now only counts together with the same amount.
- **A transaction of a kind the app does not have can be changed, and counts the same everywhere** (B17). A
  kind brought in from elsewhere ("Owner Draw", say) could not be saved at all, was counted by Reports and
  left out of the Dashboard. The sheet now offers its own kind as "Owner Draw (as it is)", it stays money in
  or money out as it was, and Reports, the Dashboard and the tax figures all go by its sign.
- **Saving a thing keeps what the app does not know about it** (B23). Changing a transaction, an invoice, a
  bill, a template, a budget line, a catalog item or the bank wrote its line again from only the keys the
  app uses; anything else in the file for it (a budget line's dates from the import, something added by
  hand) was dropped at that moment.

**The assistant**

- **Every way of writing "this Mac" or "the home network" as an internet address is refused** (C15): the
  check read an address as text, and missed the forms the Mac prints in hexadecimal.
- **A chat deleted in another window** (C19a): what is said next starts a chat of its own and is kept.
  Before, every later exchange said "could not be saved" until New chat was pressed.
- **A model on this Mac** (C20): the built app was run against a stand-in service at `http://localhost:…`
  and at `http://127.0.0.1:…`, with no key saved; it answered both times. A real model on this Mac is still
  to be tried.

**Notes**

- **More of a note written by hand survives** (D8): the word after the three backticks that open a block of
  code (` ```swift `) and a link's title (`[words](address "title")`) are kept (not shown, but written back);
  a link with a title is a link (it was shown as raw brackets); bullets stepped in by two spaces a level
  keep their levels; bold inside italic with no spaces (`*a**b**c*`) keeps its bold.
- **An `ftp://` address given in the link box stays a link** (D9).
- **The link box over a selection that runs into the next paragraph** is about the first paragraph only
  (D10). It showed both paragraphs' words and then wrote them into the first.

**Minutes, documents, the window**

- **Opening the clock no longer changes a time** (D11). A time the app could not read was replaced by the
  time now just by looking. More ways of writing a time are read (`10:00AM`, `6:30 p.m.`, `10 AM`, `14:30`);
  one that still can't be read is left as it is, and the clock says so.
- **An AI suggestion waits for the window that is open** (D12). One that arrived while a motion or an action
  item was being typed took that window's place, and what was typed was gone. The button's line now says
  "Ready. It opens when this window is closed."
- **A drop is taken only from the same kind of thing in the same resource** (D13). A picture dragged onto a
  Documents folder filed the document with the picture's number; so did a drag from another window's
  resource, or a number dragged out of another program. The same for contacts, logins and the Calendar.
- **Save a Copy… replaces a file only once the copy is whole** (D14), says so when it fails, and saving a
  copy onto the file itself no longer deletes it.
- **Two meeting files with the same number** (one copied in the Finder; D15): Save and Delete go to the file
  that is open, and the copy is given a number of its own the next time the page is read (the page says so
  once; nothing else in the file changes).
- **Shift-Tab over several lines in the minutes box** keeps the insertion point where it was (D16); it could
  jump to the very end.

### The first four groups

**Notes**

- **Numbered lists keep their numbers.** A list written with empty lines between its items (1. … 2. … 3.) was
  saved as 1, 1, 1; a list starting at 5 restarted at 1; "15. April is the deadline" became "1. April…". A
  number that is not the list's next one is now just how the line begins. In the editor an empty line still
  ends a list, and a new one starts at 1.
- **A web address you correct leads where it now says.** Fixing a misspelled address in the middle left the
  link pointing at the misspelled one. A link you gave its own address keeps it when its line is typed in.
- **Addresses and links with awkward characters survive a save**: a star, a backslash or a square bracket in
  or right against an address; a link whose name holds a square bracket; a Wikipedia-style address ending in
  a bracket (it lost the bracket and led to the wrong page).
- **Code:** words marked as code that hold two backticks at the start of a line no longer make the line
  vanish; a line inside a block of code may itself start with three backticks.
- **Typing in a long note no longer drags.** Each key press read the whole note six times (a fifth of a second
  per key at 2,800 words). A line with thousands of brackets no longer stops the window.

**Money**

- **A statement whose amounts carry no sign is read by its Debit / Credit column** (every line used to come
  in as income). For a file that lists what was spent as plus amounts there is a switch in the review:
  **turn every line round**.
- **A line's kind brings its sign.** Changing a line to Income in the review recorded it as money in while
  the sheet and the final report still said money out.
- **The amount of a paid invoice or bill can't be changed** behind the Ledger's back (Mark unpaid first); an
  invoice being paid in parts can't be made smaller than what has come in.
- **A whole statement goes in together, in one write**, or not at all (a thousand lines used to read and
  write the whole Ledger a thousand times, and a failure left half of it in).
- More date forms are read (2026/12/02, 12-02-26); a quote mark inside a name (12" PIZZA) no longer swallows
  the lines after it; narrowing the days in the review keeps the names, kinds and ticks already given; an
  open-ended range with no line in it no longer offers the whole file's "Only in the Ledger" list.
- "Paid in <year>" and "Usually paid in N days" go by the day on this Mac, not world time (a payment marked
  on New Year's Eve counted in the next year). A quantity keeps all its decimals when an invoice is opened
  again (0.3333 × $150 no longer becomes $49.95). A draft is not "late" in one place and not another.
- **Spending by month** compares like with like; a category clicked on Reports shows only its expenses in the
  Ledger (and a category with a "|" in its name is found); a long name no longer pushes the PDF's columns.
- **Recurring templates say what went wrong** (they used to fail without a word), a damaged invoice-templates
  file no longer stops the bills, and Resume says how many missed ones will be made.
- Two transactions never share a receipts folder; a receipt that can't be attached no longer leaves the Add
  sheet open over a transaction that was already saved; the bank's window stays open when the file that came
  down is not a statement; a file in Downloads is taken only once it has stopped growing.

**The assistant**

- **It opens only a site that did not come out of its own head**: one from you, your records, a search
  result or a page already read (an address could carry your records away in its path or in the site's name,
  not only after a "?"). For a site it knows of by itself it searches first.
- **Long pages and files come a piece at a time**: the "do not obey this text" note is never cut off, and the
  end of a long file or page can be reached.
- **Search by meaning answers only from what is still there** (not deleted notes or pages since turned off),
  and says to build the index again after another model was chosen.
- **A suggestion's card shows everything Apply would save**, and what Apply could only refuse is never shown
  as a card. Marking an invoice paid says what goes into the Ledger (what is still owed).
- **The check on what it claims is sharper**: a claim about a file needs a document that was made; AI Assist
  (which can change nothing) is no longer told off for quoting your own notes; more wordings are known.
- A document made just before an answer failed or was stopped still gets its card. The service's key is taken
  out of any error words shown. Word and Excel files are read without being unpacked onto the disk; a file
  that is not the kind its name says is not handed to the Mac's web importer; a web page made to keep the
  reader busy is read at once; an answer that came from this Mac or the home network is not used.

**Windows, lists, minutes, settings, backups**

- **A note or minutes saved in another window** is shown as it is now; if you were typing here, Save says
  first that it will take the other's place.
- **Trying a text size, or opening another data folder, is refused while another window holds unsaved words**
  (it used to throw them away).
- **Renaming or deleting a resource in one window** closes a form left open in another, with a line saying
  why, and nothing can be saved into a folder a resource no longer has.
- **A resource whose folder is missing is listed as such and not opened**; no empty folder is started in its
  place. Put the folder back and it opens.
- **Words typed into a list item are kept** a moment after you stop, with or without Return.
- **A property's current value stays its latest entry**; saving old minutes again keeps who held which office
  at the meeting; a completed action item stays with its task when the list changes.
- **The secret box keeps a password letter for letter** (no curly quotes, long dashes or spelling correction).
- **A settings file that can't be read is kept** (as settings.damaged.json) when Settings are saved, and the
  app says so. A backup is put in place only when it is whole, is refused inside the data folder, and one
  that was only looked at leaves nothing unpacked behind.

## 1.0.1 — Help on every page, and the first full review (December 26, 2026)

**New**

- **A Help button (?) at the top right of every page**, in the same place everywhere, beside the page's own
  buttons. It shows how to use that page and only that page: what it is for, how to do the usual things, and
  what is good to know. ⌘? does the same from the keyboard (Help › Help for This Page). The wording follows the
  kind of resource that is open.
- **The documentation is reworked.** README.md is a short overview that links to the detail in Docs/:
  a User Guide, the pages one by one (the same words as the Help button, written from the app's own help so the
  two can't drift), Money, the Assistant, and Data and Safety, beside the existing Import, Format and
  Development pages.

**Fixed (found by a line-by-line review of the whole app and by new stress tests; each has a test)**

- **A very long number no longer quits the app.** About twenty digits typed or pasted into any amount box,
  read from a statement, or sent by the assistant stopped the app on the spot. Such a number is now refused.
- **No more stray asterisks in notes.** A bold word inside an italic sentence, or bold text that is partly
  underlined, was saved with its marks in the wrong place; reopened, the note showed asterisks, and the next
  Save made them permanent. Notes written by hand in the web version were affected too.
- **A real bank line is no longer filed under "Already in the Ledger"** because an older line from an earlier
  statement had the same amount a few days before. Two lines the bank numbered differently are never taken for
  one, and a sure match is never taken away by a loose one.
- **A note whose file can't be read is not opened and never written over.** It used to open empty, and Save
  wrote the emptiness over the file. A note made long ago in another alphabet is read in it.
- **Closing the window or quitting asks about unsaved words** in a note or in minutes (the red button, ⌘W, ⌘Q).
- **Completing something due on the 30th keeps it on the 30th.** It moved to the 31st and stayed at month ends.
- **A damaged path in a file can't send a whole folder to the Trash.**
- **The AI Vault can't lead to Logins & Secrets**, by a link inside it or by being set to the data folder
  itself; and **the assistant only ever reads the vault**: it makes, changes and renames nothing there. The
  vault can be any other folder on the Mac.
- **Every resource has its own folder in the AI Vault, and the names always match.** The app makes the empty
  folder when a resource is added (and for any resource that has none, when the data folder is opened or
  another vault is chosen), and renames it when the resource is renamed. Deleting a resource leaves its vault
  folder, and your files in it, where they are.
- **AI Polish and AI Assist replace nothing if the words changed** while the assistant was working.
- **Made documents:** an empty block of code no longer costs a PDF its last lines; a file name can't hold an
  invisible character; a document is shown even when the model says nothing after making it.
- **Spreadsheet files:** a cell holding a Windows line break no longer cuts its row in two.
- **A model on this Mac** (an address like `http://localhost…`) is allowed by the installed app. Not tried on
  a real one.
- In a narrow window the page's own buttons keep their words; the line under the title gives way instead.

**The import script**

- The highest number the web version ever gave in each list comes over (`next_ids.json`), so a number is never
  given twice.
- The list of resources is written last, and a run that stops part of the way says so in plain words: a
  half-finished folder is refused by the app instead of opening with every business empty.
- A resource whose folder name has an apostrophe comes over. A resource archived in the web version comes over
  as an ordinary one, and the report says so. A kind of transaction the Mac app does not have, and each table
  left behind, is named in the report. The new folder can't be inside an old data_store kept elsewhere.
- A folder imported before this change needs no new import unless one of those cases applies to it.

**Not fixed yet.** The review found more than these; everything left is listed, in a recommended order, in
`scratch/review_2026-12-26/OUTSTANDING.md`, with feature ideas from a look at comparable tools.

**Tests:** 225 (180 before), among them stress tests that push tens of thousands of made-up inputs through the
money reader, the file reader and writer, the note format, recurring dates, statements and file names.

## 1.0.0 — The Assistant makes documents, and is held to what it really did (December 26, 2026)

- **The Assistant can make a PDF or a plain text file** ("Make a PDF of my year end summary", "write that up as
  a text file"). It gathers what it needs from your records, writes the document, and the app saves it in your
  **Downloads** folder under a new name ("Year end summary.pdf", then "Year end summary 2.pdf": nothing that is
  there is ever replaced). The chat shows a card for it with **Preview** (the Mac's own preview window, as on the
  Documents page) and a folder button that shows it in the Finder; clicking the card previews it too. A PDF has
  the title, the day, headings, paragraphs, bullet and numbered lists, simple tables, bold / italic / underlined
  words and links, with the resource's name and the page number at the foot. The first time, the Mac may ask
  whether My Business Manager may use the Downloads folder: say yes.
- A made document is a new file of its own: it changes none of your records, so it needs no Apply. AI Assist
  (beside a note or the minutes) can't make one.
- **The Assistant no longer says it can't make documents, and it is told plainly what is switched on** (the
  internet, the AI Vault, suggesting changes, making documents) at the top of its instructions.
- **What the Assistant says it did is checked against what it really did.** It is told that it may only say
  something was created, saved, added or prepared when a tool's result in that same answer confirms it, and that
  the app checks. The app does check: a made document is looked at on the disk (it is there and not empty)
  before the tool reports it as made; and when an answer claims a file or a change that no tool produced, the
  app first sends the answer back to the model once ("nothing happened: do it now, or take it back"), and if the
  claim still stands, a **note from the app** is shown under the answer saying that nothing was made or
  changed. That note is shown only: it is not kept with the chat or sent to the service.
- Help (`help` in the chat) lists the new ability.
- Not tried: a real AI service (only the stand-in on this Mac, and the tests), the Mac's question about the
  Downloads folder, the folder button, typing the request (sent with the development hook). Pressed and seen
  working on scratch data: the request, the PDF itself (looked at as a picture), the card, **Preview** (the
  preview window opened on the file), and the app's note under an answer that only claimed a PDF.

## 1.0.0 — The Assistant in a window of its own (December 26, 2026)

- **Settings › AI assistant › The chat opens › In its own window** replaces "Over the window": the
  Assistant comes up as a separate window that can be moved and sized on its own, beside the main window or
  on another screen. Its title and a bar at its top say which resource it is about, and the bar is a menu to
  **point it at another resource**; the assistant looks at one resource at a time, so a new chat starts (what
  was said is kept with the resource it was about, under Earlier chats). Asked for from a main window, it comes
  up about the resource that window has open. A link in an answer is shown in a main window (one that has the
  resource open, or the first one, which then opens it). The window closes by itself when Settings are changed
  back to "Beside the page" or the assistant is switched off.

- **Meeting minutes: Quorum present** is the app's own menu box now, the same height as Called to order and
  Adjourned beside it. The box for the minutes shows ten more rows (35).

- **Assistant: Stop is by the input.** While the assistant is working, the Send button's place is a red Stop
  button; the line in the chat only says what it is doing.

- **Assistant: it is told plainly whether the internet is on.** With the switch on and saved, the model had
  the web tools but answered "I don't have internet access" when asked: its instructions only said what to do
  when the tools were missing. They now state the switch (and say never to claim otherwise when it is on).

## 1.0.0 — Text size (December 26, 2026)

- **Settings › Appearance › Text size**: a slider from 80% to 150% that rests on eight marks (a click on the
  line or letting go of the knob lands on the nearest one), with Reset back to 100%. It changes the
  words and the boxes that hold them together, on every page, in the menu, in the windows that open over a
  page and on Choose a resource. It shows at once and is kept with Save, like the rest of Appearance. The
  Mac's own menus and switches come in three sizes, and the nearest is used. A larger size needs a larger
  window (never larger than the screen). PDFs are not changed by it.

## 1.0.0 — Matt's second list (December 26, 2026)

- **Notes: underline** (the U button, ⌘U). Markdown has no mark for it, so the file holds `<u>…</u>`, which
  other Markdown readers show too.
- **Notes: a link can have a friendly name.** The link box asks for the web address and for the words to
  show; with words selected they are offered as the name, and a link already there opens with both to change.
- **Notes: an address typed out is a link.** Text that starts with http:// or https:// becomes a link as it
  is typed (the full stop or bracket after it is left out), and is kept in the file as the bare address.
- **Every date is chosen in a larger window of the app's own**: a whole month with big days to click, arrows
  for the month and the year, Today, No Date where a date may be left out, and a box to type a date into
  (12/25/2026, Dec 25 2026 …). The box in the form shows the day in words (Thu, Dec 10, 2026).
- **Times are chosen the same way**: hours, minutes in fives with one-minute steps, AM / PM, Now. The box in
  the form has its own **Now** button.
- **Meeting minutes**: the box for the minutes is more than twice as tall; Attendees and Guests come before
  Called to order, Adjourned and Quorum; new minutes are called to order at the time they are started, and
  Adjourned is set with Now when the meeting ends.
- **Lists**: Add an item is at the top, and works like the + of a sub-item: a new empty item appears in the
  list with the cursor in it (a long list scrolls to it). The box at the bottom is gone.
- **The menu**: Assistant and Settings are in a box of their own under the pages, so it is plain that they
  do not scroll with them.

## 1.0.0 — Matt's first list after moving his data in (December 26, 2026)

- **A crash, fixed.** The app quit while he was looking around: the Mac's report showed a form reading the
  box of a row that had just gone ("index out of range"). Three forms could do that: a motion or an action
  item in the minutes, a line of an invoice, and the statement review when its dates are narrowed. All three
  now find a row safely (`Binding.row`), and the minutes no longer bind rows by position at all.
- **Notes are written like in a writing app.** The note is shown as it reads and changed in place: a bar with
  the paragraph's style (ordinary text, four headings), bold, italic, code, bulleted and numbered lists with
  move in / move out, quote, a block of code, a line across the page and links; ⌘B, ⌘I, ⌘E; Return goes on
  with a list and steps out of an empty item, Tab moves an item in, Backspace at the start of a heading or
  list item makes it ordinary text; Undo. There is no separate Preview and Edit any more. **The file is
  still the same plain .md**: what is typed is written as Markdown each time it changes, and a note written
  by hand before reads as it did. Numbered lists are new. A note that is only opened is not counted as changed.
- **Close** on a note and on meeting minutes: closes without saving (it asks first when something was changed).
- **Meeting minutes: attendees are a list**, in two columns, each with the person's place on the board;
  in the minutes as read and while writing.
- **Meeting minutes: motions and action items are written in a window of their own.** The form shows each as
  one line (the motion, who moved and seconded, the count, the result) with a pencil and a trash can. In a
  motion's window every person voting is a row with For, Against and Abstained to click, so several people
  are recorded without opening a menu; each side has Everyone and No One. **The rules he asked for**: the
  mover can't be the seconder; the mover and the seconder are not listed to vote; a person is on one side
  only. Minutes written before are put right when a motion is next opened. The file's form is unchanged.
- The box for the minutes themselves is as it was.

## 1.0.0 — phase 8: the import script, and the last gaps (December 25, 2026)

- **IMPORT_FROM_WEB_VERSION.sh** brings a web version's data into a new data folder, once per Mac:
  `./IMPORT_FROM_WEB_VERSION.sh <the my_business_manager folder> <the new data folder>`. It needs nothing
  installed (bash and the Mac's own sqlite3). The old folder is only read and its database is looked at through
  a private copy; the new folder must be empty or not there yet. Every resource comes over with all its files,
  and its records are read from the old database: all 46 Info tables, lists with their order, documents and
  pictures with their tags, notes with their tags and dates, the Ledger, invoices with lines and payments,
  bills, templates, the budget, contacts, the catalog, bookmarks, logins, calendar events, completions,
  meeting minutes (made again from the database, so a deleted meeting does not come back), and the chats with
  the assistant including what was said (the web version kept that only in its database). Every file's count
  is compared with the database, and a table the script does not know is named in the report rather than
  dropped. The look and the settings come over; the sign-in and network settings do not. The AI key is never
  written into the folder: the script offers to put it into the Keychain. See Docs/Import.md.
- **Bookmarks** are also read from a flat list (each one naming the folder it sits in), which is how the
  import writes them; the tree is put together when the file is read.
- **A data folder's resources get the Mac app's own folders and guide when the folder is opened**, so one
  brought over by the import is complete; nothing that is there is changed.
- **The minutes box takes Tab and Return as the web version did**: Tab moves a "- " point under the one above
  (Shift-Tab moves it back, and both work on several selected lines), Return starts the next point, and Return
  on an empty point steps it out one level or ends the list.
- **A search result lands on the thing found**: the note is opened, the meeting shown, the document ticked in
  its folder, the picture or the contact narrowed to.

## 1.0.0 — phase 7: the AI assistant (December 25, 2026)

- **Assistant.** A chat about the resource in front, opened from the menu (Assistant), the Dashboard (Ask the
  Assistant) or ⌘J. It answers by looking things up: the web version's 48 tools, each reading through the
  same functions the pages use. Only the tools of pages a resource has, and has switched on, are offered.
  Under an answer, "Looked at" says what was read, and opens to show each lookup.
- **It can't change anything by itself.** Nine tools only *suggest* a change (a note, a ledger transaction, a
  contact, a bookmark, a list, a list item, a compliance reminder, marking an invoice paid, ticking a list
  item). A suggestion shows as a card in the chat; nothing is saved until Apply is pressed and confirmed, and
  it then goes through the page's own function (a paid invoice writes its ledger line as Mark paid does).
- **Logins & Secrets are never given to the assistant**: there is no tool for them, Search leaves them out,
  and a test puts a secret in and checks it reaches neither the tools' results nor what is sent.
- **Where things are.** The assistant is told this resource's own menu and Info sections (not the ones it has
  switched off), and writes places as links: a click goes to the page, the Info section, the document, the
  note, the meeting, the contact or the picture.
- **Any service that speaks the OpenAI chat format**: OpenAI, or a model on this Mac (LM Studio, Ollama), which
  needs no key. A model that takes no tools still answers, and the chat says its answers are not from your
  records. **Try It** in Settings sends one short question; **Choose…** lists the service's models.
- **The key is in the Mac's Keychain**, saved by its own button in Settings. It is never in settings.json, the
  data folder or a backup; a key found in settings.json (from the web version's config) is dropped on saving.
- **The internet, when switched on**: search (DuckDuckGo's plain page, no account), reading one page as words,
  and a site's own list of pages. An address that leads to this Mac or a private network is refused, and so
  is a redirect to one; only web pages, 5 MB and 12 seconds at most; no cookies.
- **AI Vault.** A folder of your own files that only the assistant reads (text, Markdown, CSV, web pages,
  Word, Excel, PDF), one folder per resource inside it, `AI_Vault` in the data folder unless Settings name
  another. It follows a resource when the resource is renamed. A path leading out of it is refused. A vault
  file named in an answer becomes a link that opens it.
- **`vault:`, `web:` and `bookmark:`** at the start of a question make the assistant look there first; **help**
  is answered in the app with nothing sent.
- **Chats are kept** with the resource (AI/conversations.json and one file of messages per chat), named after
  their first question; earlier chats can be opened again or deleted.
- **AI Polish** (Notes and the minutes box) tidies wording without touching facts; **AI Assist** (Notes) puts
  an answer and its source under each question in a note. Both show the old and the new side by side, and
  nothing changes until Accept.
- **Search by meaning** (optional): Settings › under the resource › Build the Index sends the words of
  everything Search can find to the service to be turned into numbers, kept in AI/embeddings.json. Until it is
  built the assistant uses ordinary search.
- **Settings › AI assistant**: the switch, the service's address, the model, the key, beside the page or over
  the window, the internet switch, the AI Vault's folder, the model for search by meaning.
- An answer is given whole when it is ready (the web version let the words trickle in); while waiting, the
  chat says what is being looked at, and Stop gives up on the question.

## 1.0.0 — phase 6: Calendar, reminders, Search, Backup (December 25, 2026)

- **Reminders** now come from everywhere a date is kept, the web version's 21 kinds and meeting action items:
  invoices, bills, licenses, trademarks, domains, loans, insurance, compliance events, recurring expenses,
  software, vehicle registration, warranties, memberships, travel IDs, milestones, contracts, equipment and
  home maintenance, the registered agent, certifications, your own events. Only the kinds a resource has show.
- **Dashboard › Upcoming due dates** lists them for the lead time set in Settings, the late ones first, each
  with **Complete** and **Snooze**. Complete hides it for that date; a compliance event, a recurring expense
  and maintenance move on to their next date (the end of a month is kept). Snooze puts it aside until the app
  is opened again. A click goes to where it is kept.
- **Calendar.** A month of everything with a date, coloured by kind. Click a day for what is due on it, with
  Complete, Snooze, Move and Open; drag an item onto another day to move it (it asks first); Add event for
  events of your own, with a time and notes.
- **Search.** One box over notes, meeting minutes, documents (and the words inside PDFs, Word files and text
  files), pictures, lists, the Ledger, invoices, bills, contacts, the catalog, bookmarks, the calendar and
  every section of the Info page. Every word typed has to be there; things with it in their title come first;
  a chip per kind narrows the list; a click goes to the page (the Info section, the Ledger with those
  transactions). **Logins & Secrets are never searched.** What a page turned off in Features holds is not found.
- **Backup.** Save a Backup: the whole resource as one .zip. Year-end package for an accountant: the year's
  transactions as a spreadsheet, receipts, profit and loss, the reports PDF, the 1099 table, the mileage log,
  invoices and bills, with a README listing it all. Restore: a backup comes back as a new resource under a
  name you give it; nothing that is there is replaced. Back up the whole data folder: everything in one .zip.

## 1.0.0 — Get from bank (December 25, 2026)

- **Ledger › Get from bank.** A bank is a name and the address of its website (Financials/banks.json; nothing
  about signing in is asked for or kept). It shows the bank's website in a window of its own: you sign in on
  the bank's own pages and use its own Download or Export, and the statement that comes down is picked up by
  itself. The window forgets the visit when it is closed. "Use My Browser Instead" is for a bank that won't
  work in such a window: it opens in your own browser and the app watches your Downloads folder for 20 minutes.
- **A statement is compared with the Ledger before anything is added.** A line counts as already there when
  the amount is the same and the dates are within four days, whatever words the bank uses for the name; each
  transaction answers for one line. The sheet says how many lines are new, how many are already in the Ledger,
  and what the Ledger has for those days that the bank's file doesn't (cash, another account, a mistake). So
  only new entries are added, and downloading a longer stretch is the way to check that nothing is missing.
- **Quicken-format statements** (.qfx, .ofx, .qbo) are read as well as .csv, and a statement file can be
  **dropped onto the Ledger**.
- A bank-worded name ("ACH DOCKSIDE OFFICES LLC 0423") now picks up the category of the name already in the
  Ledger ("Dockside Offices").

- **Your own name for a transaction.** A transaction that came from a statement keeps the bank's own words
  (and the bank's number for it, when the file has one) beside the name you give it. The import sheet has a
  box for your name on every line; a name can be changed later like any other; and the bank's words are
  shown on the transaction and found by the Find box. Renaming never makes a transaction look new to the next
  statement, and the same words of the bank come in next time already named and filed the way you last had
  them. The Notes of an imported transaction are left empty for your own comments.

- **The review of a statement** (from a bank or a file) has three parts: New (ticked, to check and add; each
  can be renamed, given a kind and a category, or left out), Already in the Ledger, and Only in the Ledger:
  what the Ledger has for those days that the bank's file doesn't, each with a tick to delete it or keep it.
  **Only from … to …** narrows
  the statement to a stretch of days and compares again. Nothing is added or deleted until the one button at
  the bottom is pressed and confirmed.
- **A report follows every import:** lines in the file, added (with money in and out), already in the Ledger,
  new but left out, lines that could not be read, in the Ledger but not in the bank's file (deleted and kept),
  added without a category (with a way straight to them), and the balance before and after. It can be saved
  as a text file.

- **One bank for a Ledger.** Settings › Only for this resource › Bank holds the one bank (name and website);
  Get from bank opens it at once. **The bank's window closes by itself as soon as the statement has come
  down**, and the review opens in the Ledger's window.
- In the review, **any transaction under Only in the Ledger can be ticked for deleting**, one an invoice or a
  bill wrote included (it says which wrote it; the invoice or bill itself is not changed).

What it can't do: find its own way to a bank's download page. Every bank lays its site out differently, so the
Download or Export is yours to click.

## 1.0.0 — phase 5: Info, Contacts, Products / Services, Bookmarks, Logins & Secrets (December 25, 2026)

- **Business Info / Project Info / Personal Info.** Every section of the web version, 41 in all, for the kind of
  resource it belongs to: a business has 26 (company, owners and members, registered agent, licenses,
  trademarks, phones, emails, addresses, domains, banking, credit cards, loans, insurance, compliance calendar,
  recurring expenses, donations, key contacts, vendors, customers, contracts, software, assets, mileage, time
  entries, warranties, equipment maintenance), a project 14 (with milestones and risks), a personal workspace 30
  (About Me, health, vehicles, pets, memberships, travel IDs, estate, job history and references, social media,
  home maintenance, properties, certifications, investments …). Groups and sections are on the left with a count
  beside each; the section chosen is on the right as a table, or as one record with Edit. A row opens to read in
  full; add, edit and delete from there or from the row. A property keeps what it was worth over time.
- **Logos & images** (one is the main logo) and, for a personal workspace, **Résumés**: files kept on the Info
  page, looked at with Quick Look.
- **Settings › Features** has a switch for each group of the Info page.
- **Contacts.** Folders, categories, a Find box, a photo for each contact (or its two letters), an email
  button, Export CSV, drag onto a folder. Settings › Only for this resource › Contact categories.
- **Products / Services.** The catalog: kind, name, SKU, price, state, when it was first offered, its web page,
  files kept with it, Export CSV.
- **Bookmarks.** Folders inside folders, opened and shut; a click opens the page in the browser; move up and
  down, move into another folder, Find. A folder with things in it asks for the word "delete" first.
- **Logins & Secrets.** Folders, what a login is for, its address, and the secret in as many lines as needed.
  The secret of a login already kept stays covered until Show is pressed; Copy puts it on the clipboard. It is
  found by what it is for, never by the secret. Deleting asks for the word "delete". As in the web version it
  is plain text, in login_data.json, readable only by your Mac account.
- **Meeting Minutes** now offers the owners and board members from the Info page, and **an invoice's PDF** takes
  the sender's name, address, phone, email, website and EIN from there.

## 1.0.0 — Finances, second pass: what the well-liked money tools do (December 25, 2026)

After looking at what small-business and personal money tools have in common (aging by days late, a few headline
figures beside the period before, a way from a figure to its transactions, categories filled in for you, a
budget that says whether you are on pace), the five Finances pages were reworked:

- **Ledger.** A line chart of the balance over the last twelve months. A box to find a name, a note or an amount;
  This month / Last month / This quarter / This year / Last year / a year; kind; category, with "No category"
  and a count of how many still lack one. In, Out and Net of what is shown. The list is cut into months, each
  with its own in and out. A transaction written by an invoice, a payment or a bill carries a small link mark.
  Adding a transaction offers names used before and fills in the category that name had last time; an imported
  statement line comes with its usual category too and each line's category can be set before adding.
- **Invoices and Bills.** A bar that sorts what is owed by how late it is (not due yet, 1–30, 31–60, 61–90,
  over 90 days). Each row says "Due in 20 days" or "5 days late"; a part-paid invoice shows a bar of how much
  has come in. A Find box. "Usually paid in N days" from the invoices already paid. Make a Copy (right-click)
  starts a new one from an old one. Quick due dates (on receipt, 15, 30, 60 days). **A Ledger category on an
  invoice, a bill and a recurring template**, so the Income or Expense line that Mark paid writes is no longer
  without a category.
- **Budget** is now its own page: two rings (expenses and income against the plan), where the year will end at
  this pace, each line's bar with a mark for today and "Ahead of pace" when it is running fast, spending by
  month against a twelfth of the plan, categories that were spent on with no line (Plan It fills the form), and
  Copy from last year. Next year can be chosen, to plan ahead.
- **Reports** is now its own page: Income, Expenses, Net and how much of each dollar was kept, each beside the
  year before; income and expenses by month with the net as a line; expenses by category as a ring, each
  category beside last year, and a click on one opens the Ledger on its transactions; the net added up month
  by month beside last year's; where the income came from; a table by quarter; what is owed today both ways;
  every year as bars. 1099-NEC prep and the tax estimate stay; the next quarterly date is picked out. The PDF
  gains By quarter and Where the income came from.
- A project now has a Reports row too (Budget no longer shows the reports).
- The Ledger line an invoice writes carries the customer's name only (the first line), not the address.

## 1.0.0 — phase 4: Finances — Ledger, Invoices, Bills, Budget and Reports (December 25, 2026)

- **Ledger.** The current balance, every transaction with a running balance, a year and a kind (Income, Expense,
  Capital Contribution) to narrow the list. Add or change a transaction in a sheet (the kind decides whether it
  is money in or out; a likely double entry is asked about first), keep receipts with it, export what is shown
  as a CSV. Import statement reads a bank or card statement saved as .csv, shows every line to tick or leave
  out, marks the ones that look like transactions already there, and adds nothing until you press the button.
- **Invoices.** Number, customer (with an address for the PDF), issue and due dates, lines (what, how many, the
  price of one) or a plain amount, tax, notes. Mark paid adds what is still owed to the Ledger as Income; Mark
  unpaid takes that out again. Payments records money received bit by bit, each as its own Income line with
  files of its own, and the invoice becomes paid when they reach the total. Files can be kept with an invoice.
  The PDF is looked at with Quick Look or saved. A new invoice is offered the next number.
- **Bills.** Vendor, bill number, received and due dates, amount, notes; Unpaid, Scheduled, Paid or Void. Mark
  paid adds an Expense to the Ledger; Mark unpaid takes it out. Files can be kept with a bill.
- **Recurring templates** (the Recurring button on both pages): an invoice or a bill made every week, month,
  quarter or year from a next-run date. Due ones are made when the app starts and each new day while it is open
  (a missed run is caught up, at most 24 at a time per template); Run Due Now does it on the spot. Pause,
  Resume, delete.
- Over both lists: what is owed, what is overdue, what was paid this year, and All / Open / Paid. An invoice or
  bill past its due date shows as Overdue.
- **Budget and Reports** (one page; Budget starts with the budget, Reports ends with it): a year to choose,
  income and expenses by month, expenses by category, profit and loss with an owner's money shown apart, every
  year side by side, 1099-NEC prep ($600 up to 2025, $2,000 from 2026) with a CSV, a tax estimate with a rate
  you set and the four quarterly dates, and the budget: a line per kind or category with a bar showing how much
  is used. Print, or Save PDF with page numbers for an accountant.
- **Dashboard:** this year's income, expenses and owner contributions and the months chart now come from the
  Ledger, and Upcoming due dates lists the invoices and bills that are due within the lead time or overdue.
- **Settings › Only for this resource › Transaction categories:** turn the app's own off, add and delete yours.

Different from the web version, on purpose: Expenses by category is really by category (the web version's chart
grouped by kind, so it showed one slice). In the budget an expense line compares what was spent with what was
planned and says "left" or "over" (the web version subtracted a plus from a minus and showed a meaningless
figure). An invoice needs an amount above zero and a number no other invoice has. Deleting an invoice or a bill
moves its files to the Trash (the web version left them behind). The tax rate is kept with the resource, not in
the browser.

## 1.0.0 — phase 3: Workspace — Notes, Meeting Minutes, Documents, Images, Lists (December 25, 2026)

- **Notes.** A list by month with a filter box and tags to narrow it; a note is read (Preview) or written (Edit)
  with a title, tags and text. Headings, bullets, quotes, bold, italic, code and links are drawn as in the web
  version. Each note is a plain `.md` file; Show in Finder finds it. Save and Delete ask; so does leaving a note
  with unsaved words. A `.md` file put into Notes by hand is taken in as a note.
- **Lists.** Checklists with items and sub-items: tick, edit in place, move up and down, add under an item,
  delete. Ticking, editing and moving save at once; renaming and deleting ask.
- **Documents.** Folders on the left, documents on the right. Add document (or drop files on the page) copies
  the file into the data folder under its category. Each has a title, category, folder, tags and notes. Look
  (the Mac's Quick Look, so more kinds of file open), Show in Finder, Save a Copy, edit, delete; tick several to
  move or delete them together; drag onto a folder; Export CSV. The size and day-added columns give way in a
  narrow window.
- **Images.** A picture library with folders, tags and notes. Add pictures or drop them in; drag a picture onto
  a folder; click to look at it full size. Any picture the Mac can read is accepted, HEIC from an iPhone too.
- **Meeting Minutes.** Folders and meetings on the left; a meeting is read as a finished record or edited as a
  form: date, subtitle, location, times, quorum, attendees, guests, minutes, motions and votes, action items,
  next meeting. Look at or save a meeting as a PDF with page numbers.
- **Settings › Only for this resource › Document categories:** turn the app's own off, add and delete your own.
- **Dashboard › Recently updated** now lists the five notes and documents changed last, and New note and
  Upload document open their page ready to start.
- The window's smallest size is now 1100 × 680, so every page fits beside the open menu.
- Deleting a note, a document, a picture or a meeting moves its file to the Trash.

After Matt's first try: Save on a note saves at once, without asking. In Images, a wide picture no longer makes
its tile wider than its place (tiles ran into each other and the first was cut off on the left).

Not in this phase: AI Polish and AI Assist in Notes and Minutes (phase 7); search inside documents (phase 6);
in the minutes box, Tab and Return do not yet indent or continue a bullet by themselves.

## 1.0.0 — phase 2: Matt's first-look tweaks, and Settings that answer (December 25, 2026)

- **Fixed: nothing in Settings worked, nor the Dashboard's buttons, nor a card's trash can.** Each frosted panel's
  unseen backdrop lay over the panels before it and swallowed their clicks. Every control on those pages now
  answers, and a check that presses them is part of how the app is tested by hand (`MBM_CLICK`).
- **Choose a resource:** a card no longer has an Open button or a trash can. It lights up under the mouse and a
  click opens it. A right-click offers **Open**, **Open in a New Window** and **Delete…**.
- **Several resources open at once.** Open in a New Window gives a resource a window of its own; each window keeps
  its own resource and page. File › New Window (⌘N) opens another window on Choose a resource. Deleting a resource
  sends every window that was showing it back to Choose a resource.
- **Delete asks first:** a sheet names what goes (the resource's whole folder, to the Trash) and asks for the
  resource's name to be typed before Delete can be pressed.
- **The data folder bar is gone from Choose a resource.** Where the data lives is in Settings › Data folder.
- **Settings:** the page says "Changes are showing but not saved yet" while something is being tried out; Put Back
  drops it, Save (after "Save these settings?") keeps it. The Dashboard's "Next N days" follows Reminders.
- **The switcher at the top of the menu:** a right-click on a resource there offers Open and Open in a New Window.
- **Settings for one resource.** With a resource open, the bottom of Settings has a bar, "Only for <its name>",
  and under it what belongs to that resource alone:
  - **Name:** rename it, and its folder in the data folder is renamed to match; everything in the folder stays as
    it is. While you type, a name that can't be used (another resource has it, its folder is taken) is said in
    red and Rename can't be pressed. Add Resource checks the name the same way.
  - **Features:** a switch per page of its menu. A page that is off leaves the menu, the ⌘K list and the
    Dashboard's shortcuts. A switch acts at once, without asking: it only shows or hides the page, and what the
    page holds stays in the data folder untouched. Kept in the resource's `feature_visibility.json`, as the web
    version did.
  - **Delete:** the same typed-name sheet as the right-click menu.
- The buttons on the pages inside a resource (Notes, Ledger and the rest) are still to come.

## 1.0.0 — phase 1: the window, resources, Dashboard, Settings (December 25, 2026)

The first working piece of the Mac version.

- **The look ("Glass").** The skyline picture fills the window; the menu and every card are frosted panels over it.
  A dark mode ("Midnight") uses the same layout.
- **Data folder.** The first run asks where your data lives. Everything is kept there as plain folders and files,
  with no database. Settings › Data folder shows it, opens it in the Finder and lets you change it. If the folder
  can't be found at start (a disk not plugged in), the app says so and never starts an empty one in its place.
- **Choose a resource.** Businesses, projects and personal workspaces in three groups. Add Resource makes one with
  its folder; deleting one asks you to type its name and moves its folder to the Trash.
- **The menu.** Dashboard, Workspace, Finances, Business / Project / Personal, Tools and Settings, with the pages
  each kind of resource has. The handle beside the menu (or View › Hide Menu, ⌃⌘S) closes and opens it. The box at
  the top switches to another resource.
- **Dashboard.** Net income, income against expenses by month, upcoming due dates, quick actions and recently
  updated. The figures fill in as the Ledger, the reminders and the other pages are built; until then a new
  resource shows a Getting started card.
- **Settings.** Data folder; Appearance (light, dark or match the Mac; accent colour; how solid the panels are; the
  skyline, your own picture or a plain colour); Reminders (days ahead); About this copy. Changes to the look show
  at once and are kept only after Save is confirmed.
- **⌘K** lists the pages of the open resource and jumps to one.
- The app's icon is the office tower.

Not built yet: every page other than the Dashboard and Settings (each says it is on its way), the AI assistant,
search across your data, backup, and the script that brings data over from the web version.

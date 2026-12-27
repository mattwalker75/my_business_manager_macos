# Development

## Layout

```
Package.swift
Sources/MyBusinessManagerCore/   the data folder, file formats, settings; no UI
  Json.swift        JSON that keeps key order; writes files the way the web version did
  Files.swift       safe whole-file writes, naming rules, the two clocks
  Models.swift      Resource, ResourceType, Page, the menu per kind of resource
  Settings.swift    AppSettings (settings.json), Home and AppPrefs (this Mac only)
  DataStore.swift   opening or making a data folder, resources, the guides written into it
  ResourceStore.swift  one resource's files: table files, ids never used twice, Trash; Tags
  Notes.swift, Lists.swift, Documents.swift, Images.swift, Minutes.swift   one page's storage each
  Assistant.swift   what the assistant is told (instructions, navigation guide, help), a suggested change and
                    what applying it does, links to places in the app
  AssistantTools.swift, AssistantToolsData.swift   the 50 tools: what each does; their generated descriptions
                    (48 from the web version, and `create_document`, written by hand in AssistantTools.swift)
  MadeDocument.swift   a document the assistant makes as a file: its name, its plain-text form, saving it
  Spreadsheet.swift    a spreadsheet the assistant makes: what a cell is taken for, the .xlsx (a zip of six
                    XML files, written in memory by `ZipBytes`) and the .csv
  AssistantClient.swift   the AI service (chat, models, embeddings) and the loop of one answer
  Vault.swift, WebReader.swift, FileWords.swift   the AI Vault; the internet tools; the words inside files
  Conversations.swift   saved chats, and the index for search by meaning
  BulletKeys.swift  what Tab and Return do in the minutes box
  NoteMarkup.swift  a note as paragraphs and runs, and as the Markdown its file holds (read and write)
  Folders.swift     a page's own folders (a tree in folders.json); CSV
  Ledger.swift      transactions, the year's CSV, receipts, reading a bank statement
  Banks.swift       the banks a statement comes from (a name and a website, nothing else)
  Invoices.swift    invoices with lines and payments, bills, the files kept with them, who an invoice is from
  Recurring.swift   templates that make an invoice or a bill on a schedule; stepping a date
  Info.swift        the Info page's sections and fields (InfoRegistry), rows and single records, property
                    values, logos and résumés
  InfoRegistryData.swift  GENERATED: the 41 sections per kind of resource, from the web version's registry
  Directory.swift   contacts, the catalog, bookmarks (a tree), logins
  Reminders.swift   the 21 kinds of reminder (a GENERATED table) and action items, complete / move, your own events
  Search.swift      one search over everything a resource holds, except logins
  Backup.swift      a resource as a .zip and back, the year-end package, the whole data folder (the Mac's ditto)
  Reports.swift     budget lines; profit and loss, months, categories, 1099, tax figures, budget beside actual
  Markdown.swift    the marks of a note's text, read into pieces
  PageHelp.swift    the Help button's words, one topic per page; also writes Docs/Pages.md
  Version.swift     the version BUILD_APP.sh reads
  — added in 1.1.0 —
  Books.swift       locking the books, the Ledger's own history, rules for bank lines, reconciling, tax lines,
                    the budget by month, mileage rates (the app's and the person's own), saved trips
  TaxWorksheet.swift   the estimated-tax worksheet and each year's federal figures
  InvoiceExtras.swift  estimates, late fees, credit notes, a customer's statement
  NoteLinks.swift   a note's links to records, and note templates
  Keeping.swift     scheduled backups, the calendar file, Export Everything
  Undo.swift        undo and redo of what was done to the records (file by file)
  AssistantTrust.swift   what the assistant may look at, and its log
  Ten99File.swift   the 1099-NEC file for the IRS's website, and the private file of tax numbers
  BackupLock.swift  a password on a backup: the sealed .mbmbackup file (its layout is written at the top)
  Inbox.swift       the folder pictures and scans arrive in
  Forecast.swift    the cash-flow forecast (30 / 60 / 90 days)
  Checkup.swift     the Check-up page: the checks, the steps, closing a month or a year, the tax paperwork
  TaxTools.swift    depreciation, the home-office worksheet, sales tax
  History.swift     earlier versions and what was deleted lately (kept in the app's own folder)
Sources/MyBusinessManager/       the SwiftUI app
  MBMApp.swift        the app, menus, how the window is dressed, development hooks
  AppModel.swift      AppModel (what all windows share) and WindowSession (what one window shows)
  Design.swift        the Glass look: palette, frosted panels, buttons, the page header (title, Search, a page's
                      own buttons, the Help button) and the Help sheet
  MainWindow.swift    root view, shell, menu and its handle, ⌘K, welcome, missing folder
  ChooseResource.swift  Choose a resource, its cards and right-click menu, and the two sheets
  Dashboard.swift     the Dashboard cards
  SettingsPage.swift  Settings for every resource
  ResourceSettings.swift  the bottom of Settings: the open resource's name, Features, categories and Delete
  Pieces.swift        what pages share: the ask sheet, switch, choice row, chip, wrapping rows, dates in words
  FolderPane.swift    a page's folders panel, folder sheet, form pieces (ChoiceMenu, FolderPicker), file choosers
  NotesPage.swift, ListsPage.swift, DocumentsPage.swift, ImagesPage.swift, MinutesPage.swift (with its PDF)
  LedgerPage.swift    the Ledger (balance chart, filters, month groups), the transaction, receipts and statement sheets
  BankWindow.swift    Get from bank: the bank's website in its own window (WKWebView), catching the statement
                      it downloads; the banks sheet; watching Downloads for a browser's file
  InvoicesPage.swift  Invoices and Bills (one page drawn for either): figures, list, row actions
  InvoiceSheets.swift the invoice and bill forms, an invoice's payments, recurring templates
  ReportsPage.swift   BudgetPage and ReportsPage with their charts, over FiguresState / ReportsData
  InfoPage.swift      the Info page: groups and sections, a section's table or record, the form any section
                      uses, the detail sheet, logos and résumés
  DirectoryPages.swift  Contacts, Products / Services, Bookmarks, Logins & Secrets
  ToolsPages.swift    Calendar (month, day sheet, events), Search, Backup
  NoteEditor.swift    the note editor: the text view, its marks, what is drawn, the bar
  Pickers.swift       choosing a day (a month to click in) and a time, in windows of the app's own
  AssistantPanel.swift   the chat (ChatState, the panel, a bubble, links), AI Polish / AI Assist and their review sheet
  FilePreview.swift   a file the chat shows, in a window of the app's own: the Mac's drawing of it under a bar
                      with Show in Finder (the Mac's own Quick Look window takes no button from an app)
  AssistantSettings.swift   Settings › AI assistant, and Search by meaning under a resource's own settings
  AIKey.swift         the AI key in the Keychain (a file in MBM_HOME in a development run, memory in a test)
  FinancePDF.swift    PDFText (paragraphs, table rows by tab stops, rules), the invoice PDF, the reports PDF
  Sample.swift        example notes, lists, documents, pictures, minutes and money for development runs
  — added in 1.1.0 —
  BooksSheets.swift, MoneySheets.swift, InvoiceExtrasSheets.swift, NoteLinkSheets.swift   the sheets of the
                      first set of enhancements (rules, reconcile, lock, history; tax lines, worksheet; credit
                      notes, statements; a new note from a template, the record picker)
  Keeping.swift, ScanWords.swift, SecretClipboard.swift   scheduled backups and notifications; reading the
                      words in scans; copying a secret safely
  TaxFileSheets.swift the 1099-NEC file for the IRS, and the mileage rates sheet
  BackupPassword.swift   the password for backups (Keychain; a file in MBM_HOME; memory in a test) and its sheets
  BringIn.swift       More ways to add: the clipboard, the inbox folder, an iPhone as the camera
  ForecastPage.swift, CheckupPage.swift, TaxToolsPage.swift, HistoryPage.swift   the four pages of the second set
Resources/Wallpaper/  the skyline picture (copied into the app by BUILD_APP.sh)
Help/pictures/        the pictures of the pages' help (copied into the app by BUILD_APP.sh)
tools/help_pictures/  make.sh makes those pictures again from the app's example data; crop.swift cuts them
icon/                 icon.svg → MyBusinessManager.icns (make_icns.sh)
Tests/                core tests and app tests
scratch/              registry/ (what two generated Swift files are made from) and ai/ (the stand-in AI service) are
                      in git; the rest is throwaway work and the review reports, and is not committed
```

## Build and test

```
swift build            # debug build
swift test             # all tests
./BUILD_APP.sh -t      # tests, then build/My Business Manager.app
./INSTALL_APP.sh       # tests, build, install to /Applications
```

**The tests must pass on any day.** INSTALL_APP.sh stops when one fails, so a test that only passes on the
day it was written blocks the install later (it happened the night after December 26, 2026). `Clock.now()`
is the one place that says what moment it is; in a test run, and only there, `MBM_TEST_NOW` makes it another
day, so the whole suite can be run as of that day:

```
MBM_TEST_NOW=2027-01-01 swift test     # New Year's Day
MBM_TEST_NOW=2028-02-29 swift test     # a leap day
```

Run it as of a few later dates after adding tests that deal with days. In a test, pass the day (`today:`)
to whatever takes one, and ask `Clock.now()`, not `Date()`, when "now" is needed (a stopwatch may use `Date()`).

`MBM_BANK=<name>` (with `MBM_PAGE=ledger`) opens that bank's window and `MBM_BANK_JS=<script>` runs in its page;
`MBM_STATEMENT=<file>` opens the review on a statement file straight away;
in a development run a bank's address may be a `file://` page, so the route can be tried on a stand-in page with a
link to a .csv, with no real bank involved. Never try it against a real bank account.

`MBM_PDF_OUT=<folder> swift test --filter FinanceAppTests` keeps the invoice and reports PDFs the tests make, to
look at them (`sips -s format png file.pdf --out file.png` draws the first page).

`InfoRegistryData.swift` is made from the web version's own code: `scratch/registry/registry.json` is what its
built `resource-registry.js` and `resource-customization.js` give for each kind of resource (run with node from
the web version's `backend` folder), and a short script turns that into the Swift file, with Material icon names
mapped to SF Symbols. The web version is not changing any more, so this is only needed if a section is added by hand. Two things were
changed by hand in both files (December 26, 2026): a project's `time-entries` section is in the group `Planning`
(the web version had it in a group a project does not show, so it could never be reached); and a business's
`company` section has a `duns` field ("DUNS number") and its `ein` field is labelled "EIN number". A field may
carry `aliases`, the other names people call it by: the assistant is told they all mean that field
(`AssistantWords.otherNames`). Rename a field by its label and add the old name as an alias; never change its
`column`, which is the key in everyone's files.

`AssistantToolsData.swift` (the assistant's 48 tools: names, descriptions, parameters) is made the same way:
`scratch/registry/ai_tools.json` is what the web version's built `ai-tools.js` gives, and
`python3 scratch/registry/make_ai_tools.py` (run from the top of the repository) writes the Swift file, rewording
the few descriptions that name things the Mac app calls differently. What each tool does is written by hand in
`AssistantTools.swift`.

**The assistant is never tried against a real service in a test or a development run.** The tests give
`AIService` and `WebReader` a stand-in "transport" (a closure that answers from a list), and
`AppModel.aiTransport` does the same for the app's tests. To look at the chat window, run the stand-in service
on this Mac and point a scratch data folder's settings.json at it:

```
python3 scratch/ai/stand_in_service.py 18431 /tmp/mbm/sent.jsonl &      # answers on 127.0.0.1 only
#   in the scratch settings.json:  "ai": {"enabled": true, "provider": {"baseUrl": "http://127.0.0.1:18431/v1", "model": "stand-in-small"}}
MBM_HOME=/tmp/mbm MBM_DATA=/tmp/mbm/data MBM_SAMPLE=1 MBM_OPEN="Harbor Lane Studio LLC" \
  MBM_ASK="What did I make this year?" MBM_SNAP_WAIT=4 MBM_SNAP=/tmp/mbm/snap .build/debug/MyBusinessManager
```

The stand-in also answers "Make a PDF of my year end summary" (or "…as a text file") by calling
`create_document`, a question with "spreadsheet" or "Excel" in it by asking for a workbook and one with
"CSV" for a .csv file (six rows of made-up expenses), a spreadsheet question that goes on "…and then add a
column for the month" by reading the file it has just made back (`read_created_document`) and making a second
one with that column, and a question with the word "pretend" by claiming a
PDF it never made (to see the app's note under the answer). **A document made in a development run goes to `$MBM_HOME/Downloads`, and in a test to
the test's own home folder: never to the real Downloads folder** (`AppModel.downloadsFolder`), unless the
scratch settings.json names another folder (`aiDocuments.path`, `AppModel.documentsFolder`): point that only
at a scratch folder.

It calls one tool (profit and loss, or a suggested expense when the question says "expense") and gives a canned
answer with a table, a numbered list and two links; everything sent to it is written to the second argument's
file, which is how "nothing of Logins & Secrets is sent" was checked by hand. In a development run the key is
kept in `$MBM_HOME/ai_key`, never in the Keychain; a test run keeps it in memory.

**The import script** is tested by `ImportScriptTests`: it builds a web-version folder in a temporary place (a
database made from `Tests/Fixtures/web_schema.sql`, which is the structure of a real, fully migrated web
database with no data in it), runs the script with `--no-key`, and reads the result with the app's own code.
After a real import, `MBM_IMPORTED=<the new folder> swift test --filter testAnImportedFolderReadsEverywhere`
opens that folder and reads every page of every resource, printing only how many of each it found.

Tests never touch real data: `Home.folder` is a temporary folder inside a test run, each test makes its own data
folder, and deleted resources go to a folder beside it instead of the Trash.

## Development hooks

For runs on a scratch folder only. They do nothing unless `MBM_HOME` is set.

```
MBM_HOME=<folder>      where this run keeps app.json (never the real Application Support)
MBM_DATA=<folder>      use or make this data folder without asking
MBM_SAMPLE=1           make five example resources when there are none, fill the one opened with MBM_OPEN
                       with example notes, lists, documents, pictures and minutes; example Dashboard figures
MBM_OPEN=<name>        open the resource with this name
MBM_PAGE=<page key>    show this page (dashboard, settings, notes, …)
MBM_MENU=closed        start with the menu closed
MBM_THEME=dark|light   try this mode without saving it
MBM_SHEET=add|delete|palette
MBM_ASK=<question>     open the assistant and ask it this (an empty one only opens it)
MBM_NEWWINDOW=<name>   also open this resource in a window of its own
MBM_SCROLL=bottom      scroll the page to its end first
MBM_CLICK="x,y;x,y"    press the mouse at these places, one after another (points from the window's top left);
                       "x,y,n" presses in the window MBM_SNAP draws as n-window.png (the preview of a file),
                       counted from under that window's title bar
MBM_CONFIRM=yes|no     answer every "Save?" question this way instead of showing it
MBM_WINDOW=1360x900    the window's size
MBM_SNAP=<folder>      draw the app's own windows into PNG files there, then quit (MBM_SNAP_WAIT=<seconds>)
```

A picture shows that a page is drawn right, not that it works. To check a control, press it and look at the
picture taken afterwards. A place in a picture is twice its place in points (a 1360 × 900 window is drawn
2720 × 1800):

```
MBM_HOME=/tmp/mbm MBM_PAGE=settings MBM_CONFIRM=yes MBM_CLICK="470,351;1308,35" \
  MBM_SNAP_WAIT=3.5 MBM_SNAP=/tmp/mbm/snap .build/debug/MyBusinessManager     # Dark, then Save
```

Example:

```
MBM_HOME=/tmp/mbm MBM_DATA=/tmp/mbm/data MBM_SAMPLE=1 MBM_OPEN="Harbor Lane Studio LLC" \
  MBM_SNAP=/tmp/mbm/snap .build/debug/MyBusinessManager
```

The picture is drawn by the app itself, so it shows only this app's windows. The frosted panels come out right in
these pictures because the frost is a blurred copy of the wallpaper drawn by the app, not a system effect.
**What the Mac draws from outside the app is empty in these pictures**: the file inside the preview window
(`FilePreview.swift`) shows as a blank area under its bar. To see it, keep the run open (`MBM_SNAP_WAIT=14`)
and take the window from the screen with `screencapture -x -o -l <window number>`.

## The documentation

`README.md` is kept high level (what the app is for, what is in it, how it works, installing) and links to the
detail in `Docs/`:

```
Docs/User_Guide.md        the window, shortcuts, the rules kept everywhere, Settings
Docs/Pages.md             GENERATED from PageHelp.swift: every page's help, the Help button's own words
Docs/Money.md             how the finance pages fit together
Docs/Assistant.md         the AI assistant
Docs/Data_and_Safety.md   the data folder, backups, privacy
Docs/Import.md            moving from the web version
Docs/Format.md            the data folder, file by file
Docs/Development.md       this file
```

**The Help button and `Docs/Pages.md` are one text.** A page's help lives in `PageHelp.topic(for:type:)`
(Core); the `?` button at the top right of every page (`HelpButton` in the shared `PageHeader`) shows that
topic in a sheet, and `PageHelp.guide()` writes all of them into `Docs/Pages.md`. `PageHelpTests` fails when
the file and the code differ; after changing a topic, write the file again:

```
MBM_WRITE_DOCS=1 swift test --filter PageHelpTests
```

**The help has pictures** (version 1.2.1; Matt asked for them after the help of My Notes). Where a picture says
more than words, a page's topic shows one: what the page looks like with things in it, or a window that is
hard to describe (the review of a bank statement). Which page shows which picture, after which section and
with what sentence under it, is `PageHelp.table`. The files are in `Help/pictures` (JPEG, 1600 pixels wide at
most: the frosted glass makes a PNG five times the size), travel inside the app (`Contents/Resources/Help`),
and are shown by `HelpPictureView`; a click opens one at its full size. `Docs/Pages.md` shows them too.
They are made by the app itself from its example data, never from anyone's own:

```
swift build && tools/help_pictures/make.sh              # all of them, about two minutes
tools/help_pictures/make.sh ledger statement-review     # only these
```

A window of the app flashes up for each. After a page's layout changes, make its picture again and look at
it. `PageHelpTests` fails on a picture that is named and missing, one in the folder that nothing shows, one
whose section its page does not have, and one over 600 KB. There is no picture of Settings (it names the
data folder) and none of Logins & Secrets; Backup and the simpler list pages are words enough.

When a button on a page is renamed, added or removed, change that page's topic in the same change: the help
names buttons by the words on them. A new page needs a topic (the `switch` in `PageHelp` won't compile without
one) and gets the Help button by using `PageHeader`.

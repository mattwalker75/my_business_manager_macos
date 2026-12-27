# My Business Manager (Mac) — notes for Claude

A native macOS app (Swift + SwiftUI, some AppKit; macOS 14+; no dependencies) that replaces the web app in
`../../my_business_manager` (NestJS + Angular). Owner: Matt (not a developer: every sentence the window shows is a
plain sentence, no jargon). Same family as my_notes, bookmark_manager, data_syncer, app_starter, web_app_admin and
bolt_llm beside it in `..` (scripts, docs, habits); my_notes is the model for the repo layout.

**This is a git repository since December 26, 2026** (GitHub, `my_business_manager_macos`, PUBLIC). It was built in
`REPOs/my_business_manager_MACOS` without git and copied here at version 1.2.1; work goes on here. One commit per
change with a CHANGELOG entry; never push (Matt pushes). Because it is public: nothing of Matt's own data, no path
of his Mac and no key ever goes into a commit, a picture or a test; of `scratch/` only `registry/` (the generators'
inputs) and `ai/` (the stand-in service) are committed: the review reports and the open-items list stay on this Mac.

Read Docs/Development.md for the layout, build / test commands and development hooks; Docs/Format.md for the data
folder; CHANGELOG.md for what each phase added.

## What was decided (December 25, 2026)

- **The port keeps ALL of the web app's functionality**; the look may change. Built in phases Matt tries one by one.
  Phase 1 (done): window, resources, Dashboard, Settings. Phase 2 (done): Matt's tweaks to Choose a resource,
  several windows, working Settings. Phase 3 (done): Workspace (Notes, Meeting Minutes, Documents, Images, Lists).
  Phase 4 (done): Finances (Ledger, Invoices, Bills, Budget, Reports), reworked once after looking at other
  money tools. Phase 5 (done): Info, Products / Services, Contacts, Bookmarks, Logins & Secrets. Phase 6
  (done): Calendar, reminders, Search, Backup. Phase 7 (done): the AI assistant. Phase 8 (done): the import
  script and a final pass. Matt said "let's just finish it all, I will test when we are complete": phases 4 to 8
  were built without his testing in between, so his first full try comes now.
- **No database.** The files in the data folder are the only copy. Same folder and file names as the web app wrote
  (its JSON "mirror" files, Notes as .md, the ledger as CSV); what only its database held (note titles and tags,
  document and picture tags, list order, AI chat messages, the invoice-to-ledger link) gets a place in the files as
  each page is built, written up in Docs/Format.md.
- **No sign-in, no users, no network settings, no MySQL, no Sync page** (Sync only compared files with the database).
- **Look: "Glass"** (light) and "Midnight" (dark), chosen from six mockups; icon 7, the office tower. The mockups
  (Dashboard, Choose a resource, Notes, Ledger, Business Info, Contacts) are the target for those pages:
  https://claude.ai/artifact/2E2JNw19AqY8xWD2ogzLSk ; their generators are in scratch/mockups/.
- **The AI key goes in the Keychain**, never in settings.json.
- **Import is a one-time bash script**, not part of the app: `./IMPORT_FROM_WEB_VERSION.sh <the my_business_manager
  folder> <the new data folder>`. Matt and his wife each run it once on their own Mac (separate data). It reads the
  old folder only. Docs/Import.md is the guide written for them.
- **The version stayed 1.0.0** until Matt said to move it: 1.0.1 on December 26, 2026 ("feel free to bump the
  version to 1.0.1"), 1.1.0 the same day for the review's bug list and the enhancements, and 1.2.0 that night
  after the second code review ("lets bump the version to 1.2.0"), and 1.2.1 later that night once Tiers
  2 and 3 and eight of Tier 4 were fixed ("please set the version to 1.2.1"), and 1.3.0 on December 27, 2026
  ("can you bump the version of the tool?": he named no number; 1.3.0 because spreadsheets and the preview's
  Show in Finder are new things, not repairs; he may ask for another number). He says when it moves again.

## Rules that exist for a reason

- **Never touch Matt's real data.** His live web copy is `~/Desktop/my_business_manager` (real records and real
  credentials: only ever read it). Develop and test only on scratch folders (`MBM_HOME`, `MBM_DATA`); tests use temporary
  folders and never the real Trash (`DataStore.moveToTrash` is replaced).
- **A remembered data folder is only ever opened, never made** (`AppModel.openRemembered`). If it is missing the
  app shows "Your data folder is not there"; starting an empty one in its place would look like total loss.
- **Never delete for good.** Deleting a resource moves its folder to the Trash. A folder that is in the data
  folder but not in resources.json is never taken over by a new resource.
- **Every save and every delete asks first** (Matt's rule from the web app). Ordinary saves: `Confirm.ask`.
  Destructive or cascading ones (a whole resource): a sheet where the name is typed. The web app's listed
  exceptions (ticking a list item, editing a list line, drag-moves) stay exceptions, and so do the Features
  switches (Matt, December 25, 2026: they only show or hide a page and never touch what it holds, so they act at
  once — the web app asked, the Mac app does not), and so does Save on a note (same day: "there is no need to
  verify the save, just save it"). Other saves still ask until Matt says otherwise for them.
- **Renaming a resource renames its folder** (Matt, December 25, 2026; the web app kept the folder). So a path
  written inside a resource's files is always relative to the resource's folder and never contains its name, and
  a window finds its resource by id, never by folder (`WindowSession.settle`). When the AI Vault arrives, its
  per-resource folder has to follow a rename too.
- **A name that can't be used is said while it is typed** (`DataStore.nameProblem`, used by Add Resource and by
  Settings › Name): the button stays off, so a clash is never met after pressing it.
- **Money is whole cents in memory** and dollars in the JSON files (`"amount": 12.34`), as the web app's files had.
- **"Today" is the Mac's local day** (`Clock.today`), never UTC. Stamps in files are UTC (`Clock.stamp`).
- **A file you add keeps its name; only spaces become underscores** (`Naming.fileOrFolderName`, `Naming.freeName`).
- **Files are written whole and swapped in** (`AtomicFile.write`), private ones with mode 0600 before the swap.
- **JSON keeps its key order** (`JSONObject`), so a saved file doesn't reshuffle, and keys the app doesn't know are
  kept (`AppSettings.file`).
- **Compare paths as text at the moment of comparing** (`.path` of a standardized URL): the same folder can be
  spelled with or without a closing slash, or as /tmp and /private/tmp.
- **A panel's frost must not take clicks.** The backdrop behind a panel is a whole-window picture cut down to the
  panel; cutting only changes what is drawn, so `Glass` marks it `.allowsHitTesting(false)`. Without that, every
  panel swallowed the clicks of the panels before it: Settings, the Dashboard's buttons and the cards' buttons
  were dead in Matt's first try (December 25, 2026). The pictures looked perfect, so a picture is not enough:
  after building a page, press its controls with `MBM_CLICK` (Docs/Development.md) and look at the result.
- **One window, one `WindowSession`** (the resource and page in front, its sheet, ⌘K); `AppModel` holds what all
  windows share (data folder, resources, settings, the look). A page reads the resource from `session.active`,
  never from the model. `WindowRoot` settles its session when the list of resources or the data folder changes.
  Menu-bar commands reach the window in front through `@FocusedObject`.
- **Settings has two parts.** The top is for every resource (settings.json). With a resource open, the bottom —
  under the "Only for <name>" bar — is that resource's own (`ResourceSettings`: Name, Features, Delete). Matt asked
  for that order and for the bar. Anything that belongs to one resource goes there: the category lists for
  Documents, the Ledger and Contacts, and the Info groups under Features, join it when those pages are built.
- **A page reads and writes through `ResourceStore`** (`model.files(of:)`): table files (`rows` / `write`), ids
  from `newID` (never reused: next_ids.json), `trash` for anything removed. After a change a page calls
  `model.saved(in:)` so other windows on that resource read again (`model.saves`). A table file that can't be read
  is an error, never treated as empty and written over.
- **A page's row and tile buttons that only show under the mouse can't be pressed in a test run** (`MBM_CLICK`
  doesn't move the mouse): give every such action a second way in (a right-click menu, a sheet), and say which
  were not pressed.
- **Menus inside forms are `ChoiceMenu`, not `Picker`.** The Mac's own pop-up button drew white words on the light
  sheet when the Mac was in dark mode; `ChoiceMenu` is drawn by the app in its own colours.
- **A row of fixed-width things must not push a page wider than the window** (the whole window then slides off to
  the left): use `Flow` so they wrap, and check each page at the smallest window size, 1100 × 680.
- **`Color.clear` takes all the height it is offered**: give a row that uses it as a spacer a height.
- **The Mac already has a type named `Picture`**; the library's entry is `PictureEntry`.
- **The frost is not a system material.** `Look` blurs the wallpaper once and `Glass` draws it behind each panel
  where the panel sits (`WindowSpace`, `windowSize`). That is why pictures taken with `MBM_SNAP` match the screen.
  A sheet is its own window and uses the plain `Palette.sheet` ground.
- **The Mac's own controls follow the app's mode** through `.preferredColorScheme` on `RootView`; without it a
  light app on a dark Mac drew white labels on white panels.
- **The window's three buttons are moved** into the menu panel by `WindowDresser.placeButtons` after every resize.
- **Settings being tried out live in `AppModel.preview`** and are dropped on leaving Settings; only Save writes.
- When checking by running the app, use the debug binary on a scratch `MBM_HOME`, and never `pkill` by a pattern
  that could match the installed app.

## Money (phase 4): rules that exist for a reason

- **`Financials/transactions.json` is the ledger**; the year's `transactions.csv` is written from it and never
  read. A transaction's amount is typed as a plus number; its kind gives the sign.
- **Marking an invoice or bill paid writes a ledger transaction and remembers its number** (`ledger_txn_id`);
  marking it unpaid takes that same transaction out. An invoice marked paid by hand takes no payments, a
  payment can't be more than what is owed, and an invoice paid in full by its payments is reopened only by
  deleting a payment. These are the web version's rules (its review of October 2026); the tests hold them.
- **Deleting an invoice, a bill or a template never touches the ledger**: money that was recorded stays.
- **Income is only the kinds marked as income.** Capital Contribution is an owner's money: shown apart on the
  Dashboard, in profit and loss and in the PDF, and left out of the months chart and the tax estimate.
- **Recurring templates run in `AppModel.runRecurring`**: when a data folder is opened and when the day changes
  (looked at hourly). A template's next day is written after every single one it makes, so a failure never
  makes the same invoice twice. A bad template is skipped; the others still run.
- **Budget and Reports are two pages** (`BudgetPage`, `ReportsPage`, both over `FiguresState` / `ReportsData`).
  The web version had one page behind both rows and so hid Reports for a project; here a project has both rows
  (`Nav.groups`), or it would lose the reports.
- **A figure leads to its transactions**: Reports sends the window to the Ledger with the errand
  `show|<year>|<category>` (`LedgerPage.follow`). Any new summary of ledger money should offer the same.
- **An invoice, a bill and a template carry a Ledger `category`** (a key the web version's files don't have),
  so the line Mark paid writes is categorized. The ledger line's counterparty is the customer's first line only.
- **Percent beside last year is only said when it means something** (last year above zero, under 500%);
  otherwise last year's own figure is shown (`Headlines.compare` / `was`).
- **The tax rate saves as it is typed** (the web version kept it in the browser); it only changes the estimate.
- **A PDF is running text** (`PDFText` → `PDFPages`): columns are tab stops, a long description is cut into
  lines by `PDFText.wrap` so it can't push the columns, and a rule is an empty paragraph marked
  `PDFPages.rule` that `PDFPages` draws as a line (a text block's border did not draw).
- **Reports and dues for a page that is turned off are left out** (`offPages`), as with Recently updated.

## Tools (phase 6): rules that exist for a reason

- **A reminder is never stored.** `ResourceStore.reminders` reads each one from where its date is kept
  (`ReminderSource.all`, generated from the web version's table, plus invoices, bills, events and action items).
  Only completions are kept (`Notifications/completions.json`); a snooze lives in `AppModel.snoozed` until the
  app quits, as the web version's lasted until sign-out.
- **Completing moves a repeating thing on** (compliance, recurring expense, home and equipment maintenance) and
  keeps the end of a month (`Reminders.rollForward`); a one-time compliance event gets `completed_at` instead.
- **Moving a reminder changes the date where it is kept**, and always asks first (`AppModel.reschedule`).
- **Search reads the files each time**; there is no index to fall out of step. The words inside PDFs and Word
  files are read by the app (`DocumentWords`, remembered until the file changes). **Logins are never searched**,
  and what a turned-off page or Info group holds is not found.
- **Restore only ever makes a new resource.** It never replaces one that is there; a web-version backup is
  refused with a line pointing at the import script.
- **Zips are made with the Mac's own `ditto`** (`Zip`), from a temporary copy; nothing is zipped in place.
- The Dashboard's reminder list replaced the small invoice-and-bill block of phase 4 (`AppModel.dashboard`).

## Phases 7 and 8, not pressed or tried

(Matt, December 26, 2026: he has since used the assistant with a real ChatGPT model, "it worked fine", and had
the Ledger's bank window sign in to his real bank and take a statement it downloaded. Which build was not
said. What follows is what CLAUDE itself never tried; a model on this Mac is still untried by anyone.)

Never tried against a real AI service (only the stand-in on this Mac), so: a real model's use of the 50 tools
(whether it calls `create_document` when asked for a PDF, and how often the app's check has to step in),
its answers' formatting, the real Keychain (saving, the Mac's "allow" question, Remove), a model on this Mac,
the internet tools against real sites, DuckDuckGo's page as it is today, Build the Index with a real embeddings
model. Not pressed: typing a question (questions were sent with `MBM_ASK`), Return to send, Stop, Dismiss, the
"Looked at" line, a suggestion chip, Earlier chats and deleting one, New chat, a vault file link, the switches
and boxes of Settings › AI assistant except Try It, Choose…, the vault folder chooser, AI Assist, AI Polish in
the minutes box, Tab and Return in the minutes box (their rules and their wiring are tested, no key was pressed),
⌘J. Pressed and seen working (stand-in service, scratch data): a question answered from the ledger with a
table, a numbered list and links; a link (the Ledger opened, the panel stayed); a suggested expense and Apply
(the ledger file checked); help; the over-the-window layout; Try It; AI Polish on a note and Accept; dark mode
at 1100 × 680. The import script: run on a made-up folder and on Matt's real one (read-only); the question
about the Keychain was never answered yes.

## Phase 6, not pressed in a test run

Typing (the Search box, an event's title, a new name on restore), dragging an item to another day, Move in the
day sheet, Snooze, every save panel and file chooser (Save a Backup, the year-end package, Save Everything,
Choose a Backup), clicking a search result. Pressed and seen working: a day on the Calendar (its sheet),
Complete on the Dashboard (the completions file checked), a search handed over as an errand (`MBM_ERRAND`).
Backup, the year-end package and restore are covered by tests that really zip and unzip.

## After Matt's first real use (December 26, 2026): rules that exist for a reason

- **Never bind a form's boxes to `$rows[i]` or `ForEach($rows)` when a row can go away.** The app crashed on
  Matt's real data that way (the Mac's crash report: `Binding<[A]>.subscript.getter` → `Array._checkSubscript`,
  on a mouse-up): after a row is removed, or the list is replaced by a shorter one, SwiftUI reads the gone
  row's binding once more. Use `$rows.row(i, or:)` / `$rows.row(id:or:)` (Pieces.swift), or better, show rows
  as plain values and change them in a sheet that works on a copy (how the minutes do it now). It could not be
  made to happen again by pressing, so a picture or a click test proves nothing here: keep the rule.
- **A crash on his Mac leaves a report** in `~/Library/Logs/DiagnosticReports/My Business Manager-*.ips`
  (JSON after the first line; the thread with `triggered` is the one that failed). Look there first.
- **The note editor** (NoteEditor.swift) shows a note as it reads and saves plain Markdown. What a character
  is lives in its own attributes (`.noteBold`, `.noteItalic`, `.noteCode`, `.noteLink`; `.noteKind` and
  `.noteIndent` for its paragraph); fonts and spacing are worked out from those (`NoteRich.attributes`,
  `restyle`), never read back. Bullets, numbers, the quote bar, the code ground and the line across are drawn
  by `NoteLayoutManager`, they are not characters. The text always ends with one line break that is not part
  of the note (the end mark): the insertion point can't pass it and it can't be deleted.
- **`NoteMarkup.read` and `write` are exact inverses** for whatever the editor can make (NoteMarkupTests),
  and one line of the file is one paragraph. Bold is always written outside italic, and the reader pairs the
  stars as the writer writes them: change one only with the other. A note written by hand must keep reading
  as the web version drew it.
- **Showing a note is not changing it**: the editor tells `changed` only for the person's own edits, and
  `NotesState.dirty` compares what the Markdown means, so opening a note written by hand never offers Save.
- **Only plain words are taken in** when pasting or dropping into a note (`readablePasteboardTypes`).
- **Underline is `<u>…</u>` in the file** (Markdown has none), always written outside the stars. **An address
  typed out is a link to itself** (`NoteMarkup.addresses`, used by the reader, by `normalised` and by the
  editor's `linkAddresses`), written bare when it reads back the same; a link with a name keeps its brackets.
- **A date is always chosen with `DayField`** and a time with `TimeField` (Pickers.swift): boxes that open the
  app's own roomy windows (Matt: "a larger, polished window" every time a calendar comes up). Never put the
  Mac's own `DatePicker` in a form again.
- **The menu is two boxes**: the pages (they scroll) and, apart, Assistant and Settings (they don't).
- **Every text size and every fixed width or height in a view is written `Z(…)`** (Design.swift): the number
  it was designed with, scaled by Settings › Text size (`TextScale.value`, 0.8 to 1.5). `.font(.system(size:
  Z(13)))`, `.frame(width: Z(300))`, also the note editor's own fonts and the widths at which pages switch to
  their tighter layout. Paddings, spacings, corner radii and hairlines (under 4) are left as they are. A new
  view that writes a bare number will stay small when everything else grows. PDFs never use `Z`. The window is
  drawn again when the size changes (`RootView`'s `.id`), which is why the slider for it (`StopSlider`, Matt
  asked for a slider with fixed places) hands its value over only when the mouse is let go: a change in the
  middle of a drag would take the knob out of the hand. In a picture taken by `MBM_SNAP`, text marked
  `accessibilityHidden` was not drawn; don't use that mark on text that should be seen in pictures.
- **The minutes box stays a plain box with its Tab and Return rules** (Matt: he types into it live during a
  meeting; "do NOT change how we add data" there). The rich editor is for Notes only.
- **Motion rules** (`Vote` in Minutes.swift): mover ≠ seconder; neither is listed under For / Against /
  Abstained; one side per person. They are applied when a motion is opened and when it is closed with Done;
  saved minutes are not rewritten until then.

## The review of December 26, 2026 (version 1.0.1): rules that exist for a reason

- **Every bug of the review's list was fixed by the end of December 26, 2026** (four picks by Matt; 1.1.0,
  313 tests). `scratch/review_2026-12-26/OUTSTANDING.md` now holds what is his to decide, what was never
  tried for real, and the features nothing was built of (UP1–UP21, NEW1–NEW10).
- **What was left then was in `scratch/review_2026-12-26/OUTSTANDING.md`**, with the reviewers' full reports beside
  it. Matt picks from it; nothing there is to be fixed unasked. He asked for a list, and only "major" things
  fixed at once; what was fixed is in the CHANGELOG under 1.0.1. A re-import of his data was not needed.
- **Every page has the Help button** because every page uses `PageHeader` (Design.swift), which ends with
  `HelpButton`. A page's help is one topic in `PageHelp` (Core) and names its buttons by their words: change
  the topic in the same change as the button. `Docs/Pages.md` is written from it (`MBM_WRITE_DOCS=1 swift test
  --filter PageHelpTests`), and a test fails when they differ. A resource of the personal kind is "this
  personal workspace" in a sentence (`ResourceType.noun`), never "this personal".
- **A decimal becomes a whole number through `Cents.whole` (nil beyond ten trillion dollars) or
  `Double.nearestWhole` (clamped), never `Int(x.rounded())`**: a number too large for an Int stops the app,
  and twenty digits in an amount box did. Anything typed, read from a file or sent by the assistant can be
  that large.
- **The spaces at the edges of every PIECE between two marks are not part of it** (`NoteMarkup.normalised`,
  `trimEdges`): italic is written inside bold, and both inside a link's words and inside `<u>`, so a stretch
  is cut wherever one of those begins or ends, and each cut piece is trimmed. Before, an italic sentence with
  a bold word came back with its stars showing.
- **The stress tests (StressTests.swift) hold rules, not answers**: what is written reads back the same, a
  date moves forward, nothing crashes. The note generator leaves out the known gaps (N1 to N6 in the list);
  `testTheKnownGapsOfTheNoteFormatAreStillGaps` fails when one is fixed, so that the generator is widened.
- **A statement is compared in three passes over all its lines** (the bank's number, its words on the same
  day, the amount within four days), and two things that both carry a bank number are never paired loosely.
- **A note's words are read with `readBody` in the editor** (it throws when the file is there but can't be
  read; `body(of:)` is for Search and the assistant and gives nothing). `updateNote` refuses to write over a
  file it can't read.
- **`ResourceStore.trash` only takes what is inside the resource's folder**; a `receipts_dir` that is empty is
  no folder; a resource whose `dir_name` is not one plain name is not a resource.
- **A window's close and the app's quit ask `WindowSession.mayLeave`** (`CloseGuard`, a stand-in delegate put
  in front of the window's own by `WindowDresser`; `AppModel.mayQuit`). A page that holds unsaved words sets
  `mayLeave`.
- **The assistant only ever READS the AI Vault** (Matt, December 26, 2026: it is reference material). No tool
  writes there, `Vault.tree` and `search` make nothing, links inside it are not followed, and
  `login_data.json` / `login_folders.json` are never listed or read through it. The vault can be any folder
  except the data folder itself (`DataStore.mayBeVault`). **The APP keeps one empty folder per resource in the
  vault, named like the resource's own folder** (Matt, same day: "YES", made when a resource is added, and
  renamed with it: "we want the names to always match"): `DataStore.makeVaultFolder`, called by
  `createResource`, `renameResource`, on opening a data folder and when another vault is chosen. A vault kept
  elsewhere that is not there right now is not made up from nothing. Deleting a resource leaves its vault
  folder alone.
- **The import script writes `resources.json` last** and `next_ids.json` into every resource (the web
  database's `sqlite_sequence`, under the Mac app's own counter names; `ImportScriptTests` checks every name).
  A new table or counter in the app needs its name there.

## Version 1.1.0 (the review's bug list): rules that exist for a reason

- **1.1.0 was the first review's list** (finished, and installed by Matt, on the evening of December 26, 2026);
  the version is 1.3.0 (1.2.0 was the second code review's majors and Tier 1; 1.2.1 its Tiers 2 and 3 and eight of Tier 4;
  1.3.0 the assistant's spreadsheets and its preview window; 24 small ones of Tier 4 are open). He picks the next group each time; bugs come before features. What is open now: `scratch/review_2026-12-26_second/OUTSTANDING.md` (the first review's own
  file, `scratch/review_2026-12-26/OUTSTANDING.md`, holds the features nothing was built of).
- **A numbered item's number is counted, never stored**, by `NoteMarkup.Count` (the reader, the writer, the
  editor's drawing, a made document and its plain text all use it). An empty line ends a list unless the next
  item is marked `continues` (it counts on across the empty line: how a hand-written list with empty lines
  between its items reads). The reader takes "N. words" as an item only when N is the next number, or 1.
- **A web address ends at a Markdown mark** (`NoteMarkup.addressEnds`: `\ * [ ] \` < > "`), and is looked for
  in each stretch of one look, because that is what stands between two marks in the file. A closing bracket
  whose opening one is in the address belongs to it. Inside a link's own words an address is just words.
- **The editor's own links carry `.noteAutoLink`**: they are taken away and made again from the words every
  time the paragraph changes. A link without the mark was given by the person and is never touched.
- **`StatementRow.setKind` is how a line's kind is changed** (it brings the sign). A statement is imported
  with one read and one write (`importStatement`), all or nothing.
- **`ResourceStore.put` / `mustBeThere`**: everything a store writes checks first that the resource's folder
  is still there. A new function that writes a resource's file uses `put` (or `write(rows:to:)`), never
  `AtomicFile.write` directly.
- **A page that holds unsaved words sets `session.unsaved` beside `session.mayLeave`.** Whatever draws every
  window again (text size, another data folder) asks `AppModel.windowsWithUnsavedWords` and refuses.
- **The assistant opens a site only when its HOST is known** (`AssistantTools.mayRead`, `knownHosts`): from
  the question, the records, a search result or a page read. What the model itself wrote (a suggestion, a
  document) makes nothing known. Text tools give long text `AssistantTools.pageOfText` characters at a time.
- **Text from outside is read by walking through it once**, never with a pattern that looks for the nearest
  closing from every opening (`HTMLText.dropping`, `words(ofHTML:)`, `Markdown.runs`' `find`,
  `NoteMarkup.brackets`): a page or a line made of thousands of unclosed openings took minutes to hours.
- **A file from someone else is never unpacked onto the disk to be read** (`Zip.entry`), and is read as the
  kind its name says (`DocumentWords`).
- **A thing read into the app's own type is saved with `x.row.over(old row)`** (Json.swift), never with
  `x.row` alone: the type knows only the keys the app uses, and the others in the file must stay. A key the
  app clears is written as null, not left out (left out, `over` would keep the old value).
- **A note keeps what the editor does not show**: a link's title (`NoteRun.title`, `.noteLinkTitle`) and the
  word after a code block's backticks (`NotePara.info`, on the block's first line only, `.noteCodeInfo`).
  `restyle` builds a paragraph's attributes afresh, so anything kept this way has to be carried there, in
  `NoteRich.attributed` and in `doc(from:)`: a new one that is forgotten in any of the three is lost by the
  first key press.
- **The link box and `link` both ask `linkTarget()`** for the words they are about (one paragraph at most).
- **A drag carries `DragTag.text(kind, resource:, id:)`**, never a bare number, and a place takes only its own
  kind from its own resource (`FolderPane.takes`, the Calendar's day).
- **Looking is not choosing**: opening the clock (`TimeField`) writes nothing unless the box was empty; a
  time `TimeOfDay.parts` can't read is left exactly as it is.
- **Something that finishes later and has a sheet to show waits with `session.whenFree()`**: setting
  `session.sheet` while another is open replaces it, with whatever was typed there.
- **A meeting is found by its number AND its file** (`saveMinutes`, `deleteMinutes(id:path:)`); two files with
  one number are put right by `repairMinutesNumbers`, called from `MinutesState.load`, never from `minutes()`
  (reading must not write).
- **A copy that replaces a file is made beside it and swapped in** (`AtomicFile.copy`).
- **Search and the assistant only read** (`notes(takingIn: false)`, `categories(_, writing: false)`): they run
  away from the main thread while the person works. Only a page takes a stray file in or writes first-time
  defaults. A new read used by either must write nothing.
- **Long work leaves the main thread and comes back to say how it went**: Search (`SearchPage.find`, after
  a pause, dropping an answer to a question that is no longer in the box), backups
  (`BackupPage.inBackground`), the Images page's small pictures (`Thumbs`). Anything drawn with AppKit (a
  PDF) is made BEFORE the work goes to the background.
- **A time is read by `TimeOfDay` (Core) however it was written and shown one way** ("2:30 PM"). Minutes
  keep that form; a calendar event keeps "14:30" (`clock24`), as the web version wrote it.
- **Several things deleted at once: one that can't go to the Trash stays listed, the others still go, the
  list is written for what went** (`deleteDocuments`, `deletePictures`, `leftBehind`). A picture's Trash is
  found by its file (`pictureTrash`), never by its number.
- **The thing in front deleted in another window**: with nothing unsaved the page closes it and says why
  (`notice`); with unsaved words it stays open and Save keeps them as a new one (`NotesState
  .deletedElsewhere`; minutes become a new meeting).
- **Settings being tried belong to the window on Settings** (`WindowSession.leaveSettings`, `closing`); a
  tried text size is held while another window has unsaved words (`AppModel.holdsSize`,
  `releaseHeldSize`). Never call `model.dropPreview()` from a window that is not on Settings.
- **The day is `AppModel.day`**: `dayMayHaveChanged` (the Mac's `NSCalendarDayChanged`, and the hourly look)
  runs the recurring templates and has every page read again.
- **A new data folder is never made inside another one** (`DataStore.dataFolder(above:)`), and an empty
  folder chosen from "Your data folder is not there" is asked about first (`useInPlaceOfMissing`).
- **A secret goes to the clipboard through `SecretClipboard.copy`** (marked concealed, this Mac only, taken
  off after 90 seconds if it is still what the app put there).
- **Two code blocks in a row are parted by an empty line when read** (there is no mark for "a block starts
  here"); a block of one empty line is written as an empty block.
- **resources.json is written over what it held** (`DataStore.write`): a line the app can't read stays as it
  is, a key it does not use stays, and a new resource's number counts those lines too (`nextResourceID`).
  Never build the list from `Resource` values alone.
- **A data folder that is there but can't be opened is `.damaged(path, reason)`**, never `.missing`: the
  reason is shown. `.missing` is only for a folder that is not there.
- **The Mac app never archives, but shows what is archived** (`AppModel.archived`, `bringBack`).
- **`AtomicFile.write` flushes before the swap; `AtomicFile.sweep` clears the app's own half-written files**
  (`isLeftover`: ".<name>.tmp-<n>-<n>", older than a day) when a data folder is opened, and a backup's copy is
  swept whatever their age. Nothing else is ever deleted for good.
- **The JSON reader is strict** (a key twice, a whole number beyond 64 bits, `1.` `.5` `+1` `007` are
  errors with their line). It reads everything the app writes (a stress test holds that); Matt's real files
  were checked read-only before it went in. Loosening it brings back "read wrong, written back changed".
- **Read the list before copying a file in** (`addDocument`); **when two files must change, the one whose
  half-done state is harmless goes second** (`deleteChecklist`: the list first, then its items).
- **The 1099-NEC line is `Reports.ten99Line(year)`**, by the year the payments were made; a year past
  `lastKnown1099Year` uses the last figure and says so (`Ten99.caution`). Add each year's figure there.
- **A kind of resource inside a sentence is `type.noun`**, never `type.label.lowercased()` (a test reads the
  sources for it).
- During the tests the Mac's own text system may print "CoreData: error … AddressBook": that is the spell
  checker asking for the Contacts names and being refused. The app has no code that reads Contacts.
- **A model on this Mac needs no key** (`AIService.isLocal`), and plain http to it is allowed by
  `NSAllowsLocalNetworking` in the built app's Info.plist (BUILD_APP.sh): that only shows in the built app,
  not in the debug binary. Tried with the stand-in at localhost and 127.0.0.1; never with a real model.

## The enhancements of 1.1.0 (December 26, 2026): rules that exist for a reason

Matt picked eighteen from the review's list (UP1–3, 5–10, 12–20) first; a second set of ten followed the same
day (the next section). What each does is in the CHANGELOG; the new files are in Docs/Format.md.

- **A split transaction has no category of its own; every sum by category goes over `txn.pieces`**
  (`txns.flatMap(\.pieces)`). A new report that groups by category and reads `t.category` directly will leave
  the splits out. The Ledger shows `shownCategory`; the filter goes by `categories`.
- **Every change to the Ledger passes `mustBeUnlocked` and writes `noteChange`** (add, change, delete, a
  statement). A new way of writing a transaction that does not go through `appended` / `updateTransaction` /
  `deleteTransaction` skips the lock and the history. Locking or unlocking clears Undo.
- **`report_settings.json` is one object with several keys**: always `setReportSetting(key, value)`, never a
  write of the whole file (that dropped the others).
- **Tax figures are per year and say when they are not that year's** (`TaxYearFigures.of`, `MileageRates
  .rate`, `Reports.ten99Line`): 2026 and 2027 are complete for the worksheet; 2027's mileage rate was not named when
  this was written (the person adds it: Settings › Mileage rates). Add a year's figures in those three places; never show a stand-in figure without its note.
  The worksheet and the tax-line names were checked against secondary sources and memory, not the forms
  themselves: the pages say "check against the year's own form", and that sentence has to stay.
- **An estimate is not owed**: everything that adds up what customers owe asks `invoice.isOwed` (not
  `!isPaid && !isVoid`). A credit note is a `Payment` with `isCredit` and no Ledger line.
- **A note's link to a record is `mbm-nav:`** (`AssistantLink.to(page, errand:)`), what Search's hits lead
  to. The editor keeps such an address as it is (`link`), and a click goes through `followRecord`. Logins are
  never offered (they are not in Search).
- **Undo is file-level** (`UndoJournal`, on `DataStore`): `put`, `trash`, `removeFile`, `noteCreated` and a
  move tell it; one turn of the main thread is one step. Anything that writes a resource's file some other
  way is invisible to Undo and breaks it (the mark check then refuses). Not recorded on purpose:
  `next_ids.json`, the Ledger's history, the assistant's log, what the app does by itself (`unrecorded`), and
  anything off the main thread. In tests the journal is off unless a test turns it on.
- **Search and the assistant never wait for text recognition**: `DocumentWords.read` gives what `ScanWords`
  has already read; the reading runs in the background (`AppModel.readScans`) and is kept in the app's own
  folder, not the data folder. Tests do not start it (`readsScansInTests`).
- **A scheduled backup only touches files named like its own** (`keptBackups`); older ones go to the Trash.
  `backupRunning` is shown in every window (`BackupRunningBar`) and asked about on quit.
- **Mac notifications need the installed app** (`DueNotifications.available`); the calendar file is in the
  app's own folder and is removed when its switch goes off.
- **What the assistant may look at is `offPages ∪ assistantHidden()`** in `aiTools`. Its log
  (`logAssistant`) is written for every exchange, Apply and Dismiss; keep it when adding a way to act.
- **A helper program that has to be stopped is stopped with SIGKILL, and nothing more is read from it**
  (`Zip.piped`): `terminate()` then reading to the end waited for ever when `unzip` was already exiting (its
  own signal handler deadlocked). A test run hung on it for eleven minutes, once.
- **A menu of actions in a page's header is `MenuButton`**, not SwiftUI's `Menu` (that drew plain coloured
  words beside the app's buttons). Its items can't be pressed in a test run.
- **Not pressed by hand, any of it**: every new sheet was opened at most once in a picture (the Ledger and
  Invoices headers, the Settings card for backups, the new-transaction sheet, Documents, Budget). Typing,
  the menus' items, the record picker, a real statement with rules, a real scheduled backup, notifications,
  subscribing Apple Calendar to the file, ⌘Z in the running app: tests only.

## The second set of enhancements of 1.1.0 (December 26, 2026): rules that exist for a reason

Matt picked ten more (UP6, UP7, UP8, UP15, NEW2, NEW3, NEW6, NEW8, NEW9, NEW10). Four pages came of it:
Forecast, Check-up and Tax Tools under Finances, History under Tools. Not built: UP4, UP11, UP21, NEW1, NEW4,
NEW5, NEW7.

- **A tax number is as private as a login.** `ResourceStore.privateFiles` (logins, login folders,
  `Financials/1099_details.json`) is the one list: Export Everything, the vault reader (`Vault.never`, by file
  name) and History all go by it. No assistant tool reads the 1099 details and none may be added; the test
  that puts a secret in front of every reading tool puts a tax number there too.
- **The IRS file's columns are the IRS's own** (`Ten99File.header`, from its "Template Formatting Guidelines"
  for 2025 forms, read as a PDF from irs.gov). It is written without the mark `CSV.data` puts at the front
  (the first column's name would not be "Form Type" any more). When the IRS publishes a later template,
  change `header`, `guideYear` and the sheet's sentence together.
- **A backup that should be sealed is never made open** (`runScheduledBackup` throws `noBackupPassword`;
  `BackupPage.sealing`). The password is only in the Keychain (`BackupPassword`, built like `AIKey`: a file in
  MBM_HOME in a development run, memory in a test) and is kept exactly as typed. `BackupLock.rounds` is
  lowered in tests and nowhere else. A sealed file says its own rounds, so raising the number never locks an
  old backup out.
- **History is kept in the resource's own folder** (`History/`, `ResourceStore.historyHome`). It was first
  put in the app's own folder; Matt asked the same day for it to be in backups and to reach a second Mac.
  It is still not a record: nothing reads it but the History page, `History.skips` keeps it from being a
  thing with a history of its own, Export Everything leaves it out, and it is written only while the
  resource's folder is there (`mayWrite`: a store of a renamed folder must not make the old folder again).
  It is on only when `AppModel` switches it on (off in tests unless `historyInTests`).
- **History hangs on the same three places as Undo** (`ResourceStore.put`, `trash`, `removeFile`). A list
  file's ENTRIES are kept (by the first "…_id" every entry has, `numberKey`); any other file whole;
  `History.wholeFiles` (the bookmarks tree) whole although it is a list. `History.skips` is what is never
  kept. A change in only `bookkeeping` keys is no version, and versions of one thing within `quiet` seconds
  are one, except inside `always` (a restore must always leave what it replaced).
- **Restoring goes through the page's own rules where there are any**: the Ledger's lock and its own history,
  a note's own save, and an invoice's or bill's paid state stays as it is now (`stateKeys`). A new kind of
  record with rules of its own needs its case in `restore` and `putBack`.
- **What the app does by itself leaves no version** (`history.unrecorded`; the example data of a development
  run is made inside it).
- **A check of the Check-up reads and never writes**, and has three states: `waits` (the month is not over,
  or something has to be filled in first) is not held against the books. Which checks count is the person's
  (`setCheck`); the year's two are skipped for a month. A new check needs its `needs` page, so that it is
  left out when that page is off.
- **`Financials/checkup.json` and `report_settings.json` are one object each with several keys**: change one
  key through `writeCheckup` / `setReportSetting`, never by writing the file.
- **The forecast is a reading, never a record**: nothing but the "everyday money" figure is written. An
  overdue invoice or bill is counted today, and says so.
- **Tax Tools are worksheets**: every page says what it leaves out (mid-quarter rule, a car's limits, the
  home's own depreciation, the state's rates). Those sentences stay. The depreciation tables are Publication
  946's half-year ones; a schedule always adds up to the basis exactly (the last year takes the rounding).
  How an asset is written off is kept ON the asset's row of the Info page's register (three extra keys),
  never in a second list.
- **A field of the Info page is renamed by its label, never by its `column`** (the column is the key in
  everyone's files). The name it had goes into the field's `aliases`, and the assistant is told from there
  that both names mean one field (`AssistantWords.otherNames`, the navigation guide, `also_called` in
  `list_business_info_sections`). Matt, December 26, 2026: "EIN" became "EIN number" and "DUNS number" was
  added to a business's Company record; the assistant must answer to EIN / EIN number and DUNS / DUNS number.
  `InfoRegistryData.swift` and `scratch/registry/registry.json` are changed together.
- **The paperwork's dates are reminders** (`reminders()`, kind `tax_paperwork`, id "<tax year>:<key>"):
  only lines with a date, not ticked, not worked out by the app, and with `reminds` (a line only some people
  have is on the list but not reminded of). Completing one ticks the list (nothing goes into completions);
  the IRS's dates are not moved. The year before the one in front is reminded of only when its list was ever
  used. A project has no built-in lines. `reminders()` is read by Search's neighbours and the assistant
  away from the main thread: `taxPaperwork` must stay a reading.
- **The 1099 file is written in a template's columns when one was chosen** (`Ten99File.fit`, by the columns'
  names without stars, spaces or capitals; `boxWords` for a box under another year's name). A template that
  lacks a column which would hold something is refused, never silently written without it.
- **A folder is deleted only after the STORE has looked for things in it** (`holds(_:folder:)`); what a page
  says about it is not trusted (it may be a moment old). A new kind of folder needs its case there.
- **Cents come from digits, not from a decimal number** (`Cents.parse`); `Cents.whole` rounds a file's figure
  on its thousandths first. 1.005 is $1.01.
- **From the second code review (December 26, 2026; `scratch/review_2026-12-26_second/OUTSTANDING.md` holds
  what is open):**
  - **Ask everything that can refuse BEFORE the first write** when one action writes more than once
    (`applyStatement`, `putBack`). A refusal after the first write, with a message saying nothing changed,
    made the person do it again, and the first half was done twice.
  - **Putting back forgets nothing.** `recentlyDeleted()` lists what is gone NOW (`isThere`), so Undo of a
    put-back shows the thing again. It lists only what stands by itself: `dependents` (an invoice's lines
    and payments) come with their invoice, and a Ledger line that went as a side effect of an invoice or a
    bill is not listed.
  - **`whyNotRestored`** is where a kind of record says it is only looked at (an invoice; a paid bill).
    `stateKeys` is what a restore leaves as it is now (a bill's paid state, a template's next day).
  - **`ResourceStore.removeFile` is for a file that is being replaced, and tells the History nothing**; a
    deletion the person made goes through `trash`.
  - **What the assistant is sent is built from `off ∪ assistantHidden()`**: the tools, the instructions
    (`AssistantWords.system(…hidden:)`) and the index. A new place that sends words to the AI service has
    to take both.
  - **Where a file is inside a folder is worked out from the real paths of both** (`resolvingSymlinksInPath`),
    never by cutting one path by the length of another. Private files are also told by their bare names
    (`ResourceStore.privateNames`).
  - **A file is private by its NAME wherever it is met** (`ResourceStore.isPrivateName`: the three files,
    their exported .csv forms, the 1099 file for the IRS; capitals don't matter). The vault and a document's
    words go by it. A new way the app writes private data out needs its name there.
  - **A tool that reads more than its own page says so** (`AssistantTools.alsoReads`, `infoGroup`): it is
    offered only when all of it may be looked at.
  - **Text from outside makes a site "seen", not "known"** (`outsideText`, `seenHosts`): its front page or an
    address given exactly, nothing made up there. A new tool that returns outside text goes into `outsideText`.
  - **The AI key is sent only where `AIService.mayHaveKey` says** (the host it was saved for, https, not
    local): always through `AppModel.aiKey(for:)`, never `AIKey.read()` straight into a service.
  - **What is held outside the data folder is cleared on quit and swept at the start** (`UndoJournal
    .sweepLeftovers`, by the number of the app that made it; `SecretClipboard.clearNow`).
  - **The vault may be any folder; one resource's folder in it may not be the data folder or a folder the
    data folder is inside** (`mayBeResourceVault`).
  - **A page never clears `session.mayLeave` in `onDisappear`**: the window clears it on every way out, and
    the next page may already have set its own.
- **From Tier 2 of the second review (December 26, 2026, late):**
  - **A setting whose other half is saved at once is saved at once too** (`AppModel.setBackupProtect`: the
    password goes into the Keychain with a notice of its own, so the switch can't stay a tried setting).
    It changes `settings` AND `preview`, so the page's other tried changes stay tried.
  - **The books file is asked `booksProblem()` before anything goes by the lock or the opening balance**:
    there and unreadable refuses; not there is "open, 0". Never read it with a quiet fallback again.
  - **In a statement's third pass a transaction with bank words only counts on its own day**; the four
    days are for what was typed by hand.
  - **What the next typed character carries is set in `refreshTyping`**: the fourth place (after
    `NoteRich.attributed`, `restyle` and `doc(from:)`) for anything a paragraph keeps without showing it.
  - **`setBudget` with no `notes` keeps the notes**; a function called by a page that has no box for a
    field must not clear that field.
  - **A folder is looked for when a thing is put INTO it** (`folderMustBeThere`; an unchanged folder is
    not asked about, so an old row can still be saved), and the History writes a row back through
    `withFolderThatIsThere`. A new list filed in folders goes into `ResourceStore.filedIn`.
  - **A menu command that shows a sheet is off while a sheet is open**; a statement's review waits with
    `whenFree()`. `readStatement` brings `session.window` forward, not "the first window without a sheet".
  - **Tried settings go when the LAST window on Settings leaves** (`AppModel.isOnSettings`); a closed
    window (`WindowSession.closed`) never counts.
  - **Only a file named exactly like the app's backups is the app's own** (`keptBackups`).
  - **A template is replaced only with `replacing: true`**, after the page asked.
- **From Tier 3 of the second review (December 26, 2026, late):**
  - **A payee is compared by `Reports.payeeKey`** (capitals, spaces and marks don't count) wherever money
    paid to someone is added up or looked up: the 1099 list, the W-9, the tax details.
  - **Who needs a 1099 is `Ten99Need`**: of those paid enough, only the ones under Vendors (that is how the
    app is told who did work). The Check-up and the paperwork go by it; Reports' prep table still lists
    everyone. Matt may reverse this; change it in that one type.
  - **A sum by tax line keeps the two sides apart** (`byTaxLine`: `TaxForm.incomeLines`; a line of neither
    side shows income and expenses as two entries).
  - **A worksheet is shown only when `reportHasWorksheet(year:)`**; `worksheetInputs` is the one place that
    says what an unfilled one starts from.
  - **Cents from a decimal number come from its digits** (`Cents.whole` goes through `Cents.parse`): never
    round twice.
  - **A statement's headings are looked for** (`readCSV`: the first of the opening lines that names a date
    and money and holds no day); a file without any is read by what its columns hold.
  - **A bank rule fits whole words** (`BankRule.fits`).
  - **A list narrowed to a category adds up with `Txn.amount(under:)`**.
  - **A note's link to a record carries `id=<the Search entry's id>`** unless its errand is `focus|N`
    (`ResourceStore.address(of:)`, `recordID(in:)`). `AssistantLink` does not read `id`. A new kind of
    record in Search needs an id that stays the same for the record.
  - **A reminder's `section` belongs to the page the reminder is on** ("paperwork|2026" on the Check-up):
    build its link with `AssistantLink.to(page, errand:)`, never `toSection` by itself.
  - **Tax Tools takes the errands `home`, `sales`, `depreciation`, each perhaps with `|<year>`.**
  - **Depreciation in the year a thing goes**: nothing when it is the year it was bought (IRS's own words);
    the schedule's last year is not halved when it is already a part of a year (`lastIsPart`; reasoned, the
    publication has no sentence for it).
- **From the eight of Tier 4 (December 26, 2026, late):**
  - **A menu inside a sheet that would write on choosing is a draft**: the sheet keeps what was chosen and
    one button saves it after one question (`TaxLinesSheet`: `chosen` against `kept`). A menu on a page asks
    on the change. Only a SWITCH acts at once.
  - **A button that works something out and keeps the figures asks when the kept figures would change**,
    and not when they are the same (`WorksheetSheet.save`).
  - **A thing keeps a category (or a folder) it already has even when that is no longer in the list**; only
    a change INTO one is checked against the list (`updateDocument`, as `saveContact` does for folders).
  - **After work that may have shown a panel, a reason is said in the window** (`model.say`), not returned
    to a sheet that may be gone; only a wrong password brings the password sheet back (`withPassword`).
  - **Something that has to look at the result of a sheet waits for the sheet** (`InboxSheet.add`:
    `whenFree()`), it does not look one turn later.
  - **What the app does by itself and keeps failing at says so once a day** (`backupProblemSaid` holds the
    day and the words).
  - **Several things done at once say all of it** (`SeveralAdded.words`): what went in, then what did not.
- **The help has pictures** (Matt, December 26, 2026: "consider adding images to the online help … where it
  is applicable and needed", with My Notes' help as the model). `PageHelp.table` says which page shows which
  picture, after which section, with which caption; the files are `Help/pictures/*.jpg`, made by
  `tools/help_pictures/make.sh` from the debug build on the EXAMPLE data (`MBM_SAMPLE`), copied into the app
  by BUILD_APP.sh and found by `HelpPictures` (inside the app, or the repository above a bare debug binary).
  Rules: a picture shows only the app, never a word or a path of this Mac (so none of Settings, which names
  the data folder, and none of Logins & Secrets); a picture is added where it says more than the words, not
  on every page; when a page's layout or buttons change, its picture is made again and LOOKED AT; a caption
  is a sentence that also serves someone who can't see the picture. JPEG at 1600 pixels: as PNG the set was
  29 MB. The example data's dates follow today, so a picture made again shows other dates.
- **A test passes on any day, or it stops the install.** The night after December 26, 2026 Matt's first
  INSTALL_APP.sh in the new repository failed: a forecast test marked a bill paid "today" (the real date) and
  checked a forecast made for the 26th. Rules: a test gives the day to everything that takes one (`today:`);
  code and tests ask `Clock.now()` for the moment, never `Date()` (a stopwatch excepted); and the suite is run
  as of other dates before a change that deals with days is called done: `MBM_TEST_NOW=2027-01-01 swift test`
  (also a leap day and a year or two out). `MBM_TEST_NOW` is read only in a test run (`Home.isTesting`).
  The whole suite was run as of 2026-12-31, 2027-01-01, 2027-01-20, 2027-04-20, 2027-07-04, 2028-02-29 and
  2030-06-15 that night: all passed.
- **A list that is filled in after its sheet opens needs a height of its own** (`Ten99FileSheet` reads in its
  `init`; `InboxSheet`'s list has a fixed height): a `ScrollView` with only a largest height stayed as low as
  an empty one, and the rows were not to be seen.
- **Bringing in from an iPhone is the Mac's own Continuity Camera** (`DeviceImportView`,
  `NSMenuItem.importFromDeviceIdentifier`): no phone app. It can only be tried with a device near.
- Pressed on scratch data and checked in the files: the Check-up's tabs and What Counts…, Tax Tools' tabs,
  Set… on an asset, Mark Filed, a list tick as an earlier version, Look, Put Back of a budget line. Not
  pressed: typing in any new sheet, the More ways menu, the inbox list, a sealed backup through the window.

## The assistant (phase 7): rules that exist for a reason

- **Logins & Secrets never reach the assistant.** There is no tool for them and none may be added; Search (which
  two tools use) leaves them out; the index for search by meaning is built from the same list. Tests put a
  secret in and check it is in no tool's result and in nothing sent (`testEveryReadingToolAnswers…`,
  `testTheAssistantCallsATool…`). Keep those tests when adding a tool.
- **The assistant can make a document as a file, and nothing else is written by it** (Matt, December 26,
  2026: a PDF or a text file, "in the Downloads folder for now", with a click to preview it; December 27:
  also a spreadsheet, as an Excel workbook or a CSV file). `create_document`
  is the only tool that writes, and only a NEW file in Downloads or the folder chosen for these files in
  Settings (`MadeDocument.save`: never over a file that is there; the name keeps its spaces, unlike the data folder's files); it never touches a resource's records.
  The PDF is drawn by the app (`DocumentPDF`, the same running-text page-maker as the minutes; tables are tab
  stops). A development run writes to `$MBM_HOME/Downloads` and a test to its own home (`AppModel
  .downloadsFolder`, or the folder chosen in Settings: see below): never the real Downloads. The chat's card comes from the tool's own record
  (`ChatBubble.documents`), never from the answer's words. If Matt later wants them kept in the resource
  (he said "for now"), that is the Documents page's `addDocument`, staged like any other change.
- **What the assistant says it did is held against what it did** (Matt, same day: "tell the AI to verify its
  work so that it will actually create a file or perform an action without hallucinations"). Three layers, keep
  all three: the instructions (VERIFY BEFORE YOU SAY IT, and the "What is switched on right now" block, added
  after a model said it had no internet with the switch on); the tool looks at the file on the disk before it
  answers `"created": true`; and `Assistant.reply` compares the final answer with the tools' results
  (`claimsAction`, `succeeded`): one corrective round, then `AssistantReply.unbacked`, which the chat shows as
  a note from the app (shown only, `ChatState.local`). The note's words are true even when `claimsAction`
  guessed wrong ("in this answer nothing was made or prepared"), so keep them that way: the check is a list of
  phrases, not understanding. A new tool that does something must be added to `succeeded`.
- **A spreadsheet is the same tool with `rows` in place of `content`** (`Spreadsheet`, `MadeDocument.Draft`;
  formats "xlsx" and "csv"). Rules: the first row is the headings and stays words; a cell is a number only
  when it was sent as one or is plainly an amount (`Spreadsheet.amount`: never a text with zeros in front or
  a bare run of more than nine digits); a column gets ONE look (`looks`: dollars, two decimals, or plain),
  and a figure finer than a cent is never rounded in a CSV; text goes in as inline strings, so nothing is
  ever a formula. Dates stay text on purpose: as Excel dates the app's own reader (`FileWords.xlsx`, used
  by Search and the assistant) would read them back as day numbers. **The .xlsx is zipped in memory by
  `ZipBytes`, not by `ditto`** (ditto is for backups: it works on a folder on the disk and can add the
  Mac's own extras, and Excel offers to "repair" a workbook holding a part it does not know); the test
  holds that the file has exactly its six parts and that the Mac's `unzip -t` finds them whole. One sheet
  per workbook; if Matt asks for several, that is a `sheets` parameter and a loop in `xlsx`. Opened in
  Microsoft Excel once, by hand, from a stand-in run. Matt built and tried it the same day: "The
  spreadsheet functionality works great" (which model, and whether a CSV file was among what he made,
  was not said). CLAUDE itself has only seen the stand-in's rows.
- **Where the assistant's files go is a setting** (Matt, December 27, 2026: "make that configurable in the
  settings"): `AISettings.documentsPath` (`aiDocuments.path` in settings.json; "" is Downloads),
  `AppModel.documentsFolder` / `documentsPlace()`, the block "Files the assistant makes" in `AICard`. Rules:
  the folder can't be the data folder, the AI Vault, or inside either (`MadeDocument.folderProblem`: the
  assistant never writes among the records and only ever reads the vault; a folder that HOLDS them is fine,
  a file goes to the top of the chosen folder); **a chosen folder that is not there is never made and never
  swapped for Downloads** (`MadeDocument.Place.problem` / `refusal`, asked again each time a file is made;
  only the default Downloads folder is made when missing); the words to the model and to the person name
  the folder through `MadeDocument.placeWords` (the tool's result has `folder`; `AssistantWords.system(…
  documentsIn:)`, `help(…documents:)`): a new sentence that says where a file is must not say "Downloads".
  A file an answer names is previewed only when it lies DIRECTLY in such a folder (`ChatBubble.mayPreview`):
  the folder can be the person's home. `AppModel.downloadsFolder` is the default (scratch in a development
  run and a test). CLAUDE never pressed Choose… or Show in Finder in that block; Matt built it and tried
  the setting and the numbering the same day: "works great... including the file number incrementer".
- **The assistant reads back only what it made itself, in the chat it is in** (Matt, December 27, 2026: "if
  I have an LLM create a file and need to have it make tweaks, it needs to be able to read the file"; he
  proposed read access to the whole folder behind a switch, was told that Downloads holds bank statements,
  and chose "only files it made"). `read_created_document` (hand-written like `create_document`; 50 tools
  now), offered when `AISettings.readsMadeFiles` is on (`aiDocuments.readBack`, on by default; the switch is
  in `AICard.madeFiles`) and the chat hands its list over (`aiTools(…made:)`; AI Assist hands none). Rules:
  the list is `MadeDocument.madeFiles(in:)`, read from the chat's own `create_document` records that say
  `"created": true`, never from an answer's words, and the files made during the answer are added as they
  are made; **never widen it to the folder** (a new chat reads nothing; another file in the folder is
  refused by name); `MadeDocument.readBackProblem` refuses, whatever a record says, a file that is gone, a
  link in its place, anything inside the data folder, a private name, and a kind the assistant does not
  make; what comes back is what the file was MADE FROM (`source(of:)`: the Markdown, or the rows one JSON
  list per line) while the file is still as made (`isAsMade`: the size the record gives and not written to
  since), else its words as it is now (the person worked on it); it is paged like the other text tools; it
  makes no web address known (`run` leaves it out, like `create_document`); a change is always a NEW file
  through `create_document`, nothing is ever edited in place. The model's earlier tool calls are not sent
  with a later question, only the chat's words: that is why the tool is needed at all, and why the chat's
  record keeps a call's arguments whole. Not pressed: the switch. Never tried with a real model.
- **A made file's name counts on from the highest number there** (Matt, same day: "always increment from the
  highest number", his example: file.txt and file 20.txt make file 21.txt): `MadeDocument.nextNumber`. Per
  kind of file; capitals don't count; only a number of up to three digits is a copy's number (a year at the
  end of a title is part of the name). "Invoice 12" there makes a new "Invoice" into "Invoice 13": he was
  told, it is the price of counting from the highest. Never go back to "the first free number".
- **A refusal the model will pass on is worded so that `claimsAction` does not take it for a claim**
  ("The file could not be made", not "No file was made"); the check also lets "no file was made" and its
  like pass now. A new refusal: run its words through `claimsAction` in a test.
- **Charts inside a workbook were talked over and set aside** (Matt, December 27, 2026: "cool to do in
  theory… may cause more frustration then it is worth", "we can table it"). Why: a chart the app writes
  would be the file's least dependable part (Excel is fussy about it, Google Sheets and Numbers convert
  it their own way, the preview window may not show it), while the table already has clean headings and
  real numbers, so a chart is a few clicks in whichever tool he opens it with; he asked the assistant for
  the steps in Excel and they were fine. Don't propose it again; if he asks, it is bars, a line and a pie,
  one chart from the sheet's own table, and he tries the file in Google Sheets before it is called done.
- **A file the chat shows is looked at in the app's own preview window** (`FilePreviews`, FilePreview.swift;
  Matt, December 27, 2026: he wanted **Show in Finder** in the preview itself, "at the top by the other
  buttons"). The Mac's own Quick Look window (`.quickLookPreview`, still used by the other pages) takes no
  button from an app, so the chat's preview is a window with the app's bar and a `QLPreviewView` under it:
  one at a time, the next file where the last was left. `MBM_SNAP` draws that file area EMPTY (the Mac draws
  it from outside the app): look at it with a capture of the screen (Docs/Development.md). If he asks for
  the button on the other pages' previews, they call `FilePreviews.show` instead of `.quickLookPreview`.
  Matt tried it in his own build the same day: going to the file's folder from the preview "works great".
- **The assistant never changes a record.** The nine `propose_…` tools only add a `ProposedAction` to a list;
  `ChatState.apply` asks (`Confirm.ask`) and then calls `ResourceStore.apply`, which goes through the page's own
  function. A new kind of change gets a `propose_` tool and a case in `apply`, never a tool that writes.
- **The key is only in the Keychain** (`AIKey`): never in settings.json (`AppSettings.json` drops a
  `provider.apiKey` it finds), never in a message, a log or an error. A development run (MBM_HOME) keeps it in
  `$MBM_HOME/ai_key`; a test keeps it in memory. It is read when first needed, not at launch, because the Mac
  may ask the person to allow it (it does after every new build of an app that is signed ad hoc).
- **Never talk to a real AI service, a real website or the real Keychain from a test or a development run.**
  `AIService` and `WebReader` take a `transport`; tests and `AppModel.aiTransport` put a stand-in there.
  `scratch/ai/stand_in_service.py` is the stand-in for looking at the window (Docs/Development.md).
- **The internet tools can't reach this Mac or the home network** (`WebReader.isInternal`, checked for every
  redirect too), and **an address with a "?" part is only opened when the model did not make it up**
  (`AssistantTools.mayRead`: it has to come from the question, the records, a search result or a page already
  read). That second rule is there because a page the assistant reads can say "open evil.example/?ein=…".
  What the web tools return is marked as text to read, not to obey, in the instructions and in each result.
- **A file link in an answer is opened only inside the resource's AI Vault and only for a kind of file that is
  read or looked at**; any other file is shown in the Finder, never opened (an answer could name a script).
- **Tool descriptions are generated** (`AssistantToolsData.swift`, from `scratch/registry/ai_tools.json` by
  `make_ai_tools.py`); what a tool does is in `AssistantTools.swift`. Money goes out as `…_dollars`; a thing
  with a place says so in `location` (`internal_path`, `app_link`).
- **Places in the app are `mbm-nav:` links** (`AssistantLink`), the web version's own scheme, so its
  instructions carry over: `mbm-nav:/ledger`, `…/business-info?resource=company` (errand `section|company`),
  `…/documents?focus=12` (errand `focus|12`, which Notes, Documents, Images, Contacts and Meeting Minutes
  follow). Search results use the same `focus|` errand.
- **The panel lies over the page** (an overlay on the right, `Glass` with `solid`), it does not squeeze it:
  pages are laid out for 1100 points with the menu open and would break if narrowed by 420.
- **The assistant is beside a page or in a window of its own** (Matt, December 26, 2026, in place of the sheet
  over the window). Beside: one chat per main window (`WindowSession.chat`), about the resource that window has
  open. Own window: one for the whole app (`AssistantDesk` on the model, the `Window` scene "assistant"), about
  the resource chosen in its bar. `AssistantPanel` knows neither: it is handed an `AssistantHost` (close, go).
  A link from the own window goes through `AppModel.show`, which finds a main window (`register`).
- **A chat is about one resource**: `WindowSession.endChat` empties it when another resource comes in front,
  and `AssistantDesk.choose` when its window is pointed at another.
  `help`, and the "Applied: …" line, are shown only (`ChatState.local`): never sent or saved.
- **Answers are not streamed** (the web version streamed the last one): the chat shows what is being looked at
  and then the whole answer. If Matt asks for words trickling in, that is `AIService.chat` with `stream: true`.
- **The Markdown reader has a `rich` mode for answers only** (numbered lists, tables, `mbm-nav:` and `file:`
  links). Notes are read without it, as the web version drew them.
- **The vault's folder for a resource follows a rename** (`DataStore.renameResource`), and `AI_Vault` can't be
  a resource's name.

## The import script (phase 8): rules that exist for a reason

- **The old folder is only read.** The database is copied to a temporary folder and read there (the live one is
  in WAL mode: opening it in place would write beside it). The new folder must be empty or missing; it can't be
  inside the old one. The script refuses while the web version answers on its port.
- **Records come from the database, not from the web version's mirror files**: the mirror drops `created_at`,
  `updated_at`, `sort_order` and `slug`, which the Mac app keeps; and note tags, document and picture tags, the
  Ledger and chat messages were never mirrored. The table list in the script is the web version's
  `MIRROR_SPECS` plus those.
- **Every count is compared and an unknown table is reported** (exit 3), so nothing is dropped in silence.
- **The key is never written into the new folder**; the script may put it in the Keychain (it asks; `--no-key`
  and a run without a terminal skip it). Tests always pass `--no-key`.
- **It needs only bash 3.2 and /usr/bin/sqlite3** (JSON is written by sqlite's own functions): his wife's Mac
  may have no Python and no developer tools. Don't add a dependency.
- It was rehearsed once against Matt's real folder as a read-only source, into the scratchpad (deleted after):
  every count matched, and the result was read by `testAnImportedFolderReadsEverywhere`.

## Get from bank: rules that exist for a reason

- **The app never handles bank credentials.** It does not ask for, read, store or type a user name or password,
  and it never scripts a bank's pages. The person signs in on the bank's own site (in `BankSession`'s web view
  or their own browser) and clicks the bank's own download; the app only catches the file. Matt asked for an app
  that signs in and fetches by itself (December 25, 2026); that was turned down on purpose: per-bank scraping
  breaks, two-step sign-in stops it, banks lock accounts over scripted sign-ins, and a stored bank password is
  the worst thing this app could hold. Don't add it.
- **The bank window keeps nothing** (`WKWebsiteDataStore.nonPersistent()`), and the app's own copy of a
  downloaded statement is deleted once read. A file in the person's Downloads folder is theirs and is left alone.
- **A statement is always compared before it is added** (`Statement.compared`): first by the bank's own number
  for a line (`bank_ref`), then by its own words on the same day (`bank_description`), then same amount within
  four days; one transaction per line. Nothing is added without the sheet.
- **An imported transaction keeps the bank's words beside the person's name for it** (Matt, December 25, 2026:
  a "friendly name" that must not make the next import see it as new). `counterparty` is the name shown and
  free to change; `bank_description` is never edited. `Ledger.wording` drops digits and case so a bank's
  changing reference numbers don't hide that the words are the same; the last name and category given to
  those words are offered for the next line with them.
- **The bank is set in Settings** (`BanksCard`), not on the Ledger, and **there is one bank per resource**
  (Matt, December 25, 2026: "no reason to have the ledger support multiple bank accounts"): `ResourceStore.bank()`
  / `setBank` / `removeBank`; banks.json stays a list with one entry. Don't build account-per-transaction.
- **The bank's window closes itself once a statement is down** (his ask); a file that is not a statement leaves
  it open with a line saying why.
- **The Ledger is its own book** (Matt: invoices, payments and bills are "different sub-apps; this is strictly
  the main ledger"): the review lets any ledger-only transaction be deleted, and says which invoice or bill
  wrote it only as information. Don't add blocks to the Ledger on behalf of the other pages.
- **Every statement goes through the review and ends in a report** (Matt, December 25, 2026: "force you to
  review", "a final report"): `StatementSheet` (New / Already in the Ledger / Only in the Ledger, a date range),
  then `ResourceStore.applyStatement`, then `ImportReportSheet`. Deleting from "Only in the Ledger" is a tick per
  transaction, off to begin with, so that nothing is deleted without him choosing it.
- Tried only on a stand-in page on this Mac (a `file://` "bank" with a link to a .csv). Not tried: any real
  bank, a bank that opens its download in a new window or builds the file in the page, two-step sign-in,
  passkeys in the web view, "Use My Browser Instead" and the Downloads permission question, dropping a file
  onto the Ledger, a real .qfx from a bank (the reader is tested on a hand-made one), typing a name in the
  review, the date range, Save the Report. Pressed and seen working on a local file (`MBM_STATEMENT`): the
  Only in the Ledger tab, a delete tick, the final button (2 added, 1 deleted, checked in the file), the report.

## Info and the directory pages (phase 5): rules that exist for a reason

- **The Info page's sections are data, not code.** `InfoRegistry` (parsed from the generated
  `InfoRegistryData.swift`) says which sections a kind of resource has, their fields and their files; `InfoPage`,
  `InfoFormSheet` and `ResourceStore.saveInfoRow` handle every one alike. Never write a view or a save function for
  one section; a section that needs more (properties: value history) gets it as an addition in the detail sheet.
- **A money field's key in the file has no `_cents` and holds dollars**; that goes for any column ending in
  `_cents`, so the mileage rate typed as 72.5 (cents a mile) is kept as 0.725 (`InfoField.inHundredths`).
- **A saved row keeps the keys the form doesn't show** (`filled` starts from the row that is there).
- **A row refused by a check takes no number** (checked before `newID`).
- **Features can turn off a whole group of the Info page** by the group's own key (`bigroup:Business
  Information`), not its name for that kind of resource.
- **Bookmarks are one tree in one file**; every change reads it, changes it and writes it whole, and `tidy`
  renumbers each level's order. A folder can't be moved into itself.
- **A login's secret is kept exactly as typed** (no trimming) and is never part of what Find looks through. When
  Search and the AI arrive (phases 6 and 7), logins stay out of both, as in the web version.
- **Deleting a login, or a bookmark folder with things in it, asks for the word "delete"** (the web version's
  type-to-confirm); other deletes here use the ordinary question.
- Brand assets (`BusinessInfo/brand_assets.json`, `Brand/`) had no page in the web version either; nothing reads them.

## Phase 5, not pressed in a test run

Typing in any box (so: adding or changing an Info entry, a contact, a catalog item, a bookmark or a login end to
end), the right-click menus, Find boxes, drags onto folders, photo and file choosers, Quick Look of a logo or
résumé, opening a web address, Copy of a secret, the typed "delete" confirmations, the Features switches for
Info groups, a property's value history. Pressed and seen working: choosing a section of the Info page, Add on
Owners & members (the form for that section), a contact row (sheet filled in), a login's pencil (sheet, secret
covered), a bookmark's down arrow (order checked in the file).

## Phase 4, not pressed in a test run

Typing in any box (so: adding an invoice, a bill, a payment, a template or a budget line end to end, and the
Find boxes), the right-click menus (Mark as Sent / Draft / Void / Scheduled, Save the PDF, Make a Copy), Quick
Look of an invoice PDF and of a file, every file chooser and save panel (receipts, attachments, Import
statement, Export CSV, Save PDF, the 1099 CSV), Print, the menus' lists (year, period, kind, category), the
All / Open / Paid switch, delete of an invoice or bill, Copy from last year. After the rework also pressed and
seen working: a category on Reports (the Ledger opened on that category's transactions). Pressed and seen
working: the Ledger's pencil (sheet filled in), an invoice's pencil (sheet filled in, lines and totals right),
New invoice (next number offered), an invoice's Payments (sheet), Recurring (sheet; Resume on a paused
template changed the file), Mark paid on an invoice and on a bill (state, `ledger_txn_id` and the new ledger
transaction checked in the files), a budget line's trash can (file checked). The two PDFs were made by the tests
and looked at as pictures.

## Phase 3, not pressed in a test run

Typing anywhere (a note's words, a list item, the filter boxes, every sheet's boxes), the buttons that show only
under the mouse (a list item's arrows and trash, a folder's three buttons), dragging (a document or picture onto
a folder, files onto a page), the file choosers, Quick Look, saving a PDF or CSV. Pressed and seen working:
choosing a note, Preview / Edit, ticking a list item, choosing a document folder, the document Edit sheet,
choosing a meeting, Read / Edit.

## Not checked by hand yet (Claude can only press the mouse, not move it or use the keyboard)

A card lighting up under the mouse and its right-click menu, typing the name in the delete sheet, the menu
handle, the resource switcher's list, the colour wells in Settings (in the app's own pictures they show a heavy
edge that may only be an effect of how the picture is drawn), dragging the window by its background, the folder
and picture choosers, a real move to the Trash, installing to /Applications.

Matt runs `./INSTALL_APP.sh` himself; Claude builds and tests only.

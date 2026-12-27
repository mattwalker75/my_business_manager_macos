# Moving from the web version

The Mac app does not read the web version's folder. Its data is brought over once, with a script, into a new data
folder. Do this once on each Mac that has a web version (yours and your wife's are separate: each has its own).

## Before you start

- Stop the web version if it is running (`./BUSINESS.sh --stop` in its folder). The script refuses to run while
  it is still answering, so that nothing typed there in the meantime is missed.
- Decide where the new data folder should live, for example `~/My_Business_Data`. It must not exist yet, or
  must be empty. Put it somewhere you back up.

## Run it

In Terminal, from this folder:

```
./IMPORT_FROM_WEB_VERSION.sh ~/Desktop/my_business_manager ~/My_Business_Data
```

The first path is the web version's own folder (the one that holds `config.json`); the second is the new data
folder. The script prints a report as it goes and saves the same report as `IMPORT_REPORT.txt` in the new folder.

Then open My Business Manager and choose the new folder as your data folder (the first screen asks; later it is
in Settings › Data folder › Change…).

## What it does, and does not do

- **The old folder is only read.** Nothing in it is changed, moved or deleted, and its database is looked at
  through a private copy. Keep the old folder until you have looked through the Mac app.
- **Every resource comes over** with all its records and all its files: notes, documents, pictures, receipts,
  attachments, logos, meeting minutes, the Ledger, invoices and bills, the budget, the whole Info page, contacts,
  the catalog, bookmarks, logins, calendar events, what you had marked complete, and your chats with the
  assistant. The records are read from the old database (the true copy), not from the files the web version
  wrote beside it.
- **Every count is checked**: for each file it writes, the script compares the number of entries with the
  number in the old database, and it names any table of the old database it does not know. A line starting
  with `!!` in the report is something to look at; with none, everything arrived.
- **The look and the settings come over**: light or dark, the colours, the picture behind the window, how far
  ahead reminders look, and the assistant's settings (on or off, the service's address, the model, the internet
  switch).
- **The AI Vault.** If it was inside the old folder it is copied into the new data folder (`AI_Vault`). If you
  kept it somewhere else (for example on the Desktop), it stays where it is and the Mac app is pointed at it.
- **The AI key is never written into the new folder.** The script asks whether to put it into this Mac's
  Keychain, where the Mac app keeps it; say no (or run with `--no-key`) and paste it into Settings › AI
  assistant › Key instead. If the script put it there, the Mac asks the first time the app uses it whether the
  app may read it: choose **Always Allow**.
- **Numbers are never given twice.** The web version's record of the highest number it ever gave in each
  list comes over too (`next_ids.json` in each resource), so a new entry in the Mac app never takes the number
  of something that was deleted in the web version.
- **A resource that was archived** in the web version comes over as an ordinary one (the Mac app has no
  archive), and the report says how many there were.
- **Not brought over, on purpose**: the sign-in (the Mac app has none), the web address and network settings,
  and the index for search by meaning (build it again in Settings, under the resource's own settings). The
  report names each of the web version's own housekeeping tables it left behind. One of them held show / hide
  choices for single sections of the Info page: the web version itself had stopped using it (it went by the
  choices for whole groups and pages, which do come over), so nothing you could see there is lost.
- **Every count is compared**, the chat messages too: a table or a chat that came up short is listed under
  "to look at", and the script ends with status 3.

## If something is wrong

Nothing is lost by trying again: delete the new folder (the old one is untouched) and run the script again.
The script stops with a plain sentence when it can't go on: the old folder is not a web-version folder, the
new folder already holds something, the web version is still running, or the old copy keeps its records in
MySQL (this script reads the SQLite kind, which is what `mbm.db` is).

If it stops part of the way through (a file that can't be copied, a full disk), it says **"Stopped before the
end"** and that the new folder is not complete. The Mac app will not open such a folder as a data folder: the
list of resources is the last thing the script writes, so a half-finished folder can never be mistaken for a
finished one. Delete it, cure what went wrong, and run the script again.

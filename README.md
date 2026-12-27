# My Business Manager

A Mac app for the paperwork side of a small business, a project or a household: notes, documents, the books,
invoices and bills, contacts, and the records you need at hand (owners, banking, insurance, licenses, renewals).

**Everything is kept as plain folders and files in one data folder you choose.** There is no database, no account
and no cloud: you can always open your records in the Finder, and backing up is copying one folder.

## What it is for

- **Keeping the books of a small business** without an accounting system: a ledger with receipts, statements
  brought in from your bank's own download, invoices and bills, a budget, and reports for tax time.
- **Keeping the company's records in one place**: who owns it, its licenses and insurance, what renews when,
  meeting minutes with motions and votes, contracts and other documents.
- **Never missing a date**: every due date from every page shows on one calendar and on the Dashboard.
- **The same for a project or a household**, each in a workspace of its own.

## What is in it

| | |
|---|---|
| **Workspace** | Notes with a real editor · Meeting Minutes (with PDF) · Documents · Images · Lists |
| **Finances** | Ledger · Invoices · Bills · Budget · Reports · Forecast · Check-up (closing a month or a year) · Tax Tools |
| **Records** | The Info page (company, owners, banking, insurance, licenses…) · Products / Services · Contacts · Bookmarks · Logins & Secrets |
| **Tools** | Calendar and reminders · Search · History (earlier versions, recently deleted) · Backup and restore |
| **Optional** | An AI assistant that answers from your records, prepares changes for you to approve, and writes documents for you: PDF, text, Excel or CSV |

Every page has a **?** button at its top right with help for that page alone.

## How it works

- You choose a **data folder**. Each business, project or personal workspace (a "resource") is a folder inside it.
- What you enter is written to ordinary files at once: text, tables and the files you add. Nothing is hidden.
- **The app asks before it saves or deletes**, and what you delete goes to the Mac's Trash.
- **Your bank's password is never asked for or stored**: you download a statement from your bank and the app reads it.
- **Logins & Secrets are never searched and never shown to the AI assistant.** The assistant's key is kept in the
  Mac's Keychain, and the assistant is off until you switch it on.

## Install

You need a Mac with macOS 14 or newer and Xcode (or its command-line tools: `xcode-select --install`).

```
./INSTALL_APP.sh
```

That checks the tools, runs the tests, builds the app and puts **My Business Manager** in `/Applications`
(`./INSTALL_APP.sh --help` lists the options). The first time the app opens it asks where to keep your data.

Coming from the earlier web version? Bring your data over once; the old folder is only read:

```
./IMPORT_FROM_WEB_VERSION.sh ~/Desktop/my_business_manager ~/My_Business_Data
```

## Documentation

For using the app:

- [Docs/User_Guide.md](Docs/User_Guide.md): finding your way around: the window, shortcuts, Settings.
- [Docs/Pages.md](Docs/Pages.md): every page, one by one (the same help the **?** button shows).
- [Docs/Money.md](Docs/Money.md): how the Ledger, bank statements, invoices, bills, the budget and reports fit together.
- [Docs/Assistant.md](Docs/Assistant.md): the AI assistant: setting it up, what it can and cannot do.
- [Docs/Data_and_Safety.md](Docs/Data_and_Safety.md): where your data is, backups, and what is kept private.
- [Docs/Import.md](Docs/Import.md): moving from the web version, step by step.

For working on the app:

- [Docs/Format.md](Docs/Format.md): what is in the data folder, file by file.
- [Docs/Development.md](Docs/Development.md): how the code is laid out, building, testing, and the development hooks.
- [CHANGELOG.md](CHANGELOG.md): what each version added.

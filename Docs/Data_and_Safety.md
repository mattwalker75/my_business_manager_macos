# Your data: where it is, how to back it up, what is kept private

## One folder holds everything

Everything you enter is kept in the **data folder** you chose, as ordinary folders and files. **There is no
database and no copy anywhere else**, so:

- you can always look at your records in the Finder, even without the app;
- backing up is copying that one folder (Time Machine, an external drive, a synced folder);
- if that folder is lost and you have no backup, the records are lost.

```
My data folder/
  settings.json            how the app looks and behaves, for every resource
  resources.json           the list of resources
  images/                  the picture behind the window
  AI_Vault/                files you put there for the assistant to read (one folder per resource)
  Acme_LLC/                one folder per resource: notes, documents, the ledger, and so on
  Household/
```

[Format.md](Format.md) describes every file. Settings › Data folder shows where the folder is.

**To move your data**, quit the app, move the folder in the Finder, open the app and choose the folder where it
is now. If the app can't find the folder it remembered, it says so and waits; it never starts an empty one in
its place.

## Backups

On the **Backup** page of a resource:

- **Save a Backup…**: the whole resource as one .zip file.
- **Save Everything…**: every resource in the data folder.
- **Save the Package…**: one year's figures and receipts for an accountant.
- **Choose a Backup…**: brings a backup back **as a new resource**. It never replaces one you have.

A backup is only as fresh as the day you made it. Keep one somewhere other than this Mac.

**Backups by themselves** (Settings): switch them on, choose a folder (another disk, or one a cloud service
keeps a copy of), how often (every day, week or month) and how many to keep. The app then saves the whole data
folder there when one is due, looked at when it opens, every hour and when the day changes. While a backup
runs every window says so, and quitting asks first. Older backups than the ones kept go to the Trash, and only
the app's own (named exactly like the data folder, with the day: a backup you rename to keep it is left
alone). The folder can't be inside the data folder. If two Macs back up into one shared folder, give each
its own folder there: two data folders with the same name would write over and trim each other's backups.

**A password on backups** (optional; Settings, under Backups by themselves; the switch is saved the moment
it is flipped, apart from the page's other settings): with it on, Save a Backup, Save
Everything and the scheduled backups are sealed files (`.mbmbackup`) that only the password opens, which is
right for a backup kept in the cloud or on a disk that leaves the house. The password is kept in the Mac's
Keychain so that scheduled backups can run. **Without the password a sealed backup can't be opened by
anyone, the app included: write it down and keep it somewhere that is not this Mac.** Restore takes a sealed
backup as it is (it uses the saved password, or asks). **Open a Sealed Backup…** on the Backup page turns one
into a plain .zip, which is how a whole data folder's backup is put back. With the switch on and no password
saved, no backup is made, and the app says so, rather than saving one open by mistake.

**Export Everything…** (Backup page) is not a backup but the way out: one .zip with, for each resource, every
list as a spreadsheet (`Tables/*.csv`) and every file as it is (`Files/`), and a READ ME. Any program reads
it. Logins & Secrets, and the tax numbers kept for 1099 forms, are left out unless you switch them in.

## Nothing is deleted for good

Whatever you delete goes to the **Mac's Trash**, where it stays until you empty it. Deleting a resource moves
its whole folder there, after you type its name.

The **History** page is a second net. **Recently deleted** keeps what you delete for 30 days and puts it back
on its page with one click, with whatever went with it. **Earlier versions** keeps how a note or a record was
before each change (the last 50 of each, for 90 days) and makes it so again. This history is kept
with the records, in a `History` folder inside each resource's own folder: so it is in the resource's backup
and in a backup of the whole data folder, a resource restored from a backup has it, and it goes wherever
the data folder goes. It makes a backup a little larger. It is still no replacement for a backup: it is in
the same place as what it protects. A deleted file over 25 MB is not copied there (look in the Trash).

## What is kept private, and how

| What | Where it is kept | Who can read it |
|---|---|---|
| Your records | Plain files in the data folder | Anyone who can use your Mac account |
| **Logins & Secrets** | A plain text file in the resource's folder, readable only by your Mac account | Anyone who can use your Mac account. Never searched, never shown to the assistant |
| **Tax numbers for 1099 forms** (yours and your payees') | A plain text file in the resource's folder, readable only by your Mac account | Anyone who can use your Mac account. Never searched, never shown to the assistant, never in the History |
| The AI service's key | The Mac's Keychain | Only the app, with your Mac's permission |
| The password for backups | The Mac's Keychain | Only the app, with your Mac's permission |
| Your bank's user name and password | **Nowhere.** The app never asks for them | — |

Two things follow from this. **Turn on FileVault** (System Settings › Privacy & Security) so the disk is
encrypted when the Mac is off, and **lock your Mac** when you leave it: the app has no sign-in of its own. And
remember that a backup .zip contains your logins as plain text too, so keep backups somewhere safe, or put a
password on them.

## What the app sends anywhere

Nothing, unless you switch on the AI assistant; then only what [Assistant.md](Assistant.md) describes, and only
to the service you named. The bank window shows your bank's own website and keeps nothing from it afterwards.

## Two people, two Macs

The app has no accounts and no sharing. Two people each keep their own data folder on their own Mac. Don't put
one data folder in a shared or synced place and open it on two Macs at once: the app does not expect a file to
change under it.

# The data folder

Everything the app knows is in one folder, the **data folder**. There is no database. The app reads these files
when it opens and writes a file whole when something in it is saved.

The names follow the web version (`my_business_manager`), so its data can be brought over one for one.

```
<data folder>/
├── README.txt        a guide for someone who opens the folder in the Finder
├── resources.json    the list of resources
├── settings.json     the app's settings
├── images/           pictures shown behind the window
└── <Resource_Name>/  one folder per resource
```

This page describes what phase 1 writes. Each later phase adds the files of its pages here.

## resources.json

A list, one entry per resource, with the keys the web version's `businesses` table had:

```json
[
  {
    "business_id": 1,
    "name": "Acme Test LLC",
    "slug": "acme-test-llc",
    "dir_name": "Acme_Test_LLC",
    "type": "business",
    "created_at": "2026-12-25 21:30:00",
    "archived_at": null
  }
]
```

- `type` is `business`, `project` or `personal`.
- `dir_name` is the resource's folder: the name with spaces as underscores. Renaming the resource renames the
  folder to match, so nothing kept inside a resource's folder may spell out the folder's own name.
- `created_at` is world time (UTC), written `YYYY-MM-DD HH:MM:SS`.
- `archived_at`: the Mac app never sets it. A resource that has it (a data folder from elsewhere) is listed
  apart on Choose a resource, with **Bring Back**.
- A key the app does not use is kept, and so is a whole entry it can't read (no number, no name, or no plain
  folder name): its resource is not shown, the page says there is such a line, and the line stays as it is.
- Every file is strict JSON: the same key twice in one entry, a whole number beyond 64 bits, or a number
  written `1.`, `.5`, `+1` or `007` is refused with its line, never read "as well as possible" and written
  back changed.
- A file named `.<name>.tmp-<number>-<number>` is a save that was cut off (a crash, a power cut) before it
  became the file; the file itself is as it was before that save. The app clears those older than a day when
  it opens the data folder, and never puts them in a backup.
- `archived_at`, when set, hides the resource from the app without touching its folder.
- A new resource gets the highest `business_id` in the list plus one.

## settings.json

The same shape as the matching parts of the web version's `config.json`:

```json
{
  "dataFormat": 1,
  "appearance": {
    "theme": "light",
    "accentColor": "#0A5BD3",
    "app": {
      "backgroundColor": "",
      "backgroundImage": "app-Business_Management.png",
      "surfaceOpacity": 0.68
    }
  },
  "notifications": {
    "leadDays": 30
  }
}
```

- `theme`: `light`, `dark` or `system` (match the Mac).
- `accentColor` and `backgroundColor`: `#RRGGBB`; an empty `backgroundColor` means the app's own.
- `backgroundImage`: a file name inside `images/`, or `null` for no picture.
- `surfaceOpacity`: 0 to 1, how solid the panels are.
- `appearance.textScale`: 0.8 to 1.5, the text size (1 when it is not there).
- `leadDays`: 0 to 3650.
- Keys the app doesn't know are kept when it saves the file.

The assistant's settings are three more blocks in the same file, again in the web version's shape:

```json
"ai": {
  "enabled": false,
  "provider": { "baseUrl": "https://api.openai.com/v1", "model": "gpt-4o-mini", "embeddingsModel": "text-embedding-3-small" },
  "chatLayout": "drawer"
},
"aiVault": { "path": "" },
"aiDocuments": { "path": "", "readBack": true },
"aiWeb": { "enabled": false, "provider": "duckduckgo" }
```

- `chatLayout`: `drawer` (beside the page) or `window` (a window of its own; the web version's `dialog` is read as that).
- `aiVault.path`: a full path, or empty for the folder `AI_Vault` inside the data folder.
- `aiDocuments.path` (the Mac app's own): the folder the files the assistant makes are put in, a full path,
  or empty for the Mac's Downloads folder. It can't be the data folder, the AI Vault, or a folder inside
  either; a folder that is not there is never made, and nothing is written elsewhere instead.
- `aiDocuments.readBack`: whether the assistant may read back a file it made earlier in the same chat (on
  unless switched off). Which files a chat made is read from the chat's own file: each `create_document`
  call kept there with `"created": true` and the file's path.
- **The AI key is not kept here.** It is in the Mac's Keychain (a generic password, service
  `My Business Manager`, account `AI key`). The web version's `provider.apiKey` is never written: a file that
  has one loses it the next time the app saves settings.

## AI_Vault

The assistant's own reading folder (unless Settings name another place): `AI_Vault/<the resource's folder name>/`
with whatever you put there. The app only reads it; it makes a resource's folder in it when the vault is first
looked at, and renames that folder when the resource is renamed.

## A resource's folder

Made with the resource: `BusinessInfo` (with `Logos`, `Brand`, `Resumes`), `Bookmarks`, `Documents`, `Notes`,
`Invoices`, `Bills`, `Mileage`, `Reports`, `Financials`, `Products_Services`, `Contacts`, `Meeting_Minutes`,
`Lists`, `Images`, and a `README.txt` that says what goes where. Only the Mac's user can open the folder (mode 700).

### feature_visibility.json

The pages turned off for this resource in Settings › Features, sorted by key. A page with no line is on.

```json
[
  {
    "feature_key": "notes",
    "enabled": false
  }
]
```

`feature_key` is the page's key (`notes`, `meeting-minutes`, `documents`, `images`, `lists`, `ledger`, `invoices`,
`bills`, `budget`, `reports`, `business-info`, `products-services`, `contacts`, `bookmarks`, `logins`, `calendar`,
`search`, `backup`). The file is private to the Mac's user (mode 600). If it can't be read, the app leaves it alone.

### Table files, and next_ids.json

Most of what a resource holds is kept in "table" files: a JSON list with one entry per thing, with the keys the web
version's files had plus what only its database knew (order, dates, tags). Dates of saving are world time,
`YYYY-MM-DD HH:MM:SS`. A path in an entry is always inside the resource's folder (`Notes/2026/12/x.md`) and never
spells out the folder's own name, so renaming the resource changes nothing inside.

`next_ids.json`, at the top of the resource's folder, holds the highest number ever given in each table, so a
number is never used twice even after its entry is deleted:

```json
{ "notes": 9, "lists": 3, "list_items": 8, "documents": 5 }
```

### Notes

- `Notes/<year>/<month>/<name>.md`: the note's words, plain Markdown. The file stays in the month it was made
  in and keeps its first name. One line is one paragraph: `#` to `####` headings, `- ` bullets and `1. `
  numbered items (three spaces deeper per level; a note written by hand with two spaces a level is read level for level and written back with three), `> ` quotes, `---` a line across, a block of code between
  two lines of three backticks (a word after the opening ones, as in ` ```swift `, is kept); inside a line `` `code` ``, `**bold**`, `*italic*`, `***both***`,
  `<u>underlined</u>` and `[words](https://…)` (a title after the address, `[words](https://… "title")`, is kept); an address written out (`https://…`) is a link to itself. A character that would be read as a mark but is meant as itself has a backslash
  before it (`2 \* 3`, `\# not a heading`). The app's editor never shows these marks; it writes them.
- `Notes/notes.json`: one entry per note: `note_id`, `title`, `slug`, `year`, `month`, `file_path`, `byte_size`,
  `tags` (a list), `created_at`, `updated_at`.

### Lists

- `Lists/lists.json`: `list_id`, `title`, `sort_order`, `created_at`, `updated_at`.
- `Lists/list_items.json`: `item_id`, `list_id`, `parent_id` (the item it sits under, or null), `text`, `is_done`,
  `sort_order`, `created_at`, `updated_at`.

### Documents

- `Documents/<Category>/<file>`: the files themselves, under their own names.
- `Documents/documents.json`: `document_id`, `category`, `title`, `notes`, `original_filename`, `stored_filename`,
  `file_path`, `mime_type`, `byte_size`, `folder_id`, `tags` (a list), `created_at`, `updated_at`. Changing a
  document's category does not move its file.
- `Documents/folders.json`: the page's own folders: `folder_id`, `parent_id`, `name`, `notes`, `sort_order`,
  `created_at`, `updated_at`.
- `Documents/categories.json`: `category_id`, `name`, `enabled`, `sort_order`, `is_default`. Written with the
  app's fourteen categories the first time it is needed.

### Images

- `Images/<image_id>/<file>`: each picture in a folder of its own, with a small copy `.thumb.jpg` beside it (made
  when first shown; it can be deleted and is made again).
- `Images/images.json`: `image_id`, `folder_id`, `title`, `notes`, `original_filename`, `file_path`, `mime_type`,
  `byte_size`, `tags` (a list), `created_at`, `updated_at`.
- `Images/folders.json`: as for Documents.

### Meeting minutes

- `Meeting_Minutes/YY_MM_DD[_subtitle][_2].json`: one file per meeting, holding all of it, exactly as the web
  version wrote it: `minutesId`, `subtitle`, `meetingDate`, `location`, `startTime`, `adjournTime`,
  `quorumPresent`, `attendees`, `attendeeDetails`, `guests`, `notesMd`, `votes`, `actionItems`, `nextMeeting`,
  `recordedBy`, `folderId`, `filePath`, `createdAt`, `updatedAt`. The files are the list. The file is renamed when
  the day or the subtitle changes.
- `Meeting_Minutes/folders.json`: as for Documents.

### Ledger

- `Financials/transactions.json`: the list of every transaction, all years: `txn_id`, `txn_date`, `txn_year`,
  `txn_type` (`Income`, `Expense` or `Capital Contribution`), `category`, `counterparty`, `amount` (dollars; plus is
  money in, minus is money out), `notes`, `receipts_dir`, `bank_description` and `bank_ref` (for one that came
  from a statement: the bank's own words and its own number for it; `counterparty` is then your name for it),
  `created_at`, `updated_at`. This file is the list; it gives
  each transaction the number that invoices, bills and payments point at.
- `Financials/<year>/transactions.csv`: written from the list each time that year changes, exactly as the web
  version wrote it (`date,year,type,category,counterparty,amount,notes,receipts_dir`, the latest first), for a
  spreadsheet or an accountant. Changing it by hand changes nothing in the app.
- `Financials/<year>/receipts/<MM>/<DD>/<Counterparty>_<NNNN>/`: one folder per transaction for its receipts
  (`receipts_dir` is the part from `receipts/` on).
- `Financials/categories.json`: the transaction categories, as for Documents.
- `Financials/banks.json`: the bank statements come from (a list with one entry; a Ledger stands for one account): `bank_id`, `name`, `website_url`, `last_import_at`,
  `created_at`. No user name, password or session is ever kept, here or anywhere.

### Invoices and bills

- `Invoices/invoices.json`: `invoice_id`, `invoice_number`, `customer_id`, `customer_name` (may be several lines),
  `issue_date`, `due_date`, `status` (`draft`, `sent`, `paid`, `overdue`, `void`), `subtotal`, `tax`, `total`
  (dollars), `notes`, `pdf_path`, `ledger_txn_id` (the transaction Mark paid wrote; null otherwise), `paid_at`,
  `category` (the Ledger category its Income lines get; not in the web version's files), `created_at`, `updated_at`.
- `Invoices/invoice_line_items.json`: `item_id`, `invoice_id`, `sort_order`, `description`, `quantity`,
  `unit_price`, `total`.
- `Invoices/invoice_payments.json`: `payment_id`, `invoice_id`, `payment_date`, `amount`, `method`, `notes`,
  `ledger_txn_id` (its Income transaction), `created_at`.
- `Invoices/<invoice_id>/attachments/` and `Invoices/<invoice_id>/payments/<payment_id>/`: the files kept with
  an invoice and with one of its payments.
- `Bills/bills.json`: `bill_id`, `vendor_id`, `vendor_name`, `bill_number`, `received_date`, `due_date`, `status`
  (`unpaid`, `scheduled`, `paid`, `void`), `amount`, `notes`, `ledger_txn_id`, `paid_at`, `category` (as for an invoice),
  `created_at`, `updated_at`.
  `Bills/<bill_id>/attachments/` holds its files.
- `Invoices/recurring_invoices.json`: `recurring_invoice_id`, `customer_name`, `number_prefix`, `amount`, `tax`,
  `notes`, `frequency` (`weekly`, `monthly`, `quarterly`, `yearly`), `interval_count`, `next_run_date`,
  `anchor_day` (the day of the month it aims at, so the 31st comes back after a short month), `active` (true or
  false), `last_generated_at`, `category` (handed to what it makes), `created_at`, `updated_at`. `Bills/recurring_bills.json` is the same with
  `recurring_bill_id`, `vendor_name`, `bill_number_prefix` and no `tax`.

### Budget and reports

- `Financials/budget.json`: every year's budget lines: `budget_entry_id`, `year`, `type_key` (`Income` or
  `Expense`), `category` (null for the whole kind), `planned` (dollars), `notes`.
- `Financials/report_settings.json`: `{ "tax_rate_percent": 25 }`, the rate the tax estimate uses.
- Reports are never stored: they are worked out from `Financials/transactions.json` each time, with the mileage
  log of the Info page (`BusinessInfo/mileage.json`: `trip_date`, `miles`, `deductible_rate` in dollars a mile)
  for the tax estimate. An invoice's PDF takes the sender from `BusinessInfo/company.json` (`legal_name`, `dba`,
  `ein`, `website_url`), `addresses.json`, `phones.json` and `emails.json` when they are there.

### The Info page

- `BusinessInfo/<section>.json`: one file per section, with the web version's names: `company.json` and
  `registered_agent.json` hold one record each (an object; the web version wrote `null` for an empty one); every
  other one is a list (`owners.json`, `phones.json`, `emails.json`, `addresses.json`, `domains.json`,
  `banking_accounts.json`, `credit_cards.json`, `loans.json`, `insurance.json`, `licenses.json`, `mileage.json`,
  `properties.json` … 41 in all). A row has its own number (`owner_id`, `license_id` …) and one key per field.
  Money is in dollars under the field's name without `_cents` (`premium`, `current_value`; the mileage rate is
  `deductible_rate` in dollars a mile); yes/no fields are `true` / `false`; dates are `YYYY-MM-DD`. Keys the app
  doesn't show are kept when a row is saved. Which sections a kind of resource has, and their fields, come from
  `InfoRegistryData.swift`, generated from the web version's registry.
- `BusinessInfo/property_values.json`: `value_id`, `property_id`, `as_of_date`, `value`, `notes`; a property's
  `current_value` is always its latest entry.
- `BusinessInfo/logos.json` with files in `BusinessInfo/Logos/<logo_id>/`: `logo_id`, `file_path`,
  `original_filename`, `mime_type`, `label`, `is_primary`, `created_at`. `BusinessInfo/resumes.json` with
  `BusinessInfo/Resumes/<resume_id>/` is the same without `is_primary`.

### Contacts, Products / Services, Bookmarks, Logins

- `Contacts/contacts.json`: `contact_id`, `folder_id`, `category_id`, `name`, `business_name`, `phone`, `address`,
  `email`, `social_url`, `website_url`, `notes`, `image_filename` (the photo, in `Contacts/<contact_id>/`),
  `folder_name`, `category_name`, `created_at`, `updated_at`. `Contacts/folders.json` and
  `Contacts/categories.json` are as for Documents.
- `Products_Services/products_services.json`: `item_id`, `kind` (`product` or `service`), `name`, `sku`, `price`,
  `description`, `product_url`, `status` (`active`, `draft`, `discontinued`), `created_date`, `notes`,
  `created_at`, `updated_at`. Files are in `Products_Services/<item_id>/attachments/`.
- `Bookmarks/bookmarks.json`: the tree itself, as the web version wrote it: each node has `id`, `parentId`, `kind`
  (`folder` or `entry`), `title`, `url`, `notes`, `sortOrder`, `children`. A file may also be flat (every node at
  the top with an empty `children`, each naming its folder in `parentId`): the import script writes it that
  way, and the app puts the tree together when it reads the file and writes it as a tree from then on.
- `login_data.json` (at the top of the resource's folder): `login_id`, `description`, `url`, `secret` (plain
  text, kept exactly as typed), `folder_id`, `folder_name`, `created_at`, `updated_at`. `login_folders.json` is as
  for Documents. Both are readable only by the Mac account (mode 0600), like every table file.

### The assistant

- `AI/conversations.json`: the chats: `conversation_id`, `title`, `created_at`, `updated_at`.
- `AI/conversations/<conversation_id>.json`: what was said in one chat, in order: `role` (`user` or
  `assistant`), `content`, `tool_calls` (for an answer: each lookup's `name`, `args` and the start of its
  `result`), `created_at`. The web version kept these only in its database.
- `AI/embeddings.json`: the index for search by meaning, when one was built: `model`, `built_at`, and `pieces`
  (`kind`, `ref`, `title`, `content`, and `vector`: the numbers as 32-bit floats, base64). It can be deleted;
  the assistant then uses ordinary search.

### Calendar, reminders, backups

- `Calendar/calendar_events.json`: your own events: `event_id`, `title`, `event_date`, `event_time` (`HH:MM` or
  null), `notes`, `created_at`, `updated_at`.
- `Notifications/completions.json`: what was marked complete: `source_kind`, `source_id`, `due_date`,
  `completed_at`. A reminder itself is never stored: it is read from where its date is kept. Completing a
  one-time compliance event also writes `completed_at` (the day, `YYYY-MM-DD`) on its row in `BusinessInfo/compliance_calendar.json`.
- A backup is a .zip holding `MANIFEST.json` (`app`, `app_version`, `format`, `kind`: `resource_backup`,
  `made_at`, `resource`: `name`, `type`, `dir_name`, `file_count`, `bytes`) and `files/<dir_name>/`, the resource's folder as it was.

## File names

A file you add keeps its name; only spaces become underscores (`My Logo.png` becomes `My_Logo.png`). If the name
is taken in that folder, `_1`, `_2` and so on is added before the last ending.

## A folder made by the import script

`IMPORT_FROM_WEB_VERSION.sh` (Docs/Import.md) writes the same files from the web version's database, with these
differences that the app is built to read: every row keeps the web version's `created_at`, `updated_at` and
`sort_order`; money columns are dollars under the name without `_cents` (a whole number when there are no
cents); yes/no columns are `true` / `false`; rows may carry keys the Mac app does not use (`folder_name`,
`owner_name`, `content`…), which are kept; each resource gets a `next_ids.json` holding the highest number the
web version ever gave in each list, under the name the Mac app counts it by (so a number is never given twice;
a folder imported before December 26, 2026 has none until the app first adds something, and a new number is
then one more than the highest in the file); `resources.json` is written last, so an unfinished import is not
a data folder; `IMPORT_REPORT.txt` at the top is the script's report and is not read by the app.

### Added in version 1.1.0

- `Financials/transactions.json`: a transaction may have `splits`: a list of `category`, `amount` (with the
  transaction's sign), `notes`; they add up to its `amount`, and it then has no `category` of its own.
- `Financials/bank_rules.json`: `rule_id`, `contains`, `name`, `category`, `created_at`.
- `Financials/books.json`: one object: `locked_through` (a day), `locked_at`, `opening_balance`. Not there:
  the books are open and the balance is 0. There but unreadable: every change to the Ledger is refused
  until it is put right (it used to be taken for "not locked").
- `Financials/reconciliations.json`: `reconciliation_id`, `statement_date`, `closing_balance`, `reconciled_at`.
- `Financials/ledger_changes.json`: the history: `change_id`, `at`, `what` (added, changed, deleted, imported,
  locked, unlocked, reconciled, undone), `summary`, `before`, `txn_id`.
- `Financials/categories.json`: a category may have `tax_line`. `Financials/report_settings.json` also holds
  `tax_form` (`schedule_c`, `form_1065`, `form_1120s`), `worksheet` (by year: `status`, `other_income`,
  `last_year_tax`, `self_employment`) and `tax_lines_unlisted` (the tax line of a category that is on
  transactions but no longer in categories.json, by its name).
- `Financials/estimated_tax_payments.json`: `payment_id`, `tax_year`, `paid_on`, `amount`, `notes`.
- `Invoices/invoices.json`: `status` may be `estimate`; `estimate_number` on an invoice that began as one.
  `Invoices/invoice_payments.json`: `is_credit` true for a credit note (no `ledger_txn_id`).
- `BusinessInfo/mileage.json`: `destination`. `BusinessInfo/saved_trips.json`: `saved_trip_id`, `name`,
  `destination`, `purpose`, `miles`.
- `Documents/documents.json`: `keep_until` (a day, `forever`, or null).
- `Note_Templates/<name>.md`: your own note templates. A note's link to a record is an ordinary Markdown
  link whose address starts `mbm-nav:` (`mbm-nav:/contacts?focus=7`, `mbm-nav:/ledger?go=find%7CDockside`).
  Where the page does not open a thing by its number, the address also says which record it is
  (`mbm-nav:/invoices?id=invoice-12`, `…?resource=vendors&id=info-vendors-3`); a link without `id=` (made
  before 1.2.1) names the first record at that address.
- `AI/assistant_access.json`: `hidden`, the pages the assistant may not look at. `AI/assistant_log.json`:
  `log_id`, `at`, `what` (asked, applied, dismissed), `words`, `tools`, `proposed`, `unbacked`.
- `settings.json`: `backup` (`enabled`, `every`: daily / weekly / monthly, `folder`, `keep`), and under
  `notifications`: `mac`, `calendarFile`.

### Added in the second set of 1.1.0

- `tax_figures.json` (top of the data folder): `mileage_rates`, a list of `from`, `to` (days) and
  `cents_per_mile`: the IRS's rate for a time the app does not have yet. One for every resource.
- `Financials/1099_details.json` (private, like Logins): `payer` and `payees` (by the payee's name in small
  letters), each with `name_type` (B or I), `tin_type`, `tin`, `business_name`, `business_name_2`,
  `first_name`, `middle_name`, `last_name`, `address_1`, `address_2`, `city`, `state`, `zip`, `phone`.
- `Financials/checkup.json`: `checks` (each check's key: true or false), `receipt_from`, `steps` (`id`,
  `title`, `when`: month / year / both) with `next_step`, `periods` (by "2026-11" or "2026": `ticked`,
  `closed_at`), `paperwork` (by tax year: `ticked`, `own` with `id`, `title`, `due`, and `next_own`).
- `Financials/report_settings.json` also holds `forecast` (`other_in`, `other_out`, a month), `home_office`
  (by year: `office_sq_ft`, `home_sq_ft`, `months`, `rent`, `mortgage_interest`, `property_tax`, `insurance`,
  `utilities`, `repairs`, `other`) and `sales_tax` (`every`: monthly / quarterly / yearly, `category`,
  `filed` by period).
- `BusinessInfo/assets.json`: an asset may have `depreciation_method` (`first_year`, `macrs_5`,
  `straight_7`, `none`…), `business_use_percent` and `disposed_on`.
- `BusinessInfo/company.json` of a business: `duns` (the DUNS number). The EIN is still under `ein`.
- `History/` in a resource's folder: `index.jsonl`, one line of JSON for each earlier version or deleted
  thing (`id`, `kind`: changed / deleted, `at`, `path` (the file inside the resource), `row_key`, `row_id`,
  `title`, `row` (a list's entry as it was), `blob`, `bytes`, `group`), and `blobs/<id>` for a whole file as it
  was. It is what the History page shows; nothing else reads it, and it can be deleted (the page's Clear
  History… does that).
- `Financials/1099_details.json` also holds `templates` (by year: the column names of the IRS's template the
  person chose). `Financials/checkup.json` also holds `paperwork_reminders` (false when the dates are not to
  show as reminders).
- `settings.json`: `backup.protect` (a password on backups). The password itself is in the Keychain.
- A backup with a password is a `.mbmbackup` file: the .zip sealed with AES-256-GCM. Its layout is written
  at the top of `Sources/MyBusinessManagerCore/BackupLock.swift`.

## What is not in the data folder

`~/Library/Application Support/My Business Manager/app.json` holds what belongs to this Mac only: where the data
folder is, and whether the menu is open. Beside it, since 1.1.0: `Words read in scans/` (the text the Mac read
in scanned PDFs and photographs, one file each, read again when the file changes) and
`Calendar/My Business Manager due dates.ics` (the calendar file, when it is switched on). Both can be deleted;
the app makes them again.

Also in `app.json`, since the second set of 1.1.0: `inboxFolder`, the folder pictures arrive in. (The
history of changes is not here: it is in each resource's own folder, see above.)

The AI key and the password for backups are in the Mac's Keychain, not in any file.

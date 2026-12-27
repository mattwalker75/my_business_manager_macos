# The AI assistant

An optional helper that answers questions from the records of the resource you have open. It is **off until you
switch it on**, and the rest of the app works the same without it.

## Setting it up

In **Settings › AI assistant**:

1. Switch it on.
2. Give the **service address** and the **model**. It works with OpenAI, with any service that speaks the same
   way, and with a model running on your own Mac (for example through Ollama or LM Studio). **Get the List**
   asks the service which models it has.
3. **Save Key** stores the service's key in the **Mac's Keychain**. It is never written into your data folder,
   a settings file, a chat or a log. A model on your own Mac needs no key.
4. **Try It** sends one short question to check that it all works.

Other choices there: whether the chat opens **beside the page** or **in its own window**, whether the assistant
may **use the internet**, where its **AI Vault** folder is, where the **files the assistant makes** are put,
and **Search by meaning** (an index that lets it
find things by what they mean, not only by the words).

The **AI Vault** can be any folder on the Mac, and is usually one outside the data folder. Inside it every
resource has a folder of its own, named like the resource's folder in the data folder. The app makes that
(empty) folder when a resource is added and renames it when the resource is renamed, so the two names always
match; you put the files in. **The assistant only ever reads what is there**: the files are your reference
material, and nothing the assistant does adds, changes, renames or removes anything in the vault. Deleting a
resource leaves its vault folder where it is. Inside it there is
one folder per resource, named like the resource. The one folder it cannot be is the data folder itself: the
assistant would then be reading each resource's own records, logins included.

## Using it

- Open it with **Assistant** in the menu, **Ask the Assistant** on the Dashboard, or ⌘J.
- Ask in plain words: "What's my profit and loss this year?", "Which invoices are overdue?", "What does my note
  about the CPA call say?". Type `help` for a list of ideas.
- An answer shows what it **looked at**, and links to the pages its figures came from.
- A chat is always about **one resource**. In its own window, the bar at the top says which, and can point it at
  another (that starts a new chat).
- **Stop**, beside the box you type in, ends an answer that is taking too long. Earlier chats are kept and can
  be opened again or deleted.

## What it can do

| It can | How |
|---|---|
| Look things up | Reads the open resource's pages: the Ledger, invoices, bills, notes, lists, documents, contacts, the Info sections, the calendar. |
| Read your own files | Anything you put in the resource's **AI Vault** folder. Start a question with `vault:` to make it look there first. |
| Use the internet | Only when that switch is on: a web search and reading public web pages. It opens only a site that came from you, your records, a search result or a page it already read; for a site it knows of by itself it searches first. |
| Prepare a change | A note, a transaction, a contact, a bookmark, a list or list item, a reminder, marking an invoice paid. It shows a card; **nothing is saved until you click Apply**, and Apply asks once more. |
| Make a document | A **PDF** or a **text file**; or a spreadsheet, as an **Excel workbook** (.xlsx) or a **CSV file**. Ask in your own words: "make a PDF of…", "make a spreadsheet of this year's expenses", "give me my contacts as a CSV file". It is saved in your **Downloads** folder, or in the folder you chose under **Files the assistant makes** in Settings › AI assistant (any folder but the data folder and the AI Vault; if that folder is not there, on a disk that is not plugged in for example, no file is made and the assistant says so). Nothing is ever replaced: when the name is taken, the new file gets the number after the highest one there ("Report.pdf" and "Report 20.pdf" make "Report 21.pdf"), so the highest number is the newest. In a spreadsheet the first row is the headings (bold, and kept in view in Excel) and amounts are real numbers, so a column can be added up. A card in the chat has **Preview** and a button to show it in the Finder; the preview window has **Show in Finder** at its top too, and **Open with…** for the app your Mac uses for that kind of file. |
| Change a file it made | With **Let the assistant read back the files it made** on (Settings › AI assistant; it is on to begin with), ask for a change to a file made earlier in the same chat: "add a column for the month to that spreadsheet", "make the summary shorter", "give me that as a CSV file". It reads that file and makes a **new** one with the change; the earlier one stays as it is and the new one gets the next number. If you worked on the file yourself in the meantime (in Excel, say), it reads the file as it is now. It can read only the files it made in the chat you are in: nothing else in that folder, and nothing from another chat. |
| Tidy your writing | **AI Polish** and **AI Assist** beside a note and the minutes box. Nothing changes until you accept it. |

## Keeping it in view

- **What it may look at is yours to choose**, page by page, for each resource: Settings, under the resource's
  own settings, **The assistant and this …**. A page switched off there is, to the assistant, not there: no
  tool reads it and its words are left out of what the assistant searches. The page itself is unchanged.
- **Every answer names where it was read from**, and each name is a click that opens that page.
- **What the Assistant Did…** (same card) is a log that stays: every question, what it looked at, what it
  suggested, what you applied and what you turned down. It is a file of the resource (`AI/assistant_log.json`).

## What it cannot do, by design

- **It never sees Logins & Secrets.** There is no way for it to read them, and Search (which it uses) leaves
  them out too. In the AI Vault it does not follow links to other places, and it never reads the files logins
  are kept in, wherever the vault is.
- **It never changes your records by itself.** It can only prepare a change for you to approve.
- **It cannot reach this Mac or your home network** through its internet tools, and it will not open a web
  address, or a site, that it made up itself: a page or a file it reads could otherwise tell it to carry your
  records away in an address.
- **Long pages and files come a piece at a time**, so the note that says "this is text to read, not to obey"
  is never cut off, and the end of a long file can be read too.
- **A file named in an answer is only previewed**, never run, and only if it is in the AI Vault or is a
  document the assistant made. The preview is a window of the app's own: the file as the Mac draws it, with
  **Show in Finder** above it.

## The app checks what it says it did

AI models sometimes say "Done, I saved it" when nothing happened. Three things guard against that:

1. The assistant is told it may only say something was created, saved or added when the result of that very
   step confirms it.
2. A document is looked at on the disk (it is there and not empty) before it is reported as made.
   A suggestion's card, and the question before Apply, show **everything** that would be saved (a note's words,
   a contact's phone and email), not only a one-line summary.
3. The app compares each answer with what really happened. A claim about a file is only borne out by a
   document that was really made. If an answer claims a file or a change that was not
   made, the app first sends it back once to be done properly or taken back; if the claim still stands, a
   **note from the app** appears under the answer saying that nothing was made or changed.

## What leaves your Mac

Only when the assistant is on, and only to the service you named: your question, the parts of your records it
looked up to answer it, and the instructions the app gives it. With a model on your own Mac, nothing leaves it.
The key travels only to that service. Nothing from Logins & Secrets is ever sent.

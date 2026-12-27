#!/bin/bash
# Brings everything over from the web version of My Business Manager into a new data folder for the Mac app.
# Run it once on each Mac that has a web version:
#
#   ./IMPORT_FROM_WEB_VERSION.sh "<the my_business_manager folder>" "<the new data folder>"
#
# for example
#
#   ./IMPORT_FROM_WEB_VERSION.sh ~/Desktop/my_business_manager ~/My_Business_Data
#
# The old folder is only ever READ: nothing in it is changed, moved or deleted, and its database is looked at
# through a copy. The new folder must not exist yet, or must be empty. Needs nothing but what every Mac has
# (bash and sqlite3).
#
# What comes over: every resource with all its records (read from the old database, which is the true copy) and
# all its files (notes, documents, pictures, receipts, attachments), the look, the reminder and AI settings, and
# the chats with the assistant. What does not: the sign-in (the Mac app has none), the web address settings, and
# the index for "search by meaning" (build it again in Settings). The AI key is never written into the new
# folder; the script offers to put it into this Mac's Keychain, where the Mac app keeps it.
#
#   --no-key    don't offer to move the AI key (it can be pasted into the app's Settings instead)

set -euo pipefail
export LC_ALL=C

SQLITE=/usr/bin/sqlite3
ASK_KEY=1
ARGS=()
for a in "$@"; do
  case "$a" in
    --no-key) ASK_KEY=0 ;;
    -h|--help) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) ARGS+=("$a") ;;
  esac
done

say()  { printf '%s\n' "$*"; }
SAID=0
stop() { printf '\nStopped: %s\nNothing was changed in the old folder.\n' "$*" >&2; SAID=1; exit 1; }

[ "${#ARGS[@]}" -eq 2 ] || { say "Usage: $0 \"<the my_business_manager folder>\" \"<the new data folder>\""; say "       $0 --help   for more"; exit 2; }
[ -x "$SQLITE" ] || stop "this Mac has no $SQLITE."
"$SQLITE" :memory: "select json_object('a', 1), json_group_array(1)" >/dev/null 2>&1 || stop "this Mac's sqlite3 is too old to write JSON."

# ---------- the two folders

[ -d "${ARGS[0]}" ] || stop "\"${ARGS[0]}\" is not a folder."
SRC=$(cd "${ARGS[0]}" && pwd -P)
[ -f "$SRC/config.json" ] || stop "\"$SRC\" has no config.json, so it is not a my_business_manager folder. Give the folder itself, the one that holds config.json."

DST_GIVEN=${ARGS[1]}
case "$DST_GIVEN" in "~"*) DST_GIVEN="$HOME${DST_GIVEN#"~"}" ;; esac
DST_PARENT=$(dirname "$DST_GIVEN")
[ -d "$DST_PARENT" ] || stop "the folder \"$DST_PARENT\" is not there, so \"$(basename "$DST_GIVEN")\" can't be made in it."
DST="$(cd "$DST_PARENT" && pwd -P)/$(basename "$DST_GIVEN")"
if [ -e "$DST" ]; then
  [ -d "$DST" ] || stop "\"$DST\" is a file, not a folder."
  [ -z "$(ls -A "$DST" 2>/dev/null)" ] || stop "\"$DST\" already has things in it. Give a folder that is empty or not there yet: this script never writes into a folder that holds anything."
fi
case "$DST/" in "$SRC"/*) stop "the new data folder can't be inside the old folder." ;; esac
case "$SRC/" in "$DST"/*) stop "the old folder can't be inside the new data folder." ;; esac
case "$SRC$DST" in *"'"*) stop "a folder with an apostrophe (') in its path can't be used. Rename it or choose another place." ;; esac

# ---------- reading the old settings (config.json), with sqlite3's own JSON reader

cfg() { "$SQLITE" :memory: "select coalesce(json_extract(readfile('$SRC/config.json'), '$1'), '')" 2>/dev/null; }
"$SQLITE" :memory: "select json_valid(readfile('$SRC/config.json'))" 2>/dev/null | grep -q '^1$' || stop "config.json in the old folder can't be read as JSON."

inside_old() {   # a path from config.json, made whole (the web version read them from the folder of config.json)
  case "$1" in
    /*) printf '%s' "$1" ;;
    "~"*) printf '%s' "$HOME${1#"~"}" ;;
    ./*) printf '%s' "$SRC/${1#./}" ;;
    *) printf '%s' "$SRC/$1" ;;
  esac
}

ENGINE=$(cfg '$.database.engine'); [ -n "$ENGINE" ] || ENGINE=sqlite
[ "$ENGINE" = "sqlite" ] || stop "the old copy keeps its records in a \"$ENGINE\" database. This script reads the SQLite kind only."
DBFILE=$(cfg '$.database.sqlite.filename'); [ -n "$DBFILE" ] || DBFILE=./mbm.db
OLD_DB=$(inside_old "$DBFILE")
[ -f "$OLD_DB" ] || stop "the old database is not at \"$OLD_DB\"."
STOREPATH=$(cfg '$.dataStore.path'); [ -n "$STOREPATH" ] || STOREPATH=./data_store
OLD_STORE=$(inside_old "$STOREPATH")
[ -d "$OLD_STORE" ] || stop "the old data_store folder is not at \"$OLD_STORE\"."
case "$OLD_STORE$OLD_DB" in *"'"*) stop "a folder with an apostrophe (') in its path can't be used." ;; esac
OLD_STORE_REAL=$(cd "$OLD_STORE" && pwd -P)
case "$DST/" in "$OLD_STORE_REAL"/*) stop "the new data folder can't be inside the old data_store folder ($OLD_STORE_REAL)." ;; esac
case "$OLD_STORE_REAL/" in "$DST"/*) stop "the old data_store folder can't be inside the new data folder." ;; esac
OLD_DB_DIR=$(cd "$(dirname "$OLD_DB")" && pwd -P)
case "$OLD_DB_DIR/" in "$DST"/*) stop "the old database can't be inside the new data folder." ;; esac

PORT=$(cfg '$.port'); case "$PORT" in ''|*[!0-9]*) PORT=3030 ;; esac
if command -v lsof >/dev/null 2>&1 && lsof -nP -iTCP:"$PORT" -sTCP:LISTEN 2>/dev/null | grep -q node; then
  stop "the web version seems to be running (something answers on port $PORT). Stop it first (./BUSINESS.sh --stop in the old folder), then run this again, so that nothing typed there in the meantime is missed."
fi

# ---------- a private copy of the database to read from (the old one is never opened)

WORK=$(mktemp -d "${TMPDIR:-/tmp}/mbm-import.XXXXXX")
# However the script ends, its scratch copy goes; and if it ends early for a reason that had no sentence of its
# own (a file that could not be copied, a full disk), it still says so in plain words, with what to do.
STARTED=0; FINISHED=0
cleanup() {
  CODE=$?
  rm -rf "$WORK"
  if [ "$CODE" -ne 0 ] && [ "$FINISHED" = 0 ]; then
    if [ "$SAID" = 0 ]; then printf '\nStopped before the end (the line above says why).\nNothing was changed in the old folder.\n' >&2; fi
    if [ "$STARTED" = 1 ]; then
      printf 'The new folder is NOT complete, and the Mac app will not open it as a data folder:\n  %s\nDelete that folder, cure what went wrong, and run this again.\n' "$DST" >&2
    fi
  fi
}
trap cleanup EXIT
cp "$OLD_DB" "$WORK/old.db"
if [ -f "$OLD_DB-wal" ]; then cp "$OLD_DB-wal" "$WORK/old.db-wal"; fi
if [ -f "$OLD_DB-shm" ]; then cp "$OLD_DB-shm" "$WORK/old.db-shm"; fi
DB="$WORK/old.db"
sql() { "$SQLITE" -batch -noheader "$DB" "$1"; }
sql "select count(*) from businesses" >/dev/null 2>&1 || stop "the old database can't be read (it has no list of resources)."
has_table() { [ "$(sql "select count(*) from sqlite_master where type='table' and name='$1'")" = "1" ]; }
has_column() { [ "$(sql "select count(*) from pragma_table_info('$1') where name='$2'")" = "1" ]; }

PRETTY=0; if "$SQLITE" :memory: "select json_pretty('{}')" >/dev/null 2>&1; then PRETTY=1; fi

REPORT="$WORK/report.txt"; : > "$REPORT"
note() { printf '%s\n' "$*" | tee -a "$REPORT"; }
PROBLEMS=0
problem() { PROBLEMS=$((PROBLEMS + 1)); note "  !! $*"; }

# write_json <file> <a query giving one JSON text>: written beside, then moved into place; private to this Mac's user
write_json() {
  local file="$1" query="$2"
  mkdir -p "$(dirname "$file")"
  if [ "$PRETTY" = 1 ]; then query="select json_pretty(($query))"; else query="select ($query)"; fi
  sql "$query" > "$file.importing" || { rm -f "$file.importing"; stop "could not write $(basename "$file")."; }
  chmod 600 "$file.importing"
  mv -f "$file.importing" "$file"
}
# (a path inside SQL stands between apostrophes, so its own apostrophes are doubled: a resource can be O'Brien_LLC)
q() { printf '%s' "$1" | sed "s/'/''/g"; }
entries() { "$SQLITE" :memory: "select coalesce(json_array_length(readfile('$(q "$1")')), -1)" 2>/dev/null || echo -1; }

# The keys of a table's rows, as the Mac app reads them: money kept as cents becomes dollars under the name without
# "_cents"; yes/no columns become true/false; what only the web version's own machinery used is left out.
DROPPED="'business_id','content_hash','indexed_at','extracted_text_bytes','csv_row_hash','search_text'"
YESNO="'enabled','is_default','is_primary','is_board_member','w9_on_file','billable','active','is_done','tax_deductible'"
pairs() {   # pairs <table> [columns the caller writes itself, as 'a','b'] : 'key', value, 'key', value …
  sql "select group_concat(
         case
           when name like '%\_cents' escape '\' then
             '''' || substr(name, 1, length(name) - 6) || ''', case when t.\"' || name || '\" is null then null when typeof(t.\"' || name || '\") = ''integer'' and t.\"' || name || '\" % 100 = 0 then t.\"' || name || '\" / 100 else t.\"' || name || '\" / 100.0 end'
           when name in ($YESNO) then
             '''' || name || ''', json(case when t.\"' || name || '\" is null or t.\"' || name || '\" = 0 then ''false'' else ''true'' end)'
           else '''' || name || ''', t.\"' || name || '\"'
         end, ', ')
       from pragma_table_info('$1') where name not in ($DROPPED) and name not in (${2:-''})"
}
# list_of <table> <where> <order> [more pairs] [columns left to those pairs] : a query giving the JSON list of the table's rows
list_of() {
  local p; p=$(pairs "$1" "${5:-}")
  if [ -n "${4:-}" ]; then p="$p, $4"; fi
  printf "select json_group_array(json(o)) from (select json_object(%s) as o from \"%s\" t where %s order by %s)" "$p" "$1" "$2" "${3:-1}"
}

# ---------- the web version's tables and the file each one becomes (its own list, mirror-specs.ts)
# table | file inside the resource's folder | order | one record instead of a list | an extra key: name = query
TABLES='
business_company|BusinessInfo/company.json||single|
business_registered_agent|BusinessInfo/registered_agent.json||single|
business_owners|BusinessInfo/owners.json|name||
business_phones|BusinessInfo/phones.json|sort_order||
business_addresses|BusinessInfo/addresses.json|sort_order||
business_emails|BusinessInfo/emails.json|sort_order||
business_contacts|BusinessInfo/key_contacts.json|name||
business_banking_accounts|BusinessInfo/banking_accounts.json|institution||
business_credit_cards|BusinessInfo/credit_cards.json|card_name||
business_banking_contacts|BusinessInfo/banking_contacts.json|||'"'"'account_institution'"'"', (select institution from business_banking_accounts x where x.account_id = t.account_id)
business_capital_accounts|BusinessInfo/capital_accounts.json|||'"'"'owner_name'"'"', (select name from business_owners x where x.owner_id = t.owner_id)
business_insurance|BusinessInfo/insurance.json|carrier||
business_licenses|BusinessInfo/licenses.json|expires_date||
business_loans|BusinessInfo/loans.json|next_payment_date||
business_compliance_events|BusinessInfo/compliance_calendar.json|due_date||
business_vendors|BusinessInfo/vendors.json|name||
business_customers|BusinessInfo/customers.json|name||
business_recurring_expenses|BusinessInfo/recurring_expenses.json|next_due_date||
business_trademarks|BusinessInfo/trademarks.json|next_renewal_date||
business_domains|BusinessInfo/domains.json|expiry_date||
business_software_licenses|BusinessInfo/software_licenses.json|renewal_date||
business_assets|BusinessInfo/assets.json|purchase_date||
business_logos|BusinessInfo/logos.json|sort_order||
business_brand_assets|BusinessInfo/brand_assets.json|||
business_mileage|BusinessInfo/mileage.json|trip_date||
business_time_entries|BusinessInfo/time_entries.json|entry_date||
business_investments|BusinessInfo/investments.json|institution||
business_health|BusinessInfo/health.json|name||
business_vehicles|BusinessInfo/vehicles.json|make||
business_warranties|BusinessInfo/warranties.json|expiry_date||
business_contracts|BusinessInfo/contracts.json|end_date||
business_donations|BusinessInfo/donations.json|donation_date||
business_equipment_maintenance|BusinessInfo/equipment_maintenance.json|next_service_date||
business_home_maintenance|BusinessInfo/home_maintenance.json|next_service_date||
business_properties|BusinessInfo/properties.json|address||
business_property_values|BusinessInfo/property_values.json|as_of_date||
business_certifications|BusinessInfo/certifications.json|expiry_date||
business_pets|BusinessInfo/pets.json|name||
business_memberships|BusinessInfo/memberships.json|name||
business_travel_ids|BusinessInfo/travel_ids.json|expiry_date||
business_estate|BusinessInfo/estate.json|title||
business_job_history|BusinessInfo/job_history.json|start_date||
business_job_references|BusinessInfo/job_references.json|name||
business_social_links|BusinessInfo/social_links.json|platform||
business_resumes|BusinessInfo/resumes.json|sort_order||
business_milestones|BusinessInfo/milestones.json|target_date||
business_risks|BusinessInfo/risks.json|title||
project_lists|Lists/lists.json|sort_order||
project_list_items|Lists/list_items.json|sort_order||
calendar_events|Calendar/calendar_events.json|event_date||
resource_feature_visibility|feature_visibility.json|feature_key||
business_images|Images/images.json|title||'"'"'tags'"'"', json((select json_group_array(tag) from image_tags x where x.image_id = t.image_id)), '"'"'folder_name'"'"', (select name from image_folders x where x.folder_id = t.folder_id)
image_folders|Images/folders.json|name||
documents|Documents/documents.json|title||'"'"'tags'"'"', json((select json_group_array(tag) from document_tags x where x.document_id = t.document_id)), '"'"'folder_name'"'"', (select name from document_folders x where x.folder_id = t.folder_id)
document_folders|Documents/folders.json|name||
business_document_categories|Documents/categories.json|sort_order||
ledger_categories|Financials/categories.json|sort_order||
ledger_transactions|Financials/transactions.json|txn_id||
meeting_minutes_folders|Meeting_Minutes/folders.json|name||
invoices|Invoices/invoices.json|issue_date||
invoice_line_items|Invoices/invoice_line_items.json|sort_order||
invoice_payments|Invoices/invoice_payments.json|payment_date||
bills|Bills/bills.json|received_date||
recurring_invoices|Invoices/recurring_invoices.json|next_run_date||
recurring_bills|Bills/recurring_bills.json|next_run_date||
ai_conversations|AI/conversations.json|conversation_id||
budget_entries|Financials/budget.json|year, type_key||
business_products_services|Products_Services/products_services.json|name||
contacts|Contacts/contacts.json|name||'"'"'folder_name'"'"', (select name from contact_folders x where x.folder_id = t.folder_id), '"'"'category_name'"'"', (select name from contact_categories x where x.category_id = t.category_id)
contact_folders|Contacts/folders.json|name||
contact_categories|Contacts/categories.json|sort_order||
logins|login_data.json|description||'"'"'folder_name'"'"', (select name from login_folders x where x.folder_id = t.folder_id)
login_folders|login_folders.json|name||
notification_completions|Notifications/completions.json|source_kind, due_date||
'
# tables read in a way of their own, further down
OWN_WAY="notes bookmarks meeting_minutes ai_messages"
# tables that have no place in the Mac app (each is named in the report)
LEFT_BEHIND="users ai_embeddings sync_audit schema_version business_info_section_visibility ledger_types search_index_config"

# a column holding a JSON list, as a list (an empty one when it holds nothing that can be read)
arr() { printf "case when json_valid(%s) then json(%s) else json('[]') end" "$1" "$1"; }

# rows of a table that belong to one resource
mine() {   # mine <table> <resource number>
  if has_column "$1" business_id; then printf 't.business_id = %s' "$2"
  elif [ "$1" = invoice_line_items ]; then printf 't.invoice_id in (select invoice_id from invoices where business_id = %s)' "$2"
  elif [ "$1" = business_banking_contacts ]; then printf 't.account_id in (select account_id from business_banking_accounts where business_id = %s)' "$2"
  else printf '0'; fi
}

# ---------- go

note "My Business Manager: bringing the web version's data over"
note "From: $SRC"
note "To:   $DST"
note "On:   $(date '+%Y-%m-%d %H:%M')"
note ""

mkdir -p "$DST"
chmod 700 "$DST"

STARTED=1
# (the list of resources, resources.json, is written at the very END: it is what makes this folder a data folder
# for the Mac app, so a run that stops half way leaves a folder the app refuses, not one that looks finished)

# the pictures behind the window
if [ -d "$OLD_STORE/images" ]; then ditto "$OLD_STORE/images" "$DST/images"; else mkdir -p "$DST/images"; fi

# the AI Vault: one inside the old folder comes along; one kept somewhere else stays where it is and is pointed at
VAULT_SETTING=$(cfg '$.aiVault.path'); [ -n "$VAULT_SETTING" ] || VAULT_SETTING=./ai_vault
OLD_VAULT=$(inside_old "$VAULT_SETTING")
NEW_VAULT_PATH=""
case "$OLD_VAULT/" in
  "$SRC"/*)
    if [ -d "$OLD_VAULT" ] && [ -n "$(ls -A "$OLD_VAULT" 2>/dev/null)" ]; then
      ditto "$OLD_VAULT" "$DST/AI_Vault"
      chmod -R go-rwx "$DST/AI_Vault"
      note "AI Vault: copied into the new data folder (AI_Vault), $(find "$DST/AI_Vault" -type f | wc -l | tr -d ' ') files."
    else
      note "AI Vault: the old one was empty; the Mac app starts one in the new data folder (AI_Vault) when it is first used."
    fi ;;
  *)
    NEW_VAULT_PATH="$OLD_VAULT"
    note "AI Vault: stays where it is ($OLD_VAULT); the Mac app is pointed at it. Nothing was copied." ;;
esac
case "$NEW_VAULT_PATH" in *"'"*) NEW_VAULT_PATH=""; problem "the AI Vault's path has an apostrophe in it, so it was not carried over. Choose the folder again in the Mac app's Settings." ;; esac

# the settings (the look, reminders, the assistant). The AI key is NOT among them.
C="readfile('$SRC/config.json')"
write_json "$DST/settings.json" "select json_object(
  'dataFormat', 1,
  'appearance', json_object(
    'theme', case when json_extract($C, '\$.appearance.theme') in ('light', 'dark', 'system') then json_extract($C, '\$.appearance.theme') else 'light' end,
    'accentColor', coalesce(json_extract($C, '\$.appearance.accentColor'), '#0A5BD3'),
    'app', json_object(
      'backgroundColor', coalesce(json_extract($C, '\$.appearance.app.backgroundColor'), ''),
      'backgroundImage', json_extract($C, '\$.appearance.app.backgroundImage'),
      'surfaceOpacity', coalesce(json_extract($C, '\$.appearance.app.surfaceOpacity'), 0.68))),
  'notifications', json_object('leadDays', coalesce(json_extract($C, '\$.notifications.leadDays'), 30)),
  'ai', json_object(
    'enabled', json(case when json_extract($C, '\$.ai.enabled') then 'true' else 'false' end),
    'provider', json_object(
      'baseUrl', coalesce(json_extract($C, '\$.ai.provider.baseUrl'), 'https://api.openai.com/v1'),
      'model', coalesce(json_extract($C, '\$.ai.provider.model'), 'gpt-4o-mini'),
      'embeddingsModel', coalesce(json_extract($C, '\$.ai.provider.embeddingsModel'), 'text-embedding-3-small')),
    'chatLayout', case when json_extract($C, '\$.ai.chatLayout') = 'dialog' then 'dialog' else 'drawer' end),
  'aiVault', json_object('path', '$NEW_VAULT_PATH'),
  'aiWeb', json_object('enabled', json(case when json_extract($C, '\$.aiWeb.enabled') then 'true' else 'false' end), 'provider', 'duckduckgo'))"

# ---------- each resource

RESOURCES=$(sql "select business_id from businesses order by business_id")
[ -n "$RESOURCES" ] || note "The old copy has no resources. An empty data folder was made."
TOTAL_FILES=0
BROUGHT=""        # the numbers of the resources that really came over (only those are listed for the Mac app)

# The highest number the web version ever gave in each table, under the name the Mac app counts it by. The Mac
# app never gives a number twice; without this, a number whose entry was deleted in the web version could be
# given again, and something that still names the old entry (a paid invoice names its ledger line) would then
# point at the new one. Written into every resource as next_ids.json.
KEYMAP=""
while IFS='|' read -r TABLE FILE REST; do
  [ -n "$TABLE" ] || continue
  KEY=$TABLE
  case "$FILE" in
    BusinessInfo/logos.json|BusinessInfo/resumes.json) ;;
    BusinessInfo/property_values.json) KEY=property_values ;;
    BusinessInfo/*.json)
      B=${FILE#BusinessInfo/}; B=${B%.json}
      case "$B" in banking_accounts) B=banking ;; compliance_calendar) B=compliance ;; key_contacts) B=contacts ;; social_links) B=social_media ;; software_licenses) B=software ;; travel_ids) B=travel ;; esac
      KEY="info_$(printf '%s' "$B" | tr '_' '-')" ;;
  esac
  case "$TABLE" in project_lists) KEY=lists ;; project_list_items) KEY=list_items ;; business_images) KEY=images ;; business_products_services) KEY=products_services ;; business_document_categories) KEY=document_categories ;; esac
  KEYMAP="$KEYMAP('$KEY','$TABLE'),"
done <<TABLES_END
$TABLES
TABLES_END
KEYMAP="$KEYMAP('notes','notes'),('bookmarks','bookmarks'),('meeting_minutes','meeting_minutes')"
IDS_QUERY=""
if has_table sqlite_sequence; then
  IDS_QUERY="select json_group_object(k, seq) from (select m.column1 as k, max(s.seq) as seq from (values $KEYMAP) m join sqlite_sequence s on s.name = m.column2 group by m.column1 order by m.column1)"
fi
for ID in $RESOURCES; do
  NAME=$(sql "select name from businesses where business_id = $ID")
  DIR=$(sql "select dir_name from businesses where business_id = $ID")
  case "$DIR" in ''|.*|*/*|*\\*) problem "\"$NAME\" has a folder name that can't be used (\"$DIR\"), so it was left out. It is not in the Mac app's list either."; continue ;; esac
  BROUGHT="$BROUGHT$ID,"
  note "$NAME  ($(sql "select coalesce(type, 'business') from businesses where business_id = $ID"), folder $DIR)"
  TO="$DST/$DIR"

  # its files, as they are: notes, documents, pictures, receipts, attachments, the year's CSV files
  if [ -d "$OLD_STORE/$DIR" ]; then
    ditto "$OLD_STORE/$DIR" "$TO"
    rm -f "$TO/README.txt"                      # the web version's guide; the Mac app writes its own
    HAD=$(find "$OLD_STORE/$DIR" -type f ! -name README.txt ! -name .DS_Store | wc -l | tr -d ' ')
    NOW=$(find "$TO" -type f ! -name .DS_Store | wc -l | tr -d ' ')
    TOTAL_FILES=$((TOTAL_FILES + NOW))
    if [ "$NOW" -lt "$HAD" ]; then problem "$HAD files in the old folder, but only $NOW arrived."; else note "  files copied: $NOW"; fi
  else
    mkdir -p "$TO"
    note "  (it had no folder in the old data_store; only its records come over)"
  fi

  # its records, each table to its file
  printf '%s\n' "$TABLES" | while IFS='|' read -r TABLE FILE ORDER SINGLE EXTRA; do
    [ -n "$TABLE" ] || continue
    has_table "$TABLE" || continue
    WHERE=$(mine "$TABLE" "$ID")
    HAVE=$(sql "select count(*) from \"$TABLE\" t where $WHERE")
    if [ "$SINGLE" = single ]; then
      write_json "$TO/$FILE" "select coalesce((select json_object($(pairs "$TABLE")) from \"$TABLE\" t where $WHERE limit 1), 'null')"
      if [ "$HAVE" -gt 0 ]; then printf '  %-44s %s\n' "$FILE" "1 record" >> "$REPORT.rows"; fi
    else
      write_json "$TO/$FILE" "$(list_of "$TABLE" "$WHERE" "$ORDER" "$EXTRA")"
      WROTE=$(entries "$TO/$FILE")
      if [ "$WROTE" != "$HAVE" ]; then echo "$FILE: the database has $HAVE, the file got $WROTE" >> "$REPORT.bad"; fi
      if [ "$HAVE" -gt 0 ]; then printf '  %-44s %s\n' "$FILE" "$HAVE" >> "$REPORT.rows"; fi
    fi
  done

  # notes: the tags the database kept as one text with commas become a list
  if has_table notes; then
    write_json "$TO/Notes/notes.json" "$(list_of notes "t.business_id = $ID" "note_id" "'tags', case when t.tags is null or trim(t.tags) = '' then json('[]') when instr(t.tags, '\"') > 0 or instr(t.tags, char(92)) > 0 then json_array(t.tags) else json('[\"' || replace(t.tags, ',', '\",\"') || '\"]') end" "'tags'")"
    N=$(sql "select count(*) from notes where business_id = $ID")
    if [ "$(entries "$TO/Notes/notes.json")" != "$N" ]; then echo "Notes/notes.json: the database has $N, the file got $(entries "$TO/Notes/notes.json")" >> "$REPORT.bad"; fi
    if [ "$N" -gt 0 ]; then printf '  %-44s %s\n' "Notes/notes.json" "$N" >> "$REPORT.rows"; fi
    # every note's own file has to have come along
    sql "select file_path from notes where business_id = $ID and file_path is not null" | while IFS= read -r P; do
      if [ ! -f "$TO/$P" ]; then echo "the words of a note are missing: $P" >> "$REPORT.bad"; fi
    done
  fi

  # bookmarks: every folder and bookmark with the one it sits in (the Mac app puts the tree together)
  if has_table bookmarks; then
    write_json "$TO/Bookmarks/bookmarks.json" "select json_group_array(json(o)) from (select json_object('id', bookmark_id, 'parentId', parent_id, 'kind', kind, 'title', title, 'url', url, 'notes', notes, 'sortOrder', sort_order, 'children', json('[]')) as o from bookmarks where business_id = $ID order by sort_order, bookmark_id)"
    N=$(sql "select count(*) from bookmarks where business_id = $ID")
    if [ "$(entries "$TO/Bookmarks/bookmarks.json")" != "$N" ]; then echo "Bookmarks/bookmarks.json: the database has $N, the file got $(entries "$TO/Bookmarks/bookmarks.json")" >> "$REPORT.bad"; fi
    if [ "$N" -gt 0 ]; then printf '  %-44s %s\n' "Bookmarks/bookmarks.json" "$N" >> "$REPORT.rows"; fi
  fi

  # meeting minutes: one file per meeting, as the web version wrote them
  if has_table meeting_minutes; then
    # (the copies that came along with the files are made again from the database, so that a meeting deleted
    # in the web version does not come back from a file it left behind; this is in the NEW folder only)
    if [ -d "$TO/Meeting_Minutes" ]; then find "$TO/Meeting_Minutes" -maxdepth 1 -type f -name '*.json' ! -name folders.json -delete; fi
    for MID in $(sql "select minutes_id from meeting_minutes where business_id = $ID order by minutes_id"); do
      P=$(sql "select coalesce(file_path, '') from meeting_minutes where minutes_id = $MID")
      case "$P" in Meeting_Minutes/*.json) ;; *) P="Meeting_Minutes/minutes_$MID.json" ;; esac
      case "$P" in *..*|*"'"*) P="Meeting_Minutes/minutes_$MID.json" ;; esac
      write_json "$TO/$P" "select json_object('minutesId', minutes_id, 'subtitle', subtitle, 'meetingDate', meeting_date, 'location', location, 'startTime', start_time, 'adjournTime', adjourn_time,
        'quorumPresent', case when quorum_present is null then null else json(case when quorum_present = 0 then 'false' else 'true' end) end,
        'attendees', $(arr attendees_json), 'attendeeDetails', $(arr attendees_detail_json), 'guests', $(arr guests_json), 'notesMd', notes_md,
        'votes', $(arr votes_json), 'actionItems', $(arr action_items_json), 'nextMeeting', next_meeting, 'recordedBy', recorded_by, 'folderId', folder_id,
        'filePath', '$P', 'createdAt', created_at, 'updatedAt', updated_at) from meeting_minutes where minutes_id = $MID"
    done
    N=$(sql "select count(*) from meeting_minutes where business_id = $ID")
    GOT=$(find "$TO/Meeting_Minutes" -maxdepth 1 -type f -name '*.json' ! -name folders.json 2>/dev/null | wc -l | tr -d ' ')
    if [ "$GOT" != "$N" ]; then echo "Meeting minutes: the database has $N, $GOT files were written" >> "$REPORT.bad"; fi
    if [ "$N" -gt 0 ]; then printf '  %-44s %s\n' "Meeting_Minutes (one file each)" "$N" >> "$REPORT.rows"; fi
  fi

  # chats with the assistant: what was said in each (the web version kept this only in its database)
  if has_table ai_messages; then
    GOT=0
    for CID in $(sql "select conversation_id from ai_conversations where business_id = $ID order by conversation_id"); do
      write_json "$TO/AI/conversations/$CID.json" "select json_group_array(json(o)) from (select json_object('role', role, 'content', content, 'tool_calls', case when json_valid(tool_calls_json) then json(tool_calls_json) end, 'created_at', created_at) as o from ai_messages where conversation_id = $CID order by message_id)"
      # what was written is counted from the file itself, like every other table
      C=$(entries "$TO/AI/conversations/$CID.json"); if [ "$C" -gt 0 ]; then GOT=$((GOT + C)); fi
    done
    N=$(sql "select count(*) from ai_messages where conversation_id in (select conversation_id from ai_conversations where business_id = $ID)")
    if [ "$GOT" != "$N" ]; then echo "Chat messages: the database has $N, $GOT were written" >> "$REPORT.bad"; fi
    if [ "$N" -gt 0 ]; then printf '  %-44s %s\n' "AI/conversations (what was said)" "$N" >> "$REPORT.rows"; fi
  fi

  if [ -n "$IDS_QUERY" ]; then write_json "$TO/next_ids.json" "$IDS_QUERY"; fi

  # a kind of transaction the Mac app does not have (it has Income, Expense and Capital Contribution)
  if has_table ledger_transactions; then
    sql "select txn_type || ' (' || count(*) || ')' from ledger_transactions where business_id = $ID and txn_type not in ('Income', 'Expense', 'Capital Contribution') group by txn_type" | while IFS= read -r KIND; do
      echo "transactions of a kind the Mac app does not have: $KIND. They came over as they are: they count as money in or money out by their sign, and can be changed in the Ledger (keeping their kind, or given one of the three)." >> "$REPORT.bad"
    done
  fi

  if [ -f "$REPORT.rows" ]; then note "  records:"; cat "$REPORT.rows" | tee -a "$REPORT"; rm -f "$REPORT.rows"; else note "  records: none"; fi
  if [ -f "$REPORT.bad" ]; then while IFS= read -r B; do problem "$B"; done < "$REPORT.bad"; rm -f "$REPORT.bad"; fi

  # only this Mac's user may open it: it holds bank numbers, secrets and receipts in plain text
  chmod 700 "$TO"
  chmod -R go-rwx "$TO"
  note ""
done

# anything in the database this script does not know about is said, never dropped in silence
KNOWN=" $(printf '%s\n' "$TABLES" | cut -d'|' -f1 | tr '\n' ' ') $OWN_WAY $LEFT_BEHIND businesses document_tags image_tags sqlite_sequence "
for T in $(sql "select name from sqlite_master where type = 'table' and name not like 'search_index%' and name not like 'sqlite_%' order by name"); do
  case "$KNOWN" in
    *" $T "*) ;;
    *) N=$(sql "select count(*) from \"$T\""); if [ "$N" -gt 0 ]; then problem "the old database has a table this script does not know, \"$T\" ($N rows). It was NOT brought over."; fi ;;
  esac
done

# the list of resources, last (see above). The Mac app has no archive, so a resource archived in the web version
# comes over as an ordinary one and is said here, not hidden where it could never be found again.
ARCHIVED=$(sql "select count(*) from businesses where archived_at is not null and business_id in (${BROUGHT}0)")
write_json "$DST/resources.json" "select json_group_array(json(o)) from (select json_object('business_id', business_id, 'name', name, 'slug', slug, 'dir_name', dir_name, 'type', coalesce(type, 'business'), 'created_at', created_at, 'archived_at', null) as o from businesses where business_id in (${BROUGHT}0) order by business_id)"
if [ "$ARCHIVED" -gt 0 ]; then note "$ARCHIVED resource(s) were archived in the web version. The Mac app has no archive: they came over as ordinary resources."; note ""; fi

note "Not brought over, on purpose:"
note "  - the sign-in ($(has_table users && sql "select count(*) from users" || echo 0) user): the Mac app has no sign-in"
note "  - the web address and network settings: the Mac app is not a web site"
if has_table ai_embeddings && [ "$(sql "select count(*) from ai_embeddings")" -gt 0 ]; then note "  - the index for search by meaning: build it again in the Mac app (Settings, under the resource's own settings)"; fi
for T in $LEFT_BEHIND; do
  case "$T" in users|ai_embeddings|schema_version) continue ;; esac
  if [ "$T" = business_info_section_visibility ]; then
    # (only its setup script and its backup knew this table: nothing in the web version read it any more)
    if has_table "$T"; then N=$(sql "select count(*) from \"$T\""); if [ "$N" -gt 0 ]; then note "  - show / hide choices for single sections of the Info page ($N): an old table the web version itself no longer used. What it went by, and what came over, is the choice for whole groups and pages (Settings, Features). Nothing you could see there is lost."; fi; fi
    continue
  fi
  if has_table "$T"; then N=$(sql "select count(*) from \"$T\""); if [ "$N" -gt 0 ]; then note "  - the table \"$T\" ($N rows): the Mac app has no use for it"; fi; fi
done
note "  - the AI key: it is never written into the data folder (see below)"
note ""

# ---------- the AI key: into this Mac's Keychain, if wanted. It is never shown and never written to a file.
KEY=$(cfg '$.ai.provider.apiKey')
if [ -z "$KEY" ]; then
  note "AI key: the old copy had none."
elif [ "$ASK_KEY" = 0 ] || [ ! -t 0 ]; then
  note "AI key: not moved. Paste it into the Mac app: Settings, AI assistant, Key."
else
  case "$KEY" in
    *[!A-Za-z0-9._-]*) note "AI key: it has unusual characters, so it was not moved. Paste it into the Mac app: Settings, AI assistant, Key." ;;
    *)
      printf '\nThe old copy has an AI key in its config.json. Put it into this Mac'"'"'s Keychain, where the Mac app looks for it? [y/N] '
      read -r ANSWER || ANSWER=n
      case "$ANSWER" in
        y|Y|yes|Yes)
          if printf 'add-generic-password -U -s "My Business Manager" -a "AI key" -l "My Business Manager: AI key" -w "%s"\n' "$KEY" | /usr/bin/security -i >/dev/null 2>&1; then
            note "AI key: saved in this Mac's Keychain. The first time the Mac app uses it, the Mac asks whether the app may read it: choose Always Allow."
          else
            note "AI key: the Keychain did not take it. Paste it into the Mac app: Settings, AI assistant, Key."
          fi ;;
        *) note "AI key: not moved. Paste it into the Mac app: Settings, AI assistant, Key." ;;
      esac ;;
  esac
fi
unset KEY

# ---------- done

note ""
if [ "$PROBLEMS" -gt 0 ]; then
  note "FINISHED WITH $PROBLEMS THING(S) TO LOOK AT (the lines marked !! above)."
else
  note "Finished. Everything in the old database was written and counted, and $TOTAL_FILES files were copied."
fi
note "The old folder was not changed. Keep it until you have looked through the Mac app."
note ""
note "Next: open My Business Manager on this Mac and choose this folder as your data folder:"
note "  $DST"
cp "$REPORT" "$DST/IMPORT_REPORT.txt"
chmod 600 "$DST/IMPORT_REPORT.txt"
FINISHED=1
say ""
say "This report is also saved as IMPORT_REPORT.txt in the new data folder."
[ "$PROBLEMS" -eq 0 ] || exit 3

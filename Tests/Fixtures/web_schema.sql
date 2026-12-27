-- The tables of the web version's database (structure only, no data), for the import script's test.
-- Made from a database the web version had brought fully up to date; its search index is left out.
CREATE TABLE schema_version (
    version  INTEGER NOT NULL PRIMARY KEY
);
CREATE TABLE users (
    user_id        INTEGER PRIMARY KEY AUTOINCREMENT,
    login_name     TEXT NOT NULL UNIQUE,
    password_hash  TEXT NOT NULL,
    created_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    last_login_at  TIMESTAMP
);
CREATE TABLE businesses (
    business_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    name          TEXT NOT NULL UNIQUE,
    slug          TEXT NOT NULL UNIQUE,
    dir_name      TEXT NOT NULL UNIQUE,
    type          TEXT NOT NULL DEFAULT 'business'
                    CHECK (type IN ('business', 'project', 'personal')),
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    archived_at   TIMESTAMP
);
CREATE TABLE notes (
    note_id        INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id    INTEGER NOT NULL,
    title          TEXT NOT NULL,
    slug           TEXT NOT NULL,
    year           INTEGER NOT NULL,
    month          INTEGER NOT NULL,
    file_path      TEXT NOT NULL,
    byte_size      INTEGER NOT NULL DEFAULT 0,
    content_hash   TEXT,
    -- v36: comma-separated tags (simple by design — one user, small lists;
-- searched via the search index, not SQL LIKE).
    tags           TEXT NOT NULL DEFAULT '',
    created_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    UNIQUE (business_id, file_path)
);
CREATE INDEX idx_notes_business      ON notes(business_id);
CREATE INDEX idx_notes_business_ym   ON notes(business_id, year, month);
CREATE TABLE documents (
    document_id          INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id          INTEGER NOT NULL,
    category             TEXT NOT NULL,
    title                TEXT,
    notes                TEXT,
    original_filename    TEXT NOT NULL,
    stored_filename      TEXT NOT NULL,
    file_path            TEXT NOT NULL,
    mime_type            TEXT,
    byte_size            INTEGER NOT NULL DEFAULT 0,
    content_hash         TEXT,
    extracted_text_bytes INTEGER NOT NULL DEFAULT 0,
    indexed_at           TIMESTAMP,
    -- Optional folder for the Documents-page tree view (schema v4+).
    -- NULL means the document sits at the root.
    folder_id            INTEGER,
    created_at           TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at           TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    UNIQUE (business_id, file_path)
);
CREATE INDEX idx_documents_business       ON documents(business_id);
CREATE INDEX idx_documents_business_cat   ON documents(business_id, category);
CREATE TABLE document_tags (
    document_id  INTEGER NOT NULL,
    tag          TEXT NOT NULL,
    PRIMARY KEY (document_id, tag),
    FOREIGN KEY (document_id) REFERENCES documents (document_id) ON DELETE CASCADE
);
CREATE INDEX idx_document_tags_tag ON document_tags(tag);
CREATE TABLE ledger_types (
    type_key           TEXT NOT NULL PRIMARY KEY,
    label              TEXT NOT NULL,
    sort_order         INTEGER NOT NULL DEFAULT 100,
    sign               INTEGER NOT NULL DEFAULT 1 CHECK (sign IN (-1, 1)),
    is_income_for_tax  INTEGER NOT NULL DEFAULT 0,
    notes              TEXT
);
CREATE TABLE ledger_transactions (
    txn_id         INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id    INTEGER NOT NULL,
    txn_date       TEXT NOT NULL,                         -- ISO YYYY-MM-DD
    txn_year       INTEGER NOT NULL,
    txn_type       TEXT NOT NULL,
    category       TEXT,                                  -- v35: Schedule-C-style expense/income
                                                          -- category (ledger_categories.name); null = uncategorized
    counterparty   TEXT NOT NULL,
    amount_cents   BIGINT NOT NULL,
    notes          TEXT,
    receipts_dir   TEXT,
    csv_row_hash   TEXT,
    created_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (txn_type)    REFERENCES ledger_types (type_key)
);
CREATE INDEX idx_ledger_business        ON ledger_transactions(business_id);
CREATE INDEX idx_ledger_business_date   ON ledger_transactions(business_id, txn_date);
CREATE INDEX idx_ledger_business_year   ON ledger_transactions(business_id, txn_year);
CREATE INDEX idx_ledger_business_type   ON ledger_transactions(business_id, txn_type);
CREATE INDEX idx_ledger_counterparty    ON ledger_transactions(business_id, counterparty);
CREATE INDEX idx_ledger_business_cat    ON ledger_transactions(business_id, category);
CREATE TABLE ledger_categories (
    category_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    name          TEXT NOT NULL,
    enabled       INTEGER NOT NULL DEFAULT 1,
    sort_order    INTEGER NOT NULL DEFAULT 100,
    is_default    INTEGER NOT NULL DEFAULT 0,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    UNIQUE (business_id, name)
);
CREATE INDEX idx_ledger_categories_business
    ON ledger_categories(business_id);
CREATE TABLE bookmarks (
    bookmark_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    parent_id     INTEGER,
    kind          TEXT NOT NULL CHECK (kind IN ('folder', 'entry')),
    title         TEXT NOT NULL,
    url           TEXT,
    notes         TEXT,
    sort_order    INTEGER NOT NULL DEFAULT 0,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (parent_id)   REFERENCES bookmarks (bookmark_id)   ON DELETE CASCADE
);
CREATE INDEX idx_bookmarks_business        ON bookmarks(business_id);
CREATE INDEX idx_bookmarks_business_parent ON bookmarks(business_id, parent_id, sort_order);
CREATE TABLE invoices (
    invoice_id      INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id     INTEGER NOT NULL,
    invoice_number  TEXT NOT NULL,
    customer_id     INTEGER,
    customer_name   TEXT NOT NULL,     -- denormalized snapshot at issue time
    issue_date      TEXT,
    due_date        TEXT,
    status          TEXT NOT NULL DEFAULT 'draft'
                       CHECK (status IN ('draft', 'sent', 'paid', 'overdue', 'void')),
    subtotal_cents  BIGINT NOT NULL DEFAULT 0,
    tax_cents       BIGINT NOT NULL DEFAULT 0,
    total_cents     BIGINT NOT NULL DEFAULT 0,
    notes           TEXT,
    pdf_path        TEXT,
    ledger_txn_id   INTEGER,
    paid_at         TIMESTAMP,
    created_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id)   REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (ledger_txn_id) REFERENCES ledger_transactions (txn_id) ON DELETE SET NULL,
    UNIQUE (business_id, invoice_number)
);
CREATE INDEX idx_invoices_business        ON invoices(business_id);
CREATE INDEX idx_invoices_business_status ON invoices(business_id, status);
CREATE INDEX idx_invoices_business_due    ON invoices(business_id, due_date);
CREATE TABLE invoice_line_items (
    item_id            INTEGER PRIMARY KEY AUTOINCREMENT,
    invoice_id         INTEGER NOT NULL,
    sort_order         INTEGER NOT NULL DEFAULT 0,
    description        TEXT NOT NULL,
    quantity           REAL NOT NULL DEFAULT 1,
    unit_price_cents   BIGINT NOT NULL DEFAULT 0,
    total_cents        BIGINT NOT NULL DEFAULT 0,
    FOREIGN KEY (invoice_id) REFERENCES invoices (invoice_id) ON DELETE CASCADE
);
CREATE INDEX idx_invoice_line_items_invoice ON invoice_line_items(invoice_id);
CREATE TABLE invoice_payments (
    payment_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    invoice_id     INTEGER NOT NULL,
    business_id    INTEGER NOT NULL,
    payment_date   TEXT NOT NULL,
    amount_cents   BIGINT NOT NULL,
    method         TEXT,
    notes          TEXT,
    ledger_txn_id  INTEGER,
    created_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (invoice_id) REFERENCES invoices (invoice_id) ON DELETE CASCADE,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (ledger_txn_id) REFERENCES ledger_transactions (txn_id) ON DELETE SET NULL
);
CREATE INDEX idx_invoice_payments_invoice ON invoice_payments(invoice_id);
CREATE INDEX idx_invoice_payments_business ON invoice_payments(business_id);
CREATE TABLE bills (
    bill_id         INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id     INTEGER NOT NULL,
    vendor_id       INTEGER,
    vendor_name     TEXT NOT NULL,     -- denormalized snapshot at receipt time
    bill_number     TEXT,
    received_date   TEXT,
    due_date        TEXT,
    status          TEXT NOT NULL DEFAULT 'unpaid'
                       CHECK (status IN ('unpaid', 'scheduled', 'paid', 'void')),
    amount_cents    BIGINT NOT NULL DEFAULT 0,
    notes           TEXT,
    ledger_txn_id   INTEGER,
    paid_at         TIMESTAMP,
    created_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id)   REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (ledger_txn_id) REFERENCES ledger_transactions (txn_id) ON DELETE SET NULL
);
CREATE INDEX idx_bills_business        ON bills(business_id);
CREATE INDEX idx_bills_business_status ON bills(business_id, status);
CREATE INDEX idx_bills_business_due    ON bills(business_id, due_date);
CREATE TABLE recurring_invoices (
    recurring_invoice_id INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id     INTEGER NOT NULL,
    customer_name   TEXT NOT NULL,
    number_prefix   TEXT,                       -- generated # = prefix + YYYYMMDD
    amount_cents    BIGINT NOT NULL DEFAULT 0,  -- flat total per generated invoice
    tax_cents       BIGINT NOT NULL DEFAULT 0,
    notes           TEXT,
    frequency       TEXT NOT NULL DEFAULT 'monthly'
                       CHECK (frequency IN ('weekly','monthly','quarterly','yearly')),
    interval_count  INTEGER NOT NULL DEFAULT 1,
    next_run_date   TEXT NOT NULL,              -- ISO YYYY-MM-DD
    anchor_day      INTEGER,                    -- intended day-of-month (1-31); keeps
                                                -- month-end schedules from decaying after
                                                -- a short month (Jan 31 -> Feb 28 -> Mar 31)
    active          INTEGER NOT NULL DEFAULT 1,
    last_generated_at TIMESTAMP,
    created_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_recurring_invoices_business ON recurring_invoices(business_id);
CREATE INDEX idx_recurring_invoices_due      ON recurring_invoices(active, next_run_date);
CREATE TABLE recurring_bills (
    recurring_bill_id INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id     INTEGER NOT NULL,
    vendor_name     TEXT NOT NULL,
    bill_number_prefix TEXT,
    amount_cents    BIGINT NOT NULL DEFAULT 0,
    notes           TEXT,
    frequency       TEXT NOT NULL DEFAULT 'monthly'
                       CHECK (frequency IN ('weekly','monthly','quarterly','yearly')),
    interval_count  INTEGER NOT NULL DEFAULT 1,
    next_run_date   TEXT NOT NULL,
    anchor_day      INTEGER,                    -- see recurring_invoices.anchor_day
    active          INTEGER NOT NULL DEFAULT 1,
    last_generated_at TIMESTAMP,
    created_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_recurring_bills_business ON recurring_bills(business_id);
CREATE INDEX idx_recurring_bills_due      ON recurring_bills(active, next_run_date);
CREATE TABLE ai_conversations (
    conversation_id INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id     INTEGER NOT NULL,
    title           TEXT NOT NULL DEFAULT 'New conversation',
    created_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_ai_conversations_business ON ai_conversations(business_id, updated_at);
CREATE TABLE ai_messages (
    message_id      INTEGER PRIMARY KEY AUTOINCREMENT,
    conversation_id INTEGER NOT NULL,
    role            TEXT NOT NULL CHECK (role IN ('user','assistant')),
    content         TEXT NOT NULL,
    tool_calls_json TEXT,
    created_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (conversation_id) REFERENCES ai_conversations (conversation_id) ON DELETE CASCADE
);
CREATE INDEX idx_ai_messages_conversation ON ai_messages(conversation_id, message_id);
CREATE TABLE ai_embeddings (
    embedding_id INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    kind         TEXT NOT NULL,
    ref_id       INTEGER NOT NULL,
    title        TEXT,
    chunk_index  INTEGER NOT NULL DEFAULT 0,
    content      TEXT NOT NULL,
    vector_json  TEXT NOT NULL,
    model        TEXT NOT NULL,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_ai_embeddings_business ON ai_embeddings(business_id);
CREATE TABLE meeting_minutes (
    minutes_id        INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id       INTEGER NOT NULL,
    subtitle          TEXT,
    meeting_date      TEXT NOT NULL,            -- ISO YYYY-MM-DD
    location          TEXT,
    start_time        TEXT,                     -- HH:MM
    adjourn_time      TEXT,
    quorum_present    INTEGER,                  -- 0/1/null
    attendees_json    TEXT,                     -- JSON array of names
    attendees_detail_json TEXT,                 -- JSON [{name,boardMember,title}] snapshot at save time; v18
    guests_json       TEXT,                     -- JSON array of names
    notes_md          TEXT,                     -- markdown notes (bullets/sub-bullets)
    votes_json        TEXT,                     -- JSON array of motion/vote objects
    action_items_json TEXT,                     -- JSON array of action items
    next_meeting      TEXT,
    recorded_by       TEXT,
    folder_id         INTEGER,                  -- NULL = sits at root; v19
    search_text       TEXT,                     -- flattened text for search index
    file_path         TEXT,                     -- relative path to the on-disk .json
    created_at        TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at        TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_meeting_minutes_business_date ON meeting_minutes(business_id, meeting_date);
CREATE INDEX idx_meeting_minutes_business_folder ON meeting_minutes(business_id, folder_id);
CREATE TABLE meeting_minutes_folders (
    folder_id    INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    parent_id    INTEGER,                           -- NULL = top-level
    name         TEXT NOT NULL,
    notes        TEXT,                              -- optional free-form notes
    sort_order   INTEGER NOT NULL DEFAULT 100,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (parent_id)   REFERENCES meeting_minutes_folders (folder_id) ON DELETE CASCADE
);
CREATE INDEX idx_meeting_minutes_folders_business ON meeting_minutes_folders(business_id);
CREATE INDEX idx_meeting_minutes_folders_parent ON meeting_minutes_folders(business_id, parent_id);
CREATE TABLE logins (
    login_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    description  TEXT NOT NULL,             -- multi-line label the user picks from
    url          TEXT,                      -- optional website URL
    secret       TEXT,                      -- multi-line free-form secret info
    folder_id    INTEGER,                   -- NULL = sits at root; v20
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_logins_business ON logins(business_id);
CREATE INDEX idx_logins_business_folder ON logins(business_id, folder_id);
CREATE TABLE login_folders (
    folder_id    INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    parent_id    INTEGER,                           -- NULL = top-level
    name         TEXT NOT NULL,
    notes        TEXT,                              -- optional free-form notes
    sort_order   INTEGER NOT NULL DEFAULT 100,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (parent_id)   REFERENCES login_folders (folder_id) ON DELETE CASCADE
);
CREATE INDEX idx_login_folders_business ON login_folders(business_id);
CREATE INDEX idx_login_folders_parent ON login_folders(business_id, parent_id);
CREATE TABLE budget_entries (
    budget_entry_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id       INTEGER NOT NULL,
    year              INTEGER NOT NULL,
    type_key          TEXT NOT NULL,
    category          TEXT,
    planned_cents     BIGINT NOT NULL DEFAULT 0,
    notes             TEXT,
    created_at        TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at        TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (type_key)    REFERENCES ledger_types (type_key)
);
CREATE INDEX idx_budget_business_year ON budget_entries(business_id, year);
CREATE TABLE business_company (
    business_id          INTEGER PRIMARY KEY,
    legal_name           TEXT,
    dba                  TEXT,
    ein                  TEXT,
    entity_type          TEXT,         -- 'LLC', 'S-Corp', 'C-Corp', 'Sole Proprietor', 'Partnership', ...
    founded_date         TEXT,
    state_of_formation   TEXT,
    mission              TEXT,
    motto                TEXT,
    slogan               TEXT,
    website_url          TEXT,
    -- Personal-resource "About Me" fields (shown only for the personal type
    -- via resource-customization.ts; business never sees/fills them).
    ssn                  TEXT,
    birthday             TEXT,         -- ISO YYYY-MM-DD
    place_of_birth       TEXT,
    -- Project-resource fields (shown only for the project type).
    deadline_date        TEXT,         -- ISO YYYY-MM-DD; "Deadline / finish date"
    project_status       TEXT,         -- 'Planning', 'Active', 'On hold', 'Completed', 'Cancelled'
    project_priority     TEXT,         -- 'Low', 'Medium', 'High', 'Critical'
    updated_at           TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE TABLE business_owners (
    owner_id         INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id      INTEGER NOT NULL,
    name             TEXT NOT NULL,
    role             TEXT,             -- 'Owner', 'Managing Member', 'Officer', ...
    relationship     TEXT,             -- Personal "Family" relationship (shown only for personal type)
    ownership        TEXT,             -- free-form: "33.33%", "1/3", "100/300 shares"; v22
    is_board_member  INTEGER NOT NULL DEFAULT 0, -- 0/1 boolean; v10
    date_joined      TEXT,                       -- ISO YYYY-MM-DD, nullable; v10
    birthday         TEXT,                       -- Personal "Family" birthday (shown only for personal type)
    date_left        TEXT,                       -- ISO YYYY-MM-DD, nullable; date the person stopped being a member; v17
    email            TEXT,
    phone            TEXT,
    phone2           TEXT,             -- optional second phone; v23
    social_media     TEXT,             -- free-form social links; v23
    mailing_address  TEXT,
    notes            TEXT,
    created_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_business_owners_business ON business_owners(business_id);
CREATE TABLE business_capital_accounts (
    entry_id      INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    owner_id      INTEGER NOT NULL,
    year          INTEGER NOT NULL,
    entry_date    TEXT NOT NULL,
    kind          TEXT NOT NULL CHECK (kind IN ('opening', 'contribution', 'distribution', 'profit_allocation', 'loss_allocation', 'closing')),
    amount_cents  BIGINT NOT NULL DEFAULT 0,
    notes         TEXT,
    ledger_txn_id INTEGER,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id)   REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (owner_id)      REFERENCES business_owners (owner_id) ON DELETE CASCADE,
    FOREIGN KEY (ledger_txn_id) REFERENCES ledger_transactions (txn_id) ON DELETE SET NULL
);
CREATE INDEX idx_capital_owner_year ON business_capital_accounts(owner_id, year);
CREATE TABLE business_phones (
    phone_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    label        TEXT,
    number       TEXT NOT NULL,
    notes        TEXT,
    is_primary   INTEGER NOT NULL DEFAULT 0,
    sort_order   INTEGER NOT NULL DEFAULT 0,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_business_phones_business ON business_phones(business_id);
CREATE TABLE business_addresses (
    address_id    INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    label         TEXT,
    line1         TEXT,
    line2         TEXT,
    city          TEXT,
    state         TEXT,
    postal_code   TEXT,
    country       TEXT,
    notes         TEXT,
    is_primary    INTEGER NOT NULL DEFAULT 0,
    sort_order    INTEGER NOT NULL DEFAULT 0,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_business_addresses_business ON business_addresses(business_id);
CREATE TABLE business_emails (
    email_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    label        TEXT,
    email        TEXT NOT NULL,
    notes        TEXT,
    is_primary   INTEGER NOT NULL DEFAULT 0,
    sort_order   INTEGER NOT NULL DEFAULT 0,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_business_emails_business ON business_emails(business_id);
CREATE TABLE business_banking_accounts (
    account_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id    INTEGER NOT NULL,
    institution    TEXT NOT NULL,
    website_url    TEXT,
    phone          TEXT,
    account_label  TEXT,
    account_number TEXT,
    routing_number TEXT,
    account_type   TEXT,             -- 'Checking', 'Savings', 'Credit Card', 'Loan', ...
    notes          TEXT,
    created_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_business_banking_accounts_business ON business_banking_accounts(business_id);
CREATE TABLE business_credit_cards (
    card_id          INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id      INTEGER NOT NULL,
    card_name        TEXT NOT NULL,
    account_number   TEXT,
    interest_rate    TEXT,
    max_credit_cents BIGINT NOT NULL DEFAULT 0,
    website_url      TEXT,
    phone            TEXT,
    notes            TEXT,
    created_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_credit_cards_business ON business_credit_cards(business_id);
CREATE TABLE business_banking_contacts (
    contact_id  INTEGER PRIMARY KEY AUTOINCREMENT,
    account_id  INTEGER NOT NULL,
    name        TEXT NOT NULL,
    role        TEXT,
    email       TEXT,
    phone       TEXT,
    notes       TEXT,
    created_at  TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at  TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (account_id) REFERENCES business_banking_accounts (account_id) ON DELETE CASCADE
);
CREATE INDEX idx_business_banking_contacts_account ON business_banking_contacts(account_id);
CREATE TABLE business_logos (
    logo_id            INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id        INTEGER NOT NULL,
    file_path          TEXT NOT NULL,
    original_filename  TEXT,
    mime_type          TEXT,
    label              TEXT,
    is_primary         INTEGER NOT NULL DEFAULT 0,
    sort_order         INTEGER NOT NULL DEFAULT 0,
    created_at         TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    UNIQUE (business_id, file_path)
);
CREATE INDEX idx_business_logos_business ON business_logos(business_id);
CREATE TABLE business_brand_assets (
    asset_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    kind         TEXT NOT NULL CHECK (kind IN ('color', 'font', 'guide_doc')),
    label        TEXT,
    value        TEXT NOT NULL,
    notes        TEXT,
    sort_order   INTEGER NOT NULL DEFAULT 0,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_business_brand_business ON business_brand_assets(business_id);
CREATE TABLE business_insurance (
    policy_id        INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id      INTEGER NOT NULL,
    carrier          TEXT NOT NULL,
    policy_number    TEXT,
    coverage_type    TEXT,
    premium_cents    BIGINT NOT NULL DEFAULT 0,
    renewal_date     TEXT,
    agent_contact_id INTEGER,
    agent_name       TEXT,
    website_url      TEXT,
    phone            TEXT,
    notes            TEXT,
    document_id      INTEGER,
    created_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id)      REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (agent_contact_id) REFERENCES business_contacts (contact_id) ON DELETE SET NULL,
    FOREIGN KEY (document_id)      REFERENCES documents (document_id) ON DELETE SET NULL
);
CREATE INDEX idx_business_insurance_business ON business_insurance(business_id);
CREATE INDEX idx_business_insurance_renewal  ON business_insurance(business_id, renewal_date);
CREATE TABLE business_licenses (
    license_id          INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id         INTEGER NOT NULL,
    jurisdiction        TEXT,
    license_type        TEXT NOT NULL,
    license_number      TEXT,
    issued_date         TEXT,
    expires_date        TEXT,
    renewal_cost_cents  BIGINT NOT NULL DEFAULT 0,
    notes               TEXT,
    document_id         INTEGER,
    created_at          TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (document_id) REFERENCES documents (document_id) ON DELETE SET NULL
);
CREATE INDEX idx_business_licenses_business  ON business_licenses(business_id);
CREATE INDEX idx_business_licenses_expires   ON business_licenses(business_id, expires_date);
CREATE TABLE business_contacts (
    contact_id    INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    name          TEXT NOT NULL,
    organization  TEXT,
    role          TEXT,
    email         TEXT,
    phone         TEXT,
    notes         TEXT,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_business_contacts_business ON business_contacts(business_id);
CREATE TABLE business_registered_agent (
    business_id  INTEGER PRIMARY KEY,
    name         TEXT,
    address      TEXT,
    phone        TEXT,
    email        TEXT,
    -- v37: annual registered-agent service renewal; feeds notifications.
    renewal_date TEXT,
    notes        TEXT,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE TABLE business_compliance_events (
    event_id      INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    title         TEXT NOT NULL,
    kind          TEXT,
    due_date      TEXT NOT NULL,
    recurrence    TEXT,
    notes         TEXT,
    completed_at  TIMESTAMP,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_compliance_business_due   ON business_compliance_events(business_id, due_date);
CREATE INDEX idx_compliance_business_open  ON business_compliance_events(business_id, completed_at);
CREATE TABLE business_vendors (
    vendor_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    name          TEXT NOT NULL,
    category      TEXT,
    email         TEXT,
    phone         TEXT,
    w9_on_file    INTEGER NOT NULL DEFAULT 0,
    w9_document_id INTEGER,
    notes         TEXT,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id)    REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (w9_document_id) REFERENCES documents (document_id) ON DELETE SET NULL
);
CREATE INDEX idx_business_vendors_business ON business_vendors(business_id);
CREATE TABLE business_customers (
    customer_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    name          TEXT NOT NULL,
    email         TEXT,
    phone         TEXT,
    billing_address TEXT,
    notes         TEXT,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_business_customers_business ON business_customers(business_id);
CREATE TABLE business_recurring_expenses (
    expense_id      INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id     INTEGER NOT NULL,
    label           TEXT NOT NULL,
    amount_cents    BIGINT NOT NULL DEFAULT 0,
    frequency       TEXT,
    next_due_date   TEXT,
    payment_method  TEXT,
    notes           TEXT,
    created_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_recurring_business_due ON business_recurring_expenses(business_id, next_due_date);
CREATE TABLE business_trademarks (
    trademark_id        INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id         INTEGER NOT NULL,
    mark                TEXT NOT NULL,
    jurisdiction        TEXT,
    registration_number TEXT,
    registration_date   TEXT,
    next_renewal_date   TEXT,
    notes               TEXT,
    document_id         INTEGER,
    created_at          TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (document_id) REFERENCES documents (document_id) ON DELETE SET NULL
);
CREATE INDEX idx_trademarks_business_renewal ON business_trademarks(business_id, next_renewal_date);
CREATE TABLE business_domains (
    domain_id    INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    domain       TEXT NOT NULL,
    registrar    TEXT,
    expiry_date  TEXT,
    dns_host     TEXT,
    notes        TEXT,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_domains_business_expiry ON business_domains(business_id, expiry_date);
CREATE TABLE business_software_licenses (
    sw_id         INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    product       TEXT NOT NULL,
    seats         INTEGER NOT NULL DEFAULT 1,
    renewal_date  TEXT,
    cost_cents    BIGINT NOT NULL DEFAULT 0,
    notes         TEXT,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_software_business_renewal ON business_software_licenses(business_id, renewal_date);
CREATE TABLE business_assets (
    asset_id            INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id         INTEGER NOT NULL,
    name                TEXT NOT NULL,
    purchase_date       TEXT,
    cost_cents          BIGINT NOT NULL DEFAULT 0,
    depreciation_class  TEXT,
    notes               TEXT,
    document_id         INTEGER,
    created_at          TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (document_id) REFERENCES documents (document_id) ON DELETE SET NULL
);
CREATE INDEX idx_assets_business ON business_assets(business_id);
CREATE TABLE business_loans (
    loan_id                  INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id              INTEGER NOT NULL,
    lender                   TEXT NOT NULL,
    account_number           TEXT,
    website_url              TEXT,
    phone                    TEXT,
    original_principal_cents BIGINT NOT NULL DEFAULT 0,
    current_balance_cents    BIGINT NOT NULL DEFAULT 0,
    interest_rate_bps        INTEGER NOT NULL DEFAULT 0,
    payment_schedule         TEXT,
    next_payment_date        TEXT,
    notes                    TEXT,
    document_id              INTEGER,
    created_at               TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at               TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (document_id) REFERENCES documents (document_id) ON DELETE SET NULL
);
CREATE INDEX idx_loans_business ON business_loans(business_id);
CREATE TABLE business_mileage (
    mileage_id              INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id             INTEGER NOT NULL,
    trip_date               TEXT NOT NULL,
    purpose                 TEXT,
    miles                   REAL NOT NULL DEFAULT 0,
    deductible_rate_cents   INTEGER NOT NULL DEFAULT 0,
    notes                   TEXT,
    created_at              TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at              TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_mileage_business_date ON business_mileage(business_id, trip_date);
CREATE TABLE business_time_entries (
    time_entry_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id       INTEGER NOT NULL,
    entry_date        TEXT NOT NULL,
    client            TEXT,
    description       TEXT,
    hours             REAL NOT NULL DEFAULT 0,
    billable          INTEGER NOT NULL DEFAULT 1,
    hourly_rate_cents BIGINT NOT NULL DEFAULT 0,
    created_at        TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at        TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_time_entries_business_date ON business_time_entries(business_id, entry_date);
CREATE TABLE business_investments (
    investment_id        INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id          INTEGER NOT NULL,
    institution          TEXT NOT NULL,
    account_type         TEXT,
    account_number       TEXT,
    current_value_cents  BIGINT NOT NULL DEFAULT 0,
    contribution         TEXT,
    beneficiary          TEXT,
    website_url          TEXT,
    phone                TEXT,
    notes                TEXT,
    created_at           TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at           TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_investments_business ON business_investments(business_id);
CREATE TABLE business_health (
    health_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    category      TEXT,
    name          TEXT NOT NULL,
    detail        TEXT,
    phone         TEXT,
    member_id     TEXT,
    notes         TEXT,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_health_business ON business_health(business_id);
CREATE TABLE business_vehicles (
    vehicle_id            INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id           INTEGER NOT NULL,
    year                  INTEGER,
    make                  TEXT NOT NULL,
    model                 TEXT,
    vin                   TEXT,
    plate                 TEXT,
    registration_expiry   TEXT,
    insurance_policy      TEXT,
    notes                 TEXT,
    created_at            TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at            TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_vehicles_business ON business_vehicles(business_id);
CREATE TABLE business_warranties (
    warranty_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    item          TEXT NOT NULL,
    brand         TEXT,
    purchase_date TEXT,
    expiry_date   TEXT,
    provider      TEXT,
    notes         TEXT,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_warranties_business ON business_warranties(business_id);
CREATE TABLE business_contracts (
    contract_id  INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    title        TEXT NOT NULL,
    party        TEXT,
    start_date   TEXT,
    end_date     TEXT,
    value_cents  BIGINT,
    status       TEXT DEFAULT 'active',
    notes        TEXT,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_contracts_business ON business_contracts(business_id);
CREATE TABLE business_donations (
    donation_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id     INTEGER NOT NULL,
    donation_date   TEXT,
    organization    TEXT NOT NULL,
    amount_cents    BIGINT,
    method          TEXT,
    tax_deductible  INTEGER NOT NULL DEFAULT 1,
    notes           TEXT,
    created_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_donations_business ON business_donations(business_id);
CREATE TABLE business_equipment_maintenance (
    maint_id           INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id        INTEGER NOT NULL,
    equipment          TEXT NOT NULL,
    service_date       TEXT,
    next_service_date  TEXT,
    -- v38: completing the reminder rolls next_service_date forward by this.
    frequency          TEXT DEFAULT 'once',
    cost_cents         BIGINT,
    provider           TEXT,
    notes              TEXT,
    created_at         TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at         TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_equip_maint_business ON business_equipment_maintenance(business_id);
CREATE TABLE business_home_maintenance (
    maint_id           INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id        INTEGER NOT NULL,
    item               TEXT NOT NULL,
    service_date       TEXT,
    next_service_date  TEXT,
    -- v38: completing the reminder rolls next_service_date forward by this.
    frequency          TEXT DEFAULT 'once',
    cost_cents         BIGINT,
    provider           TEXT,
    notes              TEXT,
    created_at         TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at         TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_home_maint_business ON business_home_maintenance(business_id);
CREATE TABLE business_properties (
    property_id           INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id           INTEGER NOT NULL,
    address               TEXT NOT NULL,
    kind                  TEXT DEFAULT 'primary_home',
    purchase_date         TEXT,
    purchase_price_cents  BIGINT,
    current_value_cents   BIGINT,
    notes                 TEXT,
    created_at            TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at            TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_properties_business ON business_properties(business_id);
CREATE TABLE business_property_values (
    value_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    property_id  INTEGER NOT NULL,
    as_of_date   TEXT NOT NULL,
    value_cents  BIGINT NOT NULL,
    notes        TEXT,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (property_id) REFERENCES business_properties (property_id) ON DELETE CASCADE
);
CREATE INDEX idx_property_values_property ON business_property_values(property_id);
CREATE INDEX idx_property_values_business ON business_property_values(business_id);
CREATE TABLE business_certifications (
    cert_id        INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id    INTEGER NOT NULL,
    name           TEXT NOT NULL,
    issuer         TEXT,
    issue_date     TEXT,
    expiry_date    TEXT,
    credential_id  TEXT,
    notes          TEXT,
    created_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_certifications_business ON business_certifications(business_id);
CREATE TABLE business_pets (
    pet_id        INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    name          TEXT NOT NULL,
    species       TEXT,
    breed         TEXT,
    birthdate     TEXT,
    microchip     TEXT,
    vet           TEXT,
    notes         TEXT,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_pets_business ON business_pets(business_id);
CREATE TABLE business_memberships (
    membership_id  INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id    INTEGER NOT NULL,
    name           TEXT NOT NULL,
    category       TEXT,
    member_id      TEXT,
    renewal_date   TEXT,
    cost_cents     BIGINT NOT NULL DEFAULT 0,
    website_url    TEXT,
    phone          TEXT,
    notes          TEXT,
    created_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_memberships_business ON business_memberships(business_id);
CREATE TABLE business_travel_ids (
    travel_id          INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id        INTEGER NOT NULL,
    doc_type           TEXT,
    holder             TEXT,
    number             TEXT,
    issued_date        TEXT,
    expiry_date        TEXT,
    issuing_authority  TEXT,
    notes              TEXT,
    created_at         TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at         TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_travel_ids_business ON business_travel_ids(business_id);
CREATE TABLE business_estate (
    estate_id      INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id    INTEGER NOT NULL,
    doc_type       TEXT,
    title          TEXT NOT NULL,
    location       TEXT,
    executor       TEXT,
    updated_date   TEXT,
    notes          TEXT,
    created_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_estate_business ON business_estate(business_id);
CREATE TABLE business_job_history (
    job_id              INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id         INTEGER NOT NULL,
    company             TEXT NOT NULL,
    title               TEXT,
    address             TEXT,
    hr_phone            TEXT,
    verification_phone  TEXT,
    pay_range           TEXT,
    start_date          TEXT,
    end_date            TEXT,
    notes               TEXT,
    created_at          TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at          TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_job_history_business ON business_job_history(business_id);
CREATE TABLE business_job_references (
    reference_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id    INTEGER NOT NULL,
    name           TEXT NOT NULL,
    relationship   TEXT,
    company        TEXT,
    phone          TEXT,
    email          TEXT,
    notes          TEXT,
    created_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_job_references_business ON business_job_references(business_id);
CREATE TABLE business_social_links (
    social_id      INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id    INTEGER NOT NULL,
    platform       TEXT,
    handle         TEXT,
    url            TEXT,
    notes          TEXT,
    created_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_social_links_business ON business_social_links(business_id);
CREATE TABLE business_resumes (
    resume_id          INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id        INTEGER NOT NULL,
    file_path          TEXT NOT NULL,
    original_filename  TEXT,
    mime_type          TEXT,
    label              TEXT,
    sort_order         INTEGER NOT NULL DEFAULT 0,
    created_at         TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    UNIQUE (business_id, file_path)
);
CREATE INDEX idx_resumes_business ON business_resumes(business_id);
CREATE TABLE business_milestones (
    milestone_id  INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    name          TEXT NOT NULL,
    target_date   TEXT,
    status        TEXT,
    notes         TEXT,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_milestones_business ON business_milestones(business_id);
CREATE TABLE business_risks (
    risk_id      INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    title        TEXT NOT NULL,
    kind         TEXT,          -- 'Risk' or 'Issue'
    severity     TEXT,
    status       TEXT,
    owner        TEXT,
    mitigation   TEXT,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_risks_business ON business_risks(business_id);
CREATE TABLE project_lists (
    list_id      INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    title        TEXT NOT NULL,
    sort_order   INTEGER NOT NULL DEFAULT 0,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_project_lists_business ON project_lists(business_id);
CREATE TABLE project_list_items (
    item_id      INTEGER PRIMARY KEY AUTOINCREMENT,
    list_id      INTEGER NOT NULL,
    business_id  INTEGER NOT NULL,
    parent_id    INTEGER,                       -- self-reference for sub-bullets
    text         TEXT NOT NULL DEFAULT '',
    is_done      INTEGER NOT NULL DEFAULT 0,     -- 0/1 checkbox
    sort_order   INTEGER NOT NULL DEFAULT 0,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (list_id)     REFERENCES project_lists (list_id)        ON DELETE CASCADE,
    FOREIGN KEY (parent_id)   REFERENCES project_list_items (item_id)   ON DELETE CASCADE,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id)       ON DELETE CASCADE
);
CREATE INDEX idx_project_list_items_list ON project_list_items(list_id);
CREATE INDEX idx_project_list_items_parent ON project_list_items(parent_id);
CREATE TABLE resource_feature_visibility (
    business_id   INTEGER NOT NULL,
    feature_key   TEXT NOT NULL,
    enabled       INTEGER NOT NULL DEFAULT 1,   -- 0/1
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (business_id, feature_key),
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE TABLE image_folders (
    folder_id    INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    parent_id    INTEGER,                           -- NULL = top-level
    name         TEXT NOT NULL,
    notes        TEXT,
    sort_order   INTEGER NOT NULL DEFAULT 100,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (parent_id)   REFERENCES image_folders (folder_id) ON DELETE CASCADE
);
CREATE INDEX idx_image_folders_business ON image_folders(business_id);
CREATE INDEX idx_image_folders_parent   ON image_folders(business_id, parent_id);
CREATE TABLE business_images (
    image_id          INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id       INTEGER NOT NULL,
    folder_id         INTEGER,                       -- NULL = root (app-managed FK)
    title             TEXT,
    notes             TEXT,
    original_filename TEXT NOT NULL,
    file_path         TEXT NOT NULL,                 -- relative: Images/<id>/<name>
    mime_type         TEXT,
    byte_size         INTEGER NOT NULL DEFAULT 0,
    content_hash      TEXT,                          -- sha-256 hex
    created_at        TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at        TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    UNIQUE (business_id, file_path)
);
CREATE INDEX idx_business_images_business ON business_images(business_id);
CREATE INDEX idx_business_images_folder   ON business_images(business_id, folder_id);
CREATE TABLE image_tags (
    image_id  INTEGER NOT NULL,
    tag       TEXT NOT NULL,
    PRIMARY KEY (image_id, tag),
    FOREIGN KEY (image_id) REFERENCES business_images (image_id) ON DELETE CASCADE
);
CREATE INDEX idx_image_tags_tag ON image_tags(tag);
CREATE TABLE sync_audit (
    audit_id           INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id        INTEGER,
    scanned_at         TIMESTAMP NOT NULL,
    kind               TEXT NOT NULL,    -- 'note', 'document', 'ledger_transaction', 'bookmark', 'logo', ...
    ref                TEXT,             -- DB id or filesystem path
    divergence_kind    TEXT NOT NULL,    -- 'orphan_file', 'orphan_db_row', 'content_mismatch', 'missing_dir'
    resolution         TEXT NOT NULL,    -- 'keep_filesystem', 'keep_db', 'deleted_both', 'skipped'
    source_of_truth    TEXT,
    details_json       TEXT,
    resolved_by        INTEGER,
    resolved_at        TIMESTAMP NOT NULL,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (resolved_by) REFERENCES users (user_id) ON DELETE SET NULL
);
CREATE INDEX idx_sync_audit_business ON sync_audit(business_id, resolved_at);
CREATE TABLE business_products_services (
    item_id        INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id    INTEGER NOT NULL,
    kind           TEXT NOT NULL CHECK (kind IN ('product', 'service')),
    name           TEXT NOT NULL,
    sku            TEXT,
    price_cents    BIGINT,
    description    TEXT,
    product_url    TEXT,
    status         TEXT NOT NULL DEFAULT 'active'
                       CHECK (status IN ('active', 'discontinued', 'draft')),
    created_date   TEXT,
    notes          TEXT,
    created_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_products_services_business
    ON business_products_services(business_id);
CREATE INDEX idx_products_services_kind
    ON business_products_services(business_id, kind);
CREATE TABLE business_document_categories (
    category_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    name          TEXT NOT NULL,
    enabled       INTEGER NOT NULL DEFAULT 1,
    sort_order    INTEGER NOT NULL DEFAULT 100,
    is_default    INTEGER NOT NULL DEFAULT 0,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    UNIQUE (business_id, name)
);
CREATE INDEX idx_business_document_categories_business
    ON business_document_categories(business_id);
CREATE TABLE document_folders (
    folder_id    INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    parent_id    INTEGER,
    name         TEXT NOT NULL,
    -- Optional free-form notes shown under the folder name in the UI
    -- (schema v5+). Mirrors the per-document notes column.
    notes        TEXT,
    sort_order   INTEGER NOT NULL DEFAULT 100,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (parent_id)   REFERENCES document_folders (folder_id) ON DELETE CASCADE
);
CREATE INDEX idx_document_folders_business
    ON document_folders(business_id);
CREATE INDEX idx_document_folders_parent
    ON document_folders(business_id, parent_id);
CREATE INDEX idx_documents_business_folder
    ON documents(business_id, folder_id);
CREATE TABLE business_info_section_visibility (
    business_id    INTEGER NOT NULL,
    section_name   TEXT NOT NULL,
    enabled        INTEGER NOT NULL DEFAULT 1,
    updated_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (business_id, section_name),
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE TABLE contact_folders (
    folder_id    INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    parent_id    INTEGER,
    name         TEXT NOT NULL,
    notes        TEXT,
    sort_order   INTEGER NOT NULL DEFAULT 100,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (parent_id)   REFERENCES contact_folders (folder_id) ON DELETE CASCADE
);
CREATE INDEX idx_contact_folders_business
    ON contact_folders(business_id);
CREATE INDEX idx_contact_folders_parent
    ON contact_folders(business_id, parent_id);
CREATE TABLE contact_categories (
    category_id   INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id   INTEGER NOT NULL,
    name          TEXT NOT NULL,
    enabled       INTEGER NOT NULL DEFAULT 1,
    sort_order    INTEGER NOT NULL DEFAULT 100,
    is_default    INTEGER NOT NULL DEFAULT 0,
    created_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    UNIQUE (business_id, name)
);
CREATE INDEX idx_contact_categories_business
    ON contact_categories(business_id);
CREATE TABLE contacts (
    contact_id      INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id     INTEGER NOT NULL,
    folder_id       INTEGER,    -- NULL = root
    category_id     INTEGER,    -- NULL = uncategorised
    name            TEXT NOT NULL,
    business_name   TEXT,
    phone           TEXT,
    address         TEXT,
    email           TEXT,
    social_url      TEXT,
    website_url     TEXT,
    notes           TEXT,
    image_filename  TEXT,       -- filename inside Contacts/<contact_id>/
    created_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at      TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE,
    FOREIGN KEY (folder_id)   REFERENCES contact_folders (folder_id)  ON DELETE SET NULL,
    FOREIGN KEY (category_id) REFERENCES contact_categories (category_id) ON DELETE SET NULL
);
CREATE INDEX idx_contacts_business
    ON contacts(business_id);
CREATE INDEX idx_contacts_business_folder
    ON contacts(business_id, folder_id);
CREATE INDEX idx_contacts_business_category
    ON contacts(business_id, category_id);
CREATE TABLE notification_completions (
    business_id   INTEGER NOT NULL,
    source_kind   TEXT NOT NULL,
    -- v35: TEXT (was INTEGER) so synthetic sources can use composite ids —
    -- e.g. meeting action items are "<minutes_id>:<item_index>". Plain
    -- numeric ids from the registry sources coerce cleanly.
    source_id     TEXT NOT NULL,
    due_date      TEXT NOT NULL,
    completed_at  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (business_id, source_kind, source_id, due_date),
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_notif_completions_business
    ON notification_completions(business_id);
CREATE TABLE calendar_events (
    event_id     INTEGER PRIMARY KEY AUTOINCREMENT,
    business_id  INTEGER NOT NULL,
    title        TEXT NOT NULL,
    event_date   TEXT NOT NULL,
    event_time   TEXT,
    notes        TEXT,
    created_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    updated_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (business_id) REFERENCES businesses (business_id) ON DELETE CASCADE
);
CREATE INDEX idx_calendar_events_business_date
    ON calendar_events(business_id, event_date);

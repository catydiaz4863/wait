-- Accounts: Sign in with Apple. Every synced row belongs to one account, and each
-- phone gets its own session key instead of everyone sharing API_TOKEN.
-- Rows from before accounts have account_id '' and go to the first account that
-- signs in (the owner), so sign in yourself before inviting anyone.

CREATE TABLE account (
  id TEXT PRIMARY KEY,
  apple_sub TEXT NOT NULL UNIQUE,  -- Apple's stable id for this person and app
  created_at TEXT NOT NULL
);

CREATE TABLE account_session (
  token_hash TEXT PRIMARY KEY,     -- SHA-256 of the key the phone holds; the key itself is never stored
  account_id TEXT NOT NULL,
  created_at TEXT NOT NULL
);
CREATE INDEX account_session_account ON account_session (account_id);

ALTER TABLE item ADD COLUMN account_id TEXT NOT NULL DEFAULT '';
ALTER TABLE item_event ADD COLUMN account_id TEXT NOT NULL DEFAULT '';
ALTER TABLE record ADD COLUMN account_id TEXT NOT NULL DEFAULT '';
CREATE INDEX item_account_rev ON item (account_id, rev);
CREATE INDEX item_event_account_rev ON item_event (account_id, rev);
CREATE INDEX record_account_rev ON record (account_id, rev);

-- What each account's AI calls cost per UTC day, in millionths of a dollar.
CREATE TABLE account_spend (
  account_id TEXT NOT NULL,
  day TEXT NOT NULL,
  micro_usd INTEGER NOT NULL DEFAULT 0,
  calls INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (account_id, day)
);

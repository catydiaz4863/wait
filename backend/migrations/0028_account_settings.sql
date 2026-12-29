-- Accounts and errors (the fix plan, part 4). See src/account.ts and src/trouble.ts.

-- S2: my settings (theme, how I plan, notification style, quiet hours…), so a new phone
-- gets them when I sign in. One opaque copy per account; the newest phone's wins.
CREATE TABLE account_settings (
  account_id TEXT PRIMARY KEY,
  data TEXT NOT NULL,                -- what the phone sent (a base64 property list), at most 200 KB
  updated_at TEXT NOT NULL           -- when it changed on that phone
);

-- Y1: support messages the owner has read in the app.
ALTER TABLE support_message ADD COLUMN read_at TEXT;

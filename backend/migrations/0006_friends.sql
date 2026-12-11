-- Friends: people add each other with a friend code (no phone numbers, no contacts).
-- Being friends shares nothing. Only an event or a list someone shares, one at a
-- time, is seen by the people on it. See src/friends.ts and src/shares.ts.

-- The name friends see, and this person's friend code.
ALTER TABLE account ADD COLUMN name TEXT;
ALTER TABLE account ADD COLUMN friend_code TEXT;
CREATE UNIQUE INDEX account_friend_code ON account (friend_code);

-- Both directions are stored: (me, them) and (them, me).
CREATE TABLE friend (
  account_id TEXT NOT NULL,
  friend_id TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (account_id, friend_id)
);

-- Codes tried per account per UTC day, so nobody can guess codes. Only today's row is kept.
CREATE TABLE friend_try (
  account_id TEXT NOT NULL,
  day TEXT NOT NULL,
  tries INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (account_id, day)
);

-- One shared event or list. Its id is the event's or the list's id.
CREATE TABLE share_group (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,              -- "event" or "list"
  created_by TEXT NOT NULL,
  created_at TEXT NOT NULL,
  deleted_at TEXT,                 -- cancelled (for everyone)
  rev INTEGER NOT NULL             -- bumped whenever who's on it, or its nudges, change
);

-- Who's on it: "going" (sees and edits it), "invited" (sees the invite), "declined".
CREATE TABLE share_member (
  group_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  status TEXT NOT NULL,
  invited_by TEXT,
  invites INTEGER NOT NULL DEFAULT 0, -- how many times they've been invited (capped)
  updated_at TEXT NOT NULL,
  rev INTEGER NOT NULL,            -- bumped when this person's status changes, so they pull every row again
  PRIMARY KEY (group_id, account_id)
);
CREATE INDEX share_member_account ON share_member (account_id);

-- What's shared: the event (only its shared fields), or the list and its entries.
CREATE TABLE share_row (
  kind TEXT NOT NULL,              -- "event", "list", "listEntry"
  id TEXT NOT NULL,
  group_id TEXT NOT NULL,
  data TEXT NOT NULL,
  updated_at TEXT NOT NULL,
  deleted_at TEXT,
  rev INTEGER NOT NULL,
  PRIMARY KEY (kind, id)
);
CREATE INDEX share_row_group ON share_row (group_id, rev);

-- Nudges one person sends another about a shared event: right-now ones (at most 3
-- per event) and scheduled ones ("1 day before"), which the other phone sets itself.
CREATE TABLE share_nudge (
  group_id TEXT NOT NULL,
  from_id TEXT NOT NULL,
  to_id TEXT NOT NULL,
  sent INTEGER NOT NULL DEFAULT 0,
  scheduled TEXT NOT NULL DEFAULT '[]', -- minutes before, e.g. [10080, 1440]
  PRIMARY KEY (group_id, from_id, to_id)
);

-- Where to send push notifications (invites, changes, nudges). One row per phone.
CREATE TABLE push_token (
  token TEXT PRIMARY KEY,
  account_id TEXT NOT NULL,
  sandbox INTEGER NOT NULL DEFAULT 0,  -- builds run from Xcode use Apple's test servers
  updated_at TEXT NOT NULL
);
CREATE INDEX push_token_account ON push_token (account_id);

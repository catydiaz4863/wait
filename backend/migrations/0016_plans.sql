-- Shared plans: a poll in rounds (or all at once), then RSVP. See src/plans.ts.
-- People on wait. are members; people with only the link are guests (a first
-- name and a code, no account). Everything goes when the plan is deleted.

CREATE TABLE plan (
  id TEXT PRIMARY KEY,               -- made by the host's phone
  host_id TEXT NOT NULL,
  title TEXT NOT NULL,
  emoji TEXT NOT NULL DEFAULT '',
  mode TEXT NOT NULL,                -- "once" (all questions at once), "rounds", "rsvp" (no poll)
  advance TEXT NOT NULL,             -- "auto" or "manual"
  state TEXT NOT NULL,               -- "voting", "stuck" (no clear win, host decides), "decided", "cancelled"
  round INTEGER NOT NULL DEFAULT 0,  -- the open question in "rounds"
  round_started_at TEXT,
  round_ends_at TEXT,                -- automatic only
  starts_at TEXT NOT NULL,
  ends_at TEXT,                      -- when the whole poll should be decided
  expected INTEGER NOT NULL,         -- "about how many people?": a clear win is half of this
  tz TEXT NOT NULL,                  -- the host's time zone, for "vote by Mon"
  fixed TEXT NOT NULL DEFAULT '{}',  -- details not voted on: {"day": {label, value}, ...}
  address TEXT,                      -- only for people allowed to see it
  area TEXT,                         -- what everyone else sees ("East Austin")
  address_mode TEXT NOT NULL DEFAULT 'approve', -- "everyone" or "approve"
  link_token TEXT UNIQUE,            -- NULL when the link is off
  host_nudges INTEGER NOT NULL DEFAULT 0,
  told TEXT NOT NULL DEFAULT '{}',   -- notifications already sent, so none goes twice
  code_tries INTEGER NOT NULL DEFAULT 0,
  code_tries_hour TEXT,
  version INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX plan_host ON plan (host_id);
CREATE INDEX plan_state ON plan (state);

CREATE TABLE plan_question (
  plan_id TEXT NOT NULL,
  idx INTEGER NOT NULL,
  kind TEXT NOT NULL,                -- "day", "time", "place", "other"
  text TEXT NOT NULL,
  options TEXT NOT NULL,             -- JSON [{label, value?}]
  winner INTEGER,                    -- index into options once decided
  PRIMARY KEY (plan_id, idx)
);

CREATE TABLE plan_member (
  plan_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  via TEXT NOT NULL,                 -- "host", "invite", "link"
  rsvp TEXT,                         -- "yes", "maybe", "no"
  address_ok INTEGER NOT NULL DEFAULT 0,
  wants_address INTEGER NOT NULL DEFAULT 0,
  nudged INTEGER NOT NULL DEFAULT 0,
  removed INTEGER NOT NULL DEFAULT 0, -- the host took them off: they can't come back by the link
  added_at TEXT NOT NULL,
  PRIMARY KEY (plan_id, account_id)
);
CREATE INDEX plan_member_account ON plan_member (account_id);

CREATE TABLE plan_guest (
  id TEXT PRIMARY KEY,
  plan_id TEXT NOT NULL,
  name TEXT NOT NULL,
  code TEXT NOT NULL,                -- "JEN-4821": to come back, or to move over to the app
  secret_hash TEXT NOT NULL,         -- what their browser keeps, hashed
  rsvp TEXT,
  address_ok INTEGER NOT NULL DEFAULT 0,
  wants_address INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);
CREATE UNIQUE INDEX plan_guest_code ON plan_guest (plan_id, code);
CREATE UNIQUE INDEX plan_guest_secret ON plan_guest (secret_hash);

CREATE TABLE plan_vote (
  plan_id TEXT NOT NULL,
  idx INTEGER NOT NULL,
  voter TEXT NOT NULL,               -- "a:<account id>" or "g:<guest id>"
  picks TEXT NOT NULL,               -- JSON [option index]
  updated_at TEXT NOT NULL,
  PRIMARY KEY (plan_id, idx, voter)
);

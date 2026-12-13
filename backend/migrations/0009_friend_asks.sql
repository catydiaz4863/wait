-- "Remind Angel to call the landlord": a to-do one friend sends another.
-- The person receiving decides, per friend, whether it goes straight on their
-- list or comes as an ask first. See src/asks.ts.

-- On my row for a friend (account_id = me, friend_id = them): 1 = what they send
-- goes straight on my list; 0 (the default) = it comes as an ask.
ALTER TABLE friend ADD COLUMN straight_on INTEGER NOT NULL DEFAULT 0;

CREATE TABLE friend_ask (
  id TEXT PRIMARY KEY,             -- made by the sender's phone; also the to-do's id on the other phone
  from_id TEXT NOT NULL,
  to_id TEXT NOT NULL,
  title TEXT NOT NULL,
  starts_at TEXT,                  -- ISO 8601, or NULL for no time
  precision TEXT NOT NULL,         -- "none", "day" or "exact"
  state TEXT NOT NULL,             -- asked, added, declined, done, removed
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX friend_ask_to ON friend_ask (to_id);
CREATE INDEX friend_ask_from ON friend_ask (from_id);

-- Blocking someone: they can't reach me at all (requests, plans, lists, nudges, to-dos),
-- and aren't told. To them my code looks like it doesn't exist. See src/block.ts.
CREATE TABLE block (
  account_id TEXT NOT NULL,   -- me
  blocked_id TEXT NOT NULL,   -- them
  created_at TEXT NOT NULL,
  PRIMARY KEY (account_id, blocked_id)
);
CREATE INDEX block_blocked ON block (blocked_id);

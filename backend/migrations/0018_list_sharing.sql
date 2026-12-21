-- Lists that do more, shared (mock section 48.4, 48.10, 48.11). See src/shares.ts.

-- "Can see only": the others on it can look and say "I'm getting this", but only the
-- person who shared it changes it. Claims on it are never sent to that person.
ALTER TABLE share_group ADD COLUMN view_only INTEGER NOT NULL DEFAULT 0;

-- "Heading to the store": when each person last said so on each list, so it's
-- at most once every 30 minutes. Never where anyone is.
CREATE TABLE share_heading (
  group_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  at TEXT NOT NULL,
  PRIMARY KEY (group_id, account_id)
);

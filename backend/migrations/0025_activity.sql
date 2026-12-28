-- The bell's activity history (activity.ts): every notification a friend's action sent me,
-- plus a few of my own steps ("You joined Gym"), kept 30 days. Tapping one opens what it's
-- about (group_id: a challenge, a shared list or event; plan_id: a plan).
CREATE TABLE activity (
  id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL,
  at TEXT NOT NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  group_id TEXT,
  plan_id TEXT,
  from_id TEXT,
  from_name TEXT,
  mine INTEGER NOT NULL DEFAULT 0
);
CREATE INDEX activity_account ON activity (account_id, at);

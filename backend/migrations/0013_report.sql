-- Reporting someone (App Store rule: people must be able to report and block). Kept so
-- we can look and act within a day: who, why, a short note, and the name and picture
-- version they had then. Removed when either account is deleted. See src/block.ts.
CREATE TABLE report (
  id TEXT PRIMARY KEY,
  reporter_id TEXT NOT NULL,
  reported_id TEXT NOT NULL,
  reason TEXT NOT NULL,       -- harassment, spam, inappropriate, other
  note TEXT,
  reported_name TEXT,
  reported_picture_rev INTEGER,
  created_at TEXT NOT NULL,
  handled_at TEXT
);
CREATE INDEX report_open ON report (handled_at, created_at);

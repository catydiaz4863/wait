-- Crash and hang reports from Apple's MetricKit, so we hear when the app breaks.
-- Not linked to anyone: no account id is kept with a report. Kept 30 days.
-- See src/crashes.ts.
CREATE TABLE crash_report (
  id TEXT PRIMARY KEY,
  created_at TEXT NOT NULL,
  kind TEXT NOT NULL,          -- crash or hang
  app_version TEXT,
  os_version TEXT,
  device TEXT,
  summary TEXT NOT NULL,       -- e.g. "EXC_BAD_ACCESS (SIGSEGV)" or "Hang 3.2 s"
  body TEXT NOT NULL           -- the diagnostic as Apple gave it, trimmed
);
CREATE INDEX crash_report_time ON crash_report (created_at);

-- How many each phone sent today, only to stop floods. Kept 2 days.
CREATE TABLE crash_use (
  account_id TEXT NOT NULL,
  day TEXT NOT NULL,
  n INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (account_id, day)
);

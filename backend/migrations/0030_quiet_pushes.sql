-- Friends' pushes wait until a phone's quiet hours end (N12), and my other phones hear
-- when I change something on one (N6).
-- Each phone says its quiet hours (minutes after midnight) and time zone.
ALTER TABLE push_token ADD COLUMN quiet_start INTEGER;
ALTER TABLE push_token ADD COLUMN quiet_end INTEGER;
ALTER TABLE push_token ADD COLUMN tz TEXT;
-- The last "something changed, sync" ping this phone got, so a burst of edits sends one.
ALTER TABLE push_token ADD COLUMN pinged_at TEXT;

-- Pushes held during quiet hours. Sent together when they end: one as itself, more as one summary.
CREATE TABLE push_later (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  token TEXT NOT NULL,
  sandbox INTEGER NOT NULL,
  payload TEXT NOT NULL,
  send_at TEXT NOT NULL
);
CREATE INDEX push_later_due ON push_later (send_at);

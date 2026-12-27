-- The website's Android "Notify me" box (pages.ts). Only the email and when it was left.
-- Emptied once the Android launch email goes out.
CREATE TABLE android_waitlist (
  email TEXT PRIMARY KEY,
  created_at TEXT NOT NULL
);

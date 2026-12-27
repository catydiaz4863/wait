-- Messages from the contact form on waitplanner.com/support (pages.ts).
CREATE TABLE support_message (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  first_name TEXT NOT NULL,
  last_name TEXT NOT NULL,
  email TEXT NOT NULL,
  topic TEXT NOT NULL,
  message TEXT NOT NULL,
  created_at TEXT NOT NULL
);
CREATE INDEX support_message_email ON support_message (email, created_at);

-- Big cards (Live Activities) the server starts on the lock screen while the app is
-- closed. The phone sends the next day's cards; each row is gone once its card ends.
-- See src/cards.ts.

-- Where to start cards on each phone (Apple's "push to start" address, one per phone).
CREATE TABLE card_token (
  token TEXT PRIMARY KEY,
  account_id TEXT NOT NULL,
  sandbox INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL
);
CREATE INDEX card_token_account ON card_token (account_id);

-- One card to start at fire_at (unix seconds). sent = 1 once it went out.
CREATE TABLE live_card (
  account_id TEXT NOT NULL,
  key TEXT NOT NULL,
  fire_at INTEGER NOT NULL,
  stale_at INTEGER NOT NULL,
  end_at INTEGER NOT NULL,
  attributes TEXT NOT NULL,
  state TEXT NOT NULL,
  sent INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (account_id, key)
);
CREATE INDEX live_card_due ON live_card (sent, fire_at);

-- "Share when I'm free": friends I picked see when I'm busy or free for the next week.
-- Only busy blocks (start and end), never what or where. Off until I turn it on.
-- See src/freetime.ts.

-- Who sees my free time: one row per friend I picked (account_id = me).
CREATE TABLE free_share (
  account_id TEXT NOT NULL,
  friend_id TEXT NOT NULL,
  PRIMARY KEY (account_id, friend_id)
);
CREATE INDEX free_share_friend ON free_share (friend_id);

-- My busy times for the coming week: [[start, end], …] in seconds since 1970.
-- Kept only while I share with someone; replaced each time my phone sends new ones.
CREATE TABLE busy_block (
  account_id TEXT PRIMARY KEY,
  blocks TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

-- The picture friends see next to my name: a small JPEG, base64. picture_rev goes up
-- with each change, so phones know to fetch it again.
ALTER TABLE account ADD COLUMN picture TEXT;
ALTER TABLE account ADD COLUMN picture_rev INTEGER NOT NULL DEFAULT 0;

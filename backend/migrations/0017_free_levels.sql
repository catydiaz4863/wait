-- Seeing time with friends (mock section 40). Friends see free and busy by default;
-- each person can pick a level per friend, turn it all off, or ask to see more.
-- See src/freetime.ts.

-- What a friend sees of me: 'none', 'busy' (free and busy), 'work' (+ "Work"/"School"
-- on my shifts), 'all' (+ names of plans I made in wait.; never phone calendar names).
-- temp_level/temp_until: "For 1 hour" from an ask, on top of level until that time.
ALTER TABLE free_share ADD COLUMN level TEXT NOT NULL DEFAULT 'busy';
ALTER TABLE free_share ADD COLUMN temp_level TEXT;
ALTER TABLE free_share ADD COLUMN temp_until TEXT;

-- "Friends see when I'm free" turned off: nobody sees anything, new friends included.
ALTER TABLE account ADD COLUMN free_off INTEGER NOT NULL DEFAULT 0;

-- "Angel wants to see your work schedule": one per pair, the latest. answer: NULL while
-- waiting, then 'hour' | 'always' | 'notnow' | 'decline' (the asker isn't told which).
CREATE TABLE free_ask (
  from_id TEXT NOT NULL,
  to_id TEXT NOT NULL,
  level TEXT NOT NULL,
  created_at TEXT NOT NULL,
  answer TEXT,
  answered_at TEXT,
  PRIMARY KEY (from_id, to_id)
);
CREATE INDEX free_ask_to ON free_ask (to_id);

-- Free and busy is now on between friends by default (anyone can turn it off).
INSERT OR IGNORE INTO free_share (account_id, friend_id, level) SELECT account_id, friend_id, 'busy' FROM friend;

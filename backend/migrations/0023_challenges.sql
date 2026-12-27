-- Habit challenges (challenges.ts, docs/CHALLENGES.md): friends keep a habit for a few
-- weeks, with friendly stakes. Weeks run Monday to Sunday in the host's time zone.

CREATE TABLE challenge (
  id TEXT PRIMARY KEY,               -- made by the host's phone
  host_id TEXT NOT NULL,
  title TEXT NOT NULL,               -- "Gym"
  emoji TEXT NOT NULL DEFAULT '',
  mode TEXT NOT NULL,                -- "goal", "most", "owe", "team"
  weeks INTEGER NOT NULL,            -- 1-12
  starts_on TEXT NOT NULL,           -- a Monday, YYYY-MM-DD, in tz
  tz TEXT NOT NULL,
  weekly_stake TEXT NOT NULL DEFAULT '',
  final_stake TEXT NOT NULL DEFAULT '',
  team_weeks INTEGER NOT NULL DEFAULT 0, -- team: weeks needed for the final treat
  photos INTEGER NOT NULL DEFAULT 0, -- 1: the host's plan covers proof photos for everyone
  state TEXT NOT NULL,               -- "on", "done", "cancelled"
  weeks_told INTEGER NOT NULL DEFAULT 0, -- weeks whose result was worked out and sent
  ended_at TEXT,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX challenge_state ON challenge (state);

-- Who's in it: "invited", "in", "declined", "left".
CREATE TABLE challenge_member (
  challenge_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  status TEXT NOT NULL,
  goal INTEGER NOT NULL DEFAULT 3,   -- days a week, 1-7
  habit TEXT NOT NULL DEFAULT '',    -- their own habit's name, if not the challenge's
  paused_week INTEGER,               -- the one week they paused (0-based), if any
  nudges_week INTEGER NOT NULL DEFAULT -1, -- the week their nudge count is for
  nudges INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL,
  PRIMARY KEY (challenge_id, account_id)
);
CREATE INDEX challenge_member_account ON challenge_member (account_id);

-- One row per person and day they did it. tags: JSON ["Leg day"].
CREATE TABLE challenge_check (
  challenge_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  day TEXT NOT NULL,                 -- YYYY-MM-DD
  tags TEXT NOT NULL DEFAULT '[]',
  photo_id TEXT,
  created_at TEXT NOT NULL,
  PRIMARY KEY (challenge_id, account_id, day)
);

-- Proof photos: small JPEGs, base64. Kept only while the challenge runs, plus 14 days,
-- except the (up to 6) the host keeps.
CREATE TABLE challenge_photo (
  id TEXT PRIMARY KEY,
  challenge_id TEXT NOT NULL,
  account_id TEXT NOT NULL,
  day TEXT NOT NULL,
  data TEXT NOT NULL,
  kept INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL
);
CREATE INDEX challenge_photo_challenge ON challenge_photo (challenge_id);

-- Reactions only, no chat: one emoji per person on each check-in.
CREATE TABLE challenge_reaction (
  challenge_id TEXT NOT NULL,
  owner_id TEXT NOT NULL,            -- whose check-in
  day TEXT NOT NULL,
  from_id TEXT NOT NULL,
  emoji TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (challenge_id, owner_id, day, from_id)
);

-- Each finished week (and the end, week = weeks) as it was worked out:
-- winners / losers are JSON lists of account ids; team: 1 when the team made it.
CREATE TABLE challenge_result (
  challenge_id TEXT NOT NULL,
  week INTEGER NOT NULL,
  winners TEXT NOT NULL,
  losers TEXT NOT NULL,
  team INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (challenge_id, week)
);

-- "Already paid up": someone who owed a stake settled it.
CREATE TABLE challenge_settle (
  challenge_id TEXT NOT NULL,
  week INTEGER NOT NULL,
  account_id TEXT NOT NULL,
  at TEXT NOT NULL,
  PRIMARY KEY (challenge_id, week, account_id)
);

-- Up to 2 challenge badges friends see next to my vibe ("Show my badges to friends", off
-- until turned on), as "gymRat,challenger". The phone works them out; the server only shows them.
ALTER TABLE account ADD COLUMN badges TEXT;

-- Google place searches per account per UTC day, so one person can't run up the bill.
CREATE TABLE place_use (
  account_id TEXT NOT NULL,
  day TEXT NOT NULL,
  calls INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (account_id, day)
);

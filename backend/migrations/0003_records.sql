-- Other kinds of things the app syncs besides items: lists and list entries
-- (and whatever comes next), stored as the JSON the app sends, like items.
-- Same rules: last write wins by updated_at, and `rev` drives pulling.

CREATE TABLE record (
  kind TEXT NOT NULL,          -- "list", "listEntry", ...
  id TEXT NOT NULL,
  data TEXT NOT NULL,
  updated_at TEXT NOT NULL,    -- ISO 8601 UTC with milliseconds; compared as text
  deleted_at TEXT,
  rev INTEGER NOT NULL,
  PRIMARY KEY (kind, id)
);
CREATE INDEX record_rev ON record (rev);

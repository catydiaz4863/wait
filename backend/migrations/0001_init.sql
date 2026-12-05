-- wait. backend schema. Items and events are stored as the JSON the app sends,
-- so new app fields never need a server migration. `rev` is a sync revision:
-- every sync that writes bumps it, and clients pull everything above their cursor.

CREATE TABLE item (
  id TEXT PRIMARY KEY,
  data TEXT NOT NULL,
  updated_at TEXT NOT NULL,   -- ISO 8601 UTC with milliseconds; compared as text
  deleted_at TEXT,
  rev INTEGER NOT NULL
);
CREATE INDEX item_rev ON item (rev);

CREATE TABLE item_event (
  id TEXT PRIMARY KEY,
  item_id TEXT NOT NULL,
  data TEXT NOT NULL,
  rev INTEGER NOT NULL
);
CREATE INDEX item_event_rev ON item_event (rev);
CREATE INDEX item_event_item ON item_event (item_id);

CREATE TABLE meta (
  key TEXT PRIMARY KEY,
  value INTEGER NOT NULL
);

-- Friend requests: typing someone's code asks them; they become friends only when
-- they accept. A "Not now" just removes the request.
CREATE TABLE friend_request (
  from_id TEXT NOT NULL,
  to_id TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (from_id, to_id)
);
CREATE INDEX friend_request_to ON friend_request (to_id);

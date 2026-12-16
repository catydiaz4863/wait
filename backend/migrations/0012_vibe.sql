-- "Friends can see my vibe" (Your wrap): off until I turn it on. Just the vibe's key
-- ("social", "home"…) and its label ("December"); nothing about what I did.
-- Cleared when I turn it off.
ALTER TABLE account ADD COLUMN vibe TEXT;
ALTER TABLE account ADD COLUMN vibe_label TEXT;

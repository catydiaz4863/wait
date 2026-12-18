-- 👋 Nudging a friend about something I asked them to do: at most 3 times per ask.
-- And "cancelled": I (the sender) dropped it, so it goes off their list too.
ALTER TABLE friend_ask ADD COLUMN nudges INTEGER NOT NULL DEFAULT 0;

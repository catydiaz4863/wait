-- 58: the host edits a plan after it's made. The last change ("Sat 7 PM → Sun 6 PM"),
-- and what each person had said before a new day or time asked them again.
ALTER TABLE plan ADD COLUMN last_change TEXT;
ALTER TABLE plan_member ADD COLUMN old_rsvp TEXT;

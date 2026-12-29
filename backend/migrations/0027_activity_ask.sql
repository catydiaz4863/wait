-- A to-do a friend sent (asks.ts), so tapping its line in the bell's history opens it.
ALTER TABLE activity ADD COLUMN ask_id TEXT;

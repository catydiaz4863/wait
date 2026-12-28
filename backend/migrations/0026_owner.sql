-- Who the owner is (reports, crash reports, support alerts, test mode, no limits).
-- It used to be "the oldest account", so deleting that account made the next oldest
-- person the owner. Now it's this one row, set once. Deleting the owner's account
-- leaves it pointing at nobody: then there's no owner until it's set again by hand:
--   npx wrangler d1 execute wait-db --remote --command "UPDATE app_owner SET account_id = '<id>'"
CREATE TABLE app_owner (
  only INTEGER PRIMARY KEY CHECK (only = 1),
  account_id TEXT NOT NULL
);
INSERT INTO app_owner (only, account_id) SELECT 1, id FROM account ORDER BY created_at, id LIMIT 1;

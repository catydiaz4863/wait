-- Paid tiers (tiers.ts). Free, Plus and Plus + Photos.

-- Accounts that always get everything, for free (the owner and anyone they add):
--   npx wrangler d1 execute wait-db --remote --command "UPDATE account SET comp = 1 WHERE id = '<account id>'"
ALTER TABLE account ADD COLUMN comp INTEGER NOT NULL DEFAULT 0;

-- What the chat used per account and UTC day, beyond dollars: messages on the smart
-- AI and photos read, so each tier's daily limits can be counted.
ALTER TABLE account_spend ADD COLUMN smart_calls INTEGER NOT NULL DEFAULT 0;
ALTER TABLE account_spend ADD COLUMN images INTEGER NOT NULL DEFAULT 0;

-- App Store subscriptions, as the phone last reported them (checked against Apple's
-- signature in appstore.ts). One row per subscription; renewals update expires_at.
CREATE TABLE subscription (
  original_transaction_id TEXT PRIMARY KEY,
  account_id TEXT NOT NULL,
  product_id TEXT NOT NULL,
  tier TEXT NOT NULL,             -- 'plus' or 'photos'
  expires_at TEXT NOT NULL,       -- ISO time
  environment TEXT NOT NULL,      -- 'Production' or 'Sandbox'
  revoked INTEGER NOT NULL DEFAULT 0,
  updated_at TEXT NOT NULL
);
CREATE INDEX subscription_account ON subscription (account_id);

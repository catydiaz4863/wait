-- "A new wait. is ready" (updates.ts). Each phone says which build it runs when it registers for
-- pushes, so a one-time notice can reach only phones on older builds (or builds from
-- before this, which never say). The newest tester build lives in meta ('latest_build').
ALTER TABLE push_token ADD COLUMN build INTEGER;

// The owner: Catalina's account. Sees reports, crash reports and support alerts, gets
// test mode and no daily limits. It's one saved row (app_owner), not "the oldest
// account", so deleting the owner's account never hands this to someone else.

/** The owner's account id, or null when there's none (the owner deleted their account). */
export async function ownerId(env: { DB: D1Database }): Promise<string | null> {
  const saved = await env.DB.prepare("SELECT account_id FROM app_owner WHERE only = 1").first<string>("account_id");
  if (saved !== null) return saved;
  // A brand-new server: the first account to exist becomes the owner, once.
  await env.DB.prepare(
    "INSERT OR IGNORE INTO app_owner (only, account_id) SELECT 1, id FROM account ORDER BY created_at, id LIMIT 1",
  ).run();
  return env.DB.prepare("SELECT account_id FROM app_owner WHERE only = 1").first<string>("account_id");
}

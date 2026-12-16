// Blocking someone.
//
//   POST /v1/friends/block   {id} → block them (auth)
//   POST /v1/friends/unblock {id} → unblock; doesn't make us friends again (auth)
//   POST /v1/friends/report  {id, reason, note?} → report them to us (auth). The app
//        usually blocks them too. We look at open reports with:
//        wrangler d1 execute wait-db --remote --command "SELECT * FROM report WHERE handled_at IS NULL"
//   (GET /v1/friends lists who I've blocked, as "blocked")
//
// Blocking: we're not friends anymore, any requests between us go, neither sees the
// other's free time, to-dos between us go, nudges between us stop, and I leave plans
// and lists that only the two of us share. Group ones stay, without nudges between us.
// They aren't told: to them my code just looks like it doesn't exist.

import { readJson, type FriendsEnv } from "./friends";

/** Either one blocked the other. */
export async function isBlocked(env: FriendsEnv, a: string, b: string): Promise<boolean> {
  return (await env.DB.prepare(
    "SELECT 1 AS yes FROM block WHERE (account_id = ?1 AND blocked_id = ?2) OR (account_id = ?2 AND blocked_id = ?1)",
  ).bind(a, b).first<number>("yes")) !== null;
}

/** I blocked them (as opposed to them blocking me). */
export async function iBlocked(env: FriendsEnv, me: string, them: string): Promise<boolean> {
  return (await env.DB.prepare("SELECT 1 AS yes FROM block WHERE account_id = ?1 AND blocked_id = ?2")
    .bind(me, them).first<number>("yes")) !== null;
}

export async function blockedBy(env: FriendsEnv, accountId: string): Promise<{ id: string; name: string | null }[]> {
  const rows = await env.DB.prepare(
    "SELECT a.id, a.name FROM block b JOIN account a ON a.id = b.blocked_id WHERE b.account_id = ?1 ORDER BY b.created_at",
  ).bind(accountId).all<{ id: string; name: string | null }>();
  return rows.results;
}

export async function block(request: Request, env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  const id = ((await readJson(request)) as { id?: unknown } | null)?.id;
  if (typeof id !== "string" || id === accountId) return Response.json({ error: "bad_request" }, { status: 400 });
  const exists = await env.DB.prepare("SELECT 1 AS yes FROM account WHERE id = ?1").bind(id).first<number>("yes");
  if (exists === null) return Response.json({ error: "not_found" }, { status: 404 });

  // Plans and lists only the two of us are on: I leave them.
  const pairs = await env.DB.prepare(
    `SELECT m.group_id FROM share_member m
     JOIN share_member o ON o.group_id = m.group_id AND o.account_id = ?2
     WHERE m.account_id = ?1 AND m.status <> 'declined'
       AND (SELECT COUNT(*) FROM share_member x WHERE x.group_id = m.group_id) = 2`,
  ).bind(accountId, id).all<{ group_id: string }>();

  const statements: D1PreparedStatement[] = [
    env.DB.prepare("INSERT INTO block (account_id, blocked_id, created_at) VALUES (?1, ?2, ?3) ON CONFLICT DO NOTHING")
      .bind(accountId, id, now.toISOString()),
    env.DB.prepare("DELETE FROM friend WHERE (account_id = ?1 AND friend_id = ?2) OR (account_id = ?2 AND friend_id = ?1)")
      .bind(accountId, id),
    env.DB.prepare("DELETE FROM friend_request WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)")
      .bind(accountId, id),
    env.DB.prepare("DELETE FROM free_share WHERE (account_id = ?1 AND friend_id = ?2) OR (account_id = ?2 AND friend_id = ?1)")
      .bind(accountId, id),
    env.DB.prepare("DELETE FROM friend_ask WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)")
      .bind(accountId, id),
    env.DB.prepare("DELETE FROM share_nudge WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)")
      .bind(accountId, id),
  ];
  if (pairs.results.length > 0) {
    const current = (await env.DB.prepare("SELECT value FROM meta WHERE key = 'rev'").first<number>("value")) ?? 0;
    const rev = current + 1;
    for (const { group_id } of pairs.results) {
      statements.push(
        env.DB.prepare("UPDATE share_member SET status = 'declined', updated_at = ?1, rev = ?2 WHERE group_id = ?3 AND account_id = ?4")
          .bind(now.toISOString(), rev, group_id, accountId),
        env.DB.prepare("UPDATE share_group SET rev = ?1 WHERE id = ?2").bind(rev, group_id),
      );
    }
    statements.push(env.DB.prepare(
      "INSERT INTO meta (key, value) VALUES ('rev', ?1) ON CONFLICT (key) DO UPDATE SET value = MAX(value, excluded.value)",
    ).bind(rev));
  }
  await env.DB.batch(statements);
  return Response.json({ ok: true, left: pairs.results.map((row) => row.group_id) });
}

const REASONS = new Set(["harassment", "spam", "inappropriate", "other"]);
/** A few a day is plenty; more is someone spamming the button. */
const MAX_REPORTS_A_DAY = 20;

export async function report(request: Request, env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  const body = (await readJson(request)) as { id?: unknown; reason?: unknown; note?: unknown } | null;
  const id = body?.id;
  const reason = body?.reason;
  if (typeof id !== "string" || id === accountId || typeof reason !== "string" || !REASONS.has(reason)) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const them = await env.DB.prepare("SELECT name, picture_rev FROM account WHERE id = ?1")
    .bind(id).first<{ name: string | null; picture_rev: number | null }>();
  if (!them) return Response.json({ error: "not_found" }, { status: 404 });
  const since = new Date(now.getTime() - 24 * 3600 * 1000).toISOString();
  const today = (await env.DB.prepare("SELECT COUNT(*) AS n FROM report WHERE reporter_id = ?1 AND created_at > ?2")
    .bind(accountId, since).first<number>("n")) ?? 0;
  if (today >= MAX_REPORTS_A_DAY) return Response.json({ error: "too_many" }, { status: 429 });
  const note = typeof body?.note === "string" ? body.note.trim().slice(0, 500) : "";
  await env.DB.prepare(
    `INSERT INTO report (id, reporter_id, reported_id, reason, note, reported_name, reported_picture_rev, created_at)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)`,
  ).bind(crypto.randomUUID(), accountId, id, reason, note || null, them.name, them.picture_rev ?? 0, now.toISOString()).run();
  return Response.json({ ok: true });
}

export async function unblock(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const id = ((await readJson(request)) as { id?: unknown } | null)?.id;
  if (typeof id !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  await env.DB.prepare("DELETE FROM block WHERE account_id = ?1 AND blocked_id = ?2").bind(accountId, id).run();
  return Response.json({ ok: true });
}

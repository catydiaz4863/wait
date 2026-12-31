// Blocking someone.
//
//   POST /v1/friends/block   {id} → block them (auth)
//   POST /v1/friends/unblock {id} → unblock; doesn't make us friends again (auth)
//   POST /v1/friends/report  {id, reason, note?} → report them to us (auth). The app
//        usually blocks them too. The owner (the first account) gets a push.
//   GET  /v1/reports         → open reports, for the owner only (Settings → Reports)
//   POST /v1/reports/handled {id, action?} → done with it; action "picture" or "name"
//        also removes the reported person's picture or name. Owner only.
//   (GET /v1/friends lists who I've blocked, as "blocked")
//
// Blocking (B1): the other person disappears as if they never existed. We part ways like
// unfriending (see partWays: whatever they host leaves my app, they come off whatever I
// host), and on things a third friend hosts we're hidden from each other. They aren't
// told: to them my code just looks like it doesn't exist.

import { readJson, type FriendsEnv } from "./friends";
import { sendPush, type PushSender } from "./push";
import { ownerId } from "./owner";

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

  await env.DB.batch([
    env.DB.prepare("INSERT INTO block (account_id, blocked_id, created_at) VALUES (?1, ?2, ?3) ON CONFLICT DO NOTHING")
      .bind(accountId, id, now.toISOString()),
    env.DB.prepare("DELETE FROM friend_request WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)")
      .bind(accountId, id),
  ]);
  const parted = await partWays(env, accountId, id, now);
  return Response.json({ ok: true, ...parted });
}

/** Everyone I blocked or who blocked me: hidden from each other on things a third friend hosts. */
export async function hiddenFor(env: FriendsEnv, accountId: string): Promise<Set<string>> {
  const rows = await env.DB.prepare(
    `SELECT blocked_id AS id FROM block WHERE account_id = ?1
     UNION SELECT account_id AS id FROM block WHERE blocked_id = ?1`,
  ).bind(accountId).all<{ id: string }>();
  return new Set(rows.results.map((row) => row.id));
}

/**
 * Unfriending or blocking (B1, B2, F2, F3): everything between us ends, and neither is told.
 * - We're not friends, and free time, to-dos, nudges and activity between us go.
 * - Whatever they host (a shared plan or list, an occasion, a challenge) leaves my app.
 * - Whatever I host: they're taken off it, and everyone else stays.
 * - Things a third friend hosts stay. After a block we're hidden from each other there.
 * Unblocking or becoming friends again brings none of it back.
 */
export async function partWays(
  env: FriendsEnv, me: string, them: string, now = new Date(),
): Promise<{ left: string[]; removed: string[] }> {
  const at = now.toISOString();
  const statements: D1PreparedStatement[] = [
    env.DB.prepare("DELETE FROM friend WHERE (account_id = ?1 AND friend_id = ?2) OR (account_id = ?2 AND friend_id = ?1)")
      .bind(me, them),
    env.DB.prepare("DELETE FROM free_share WHERE (account_id = ?1 AND friend_id = ?2) OR (account_id = ?2 AND friend_id = ?1)")
      .bind(me, them),
    env.DB.prepare("DELETE FROM friend_ask WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)")
      .bind(me, them),
    env.DB.prepare("DELETE FROM free_ask WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)")
      .bind(me, them),
    env.DB.prepare("DELETE FROM share_nudge WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)")
      .bind(me, them),
    // The bell's history: nothing from them stays with me, and nothing from me with them.
    env.DB.prepare("DELETE FROM activity WHERE (account_id = ?1 AND from_id = ?2) OR (account_id = ?2 AND from_id = ?1)")
      .bind(me, them),
  ];
  const left: string[] = [];
  const removed: string[] = [];
  /** Who comes off a thing both of us are on: me if they host it, them if I do. */
  const goes = (host: string, id: string): string | null => {
    if (host === them) { left.push(id); return me; }
    if (host === me) { removed.push(id); return them; }
    return null;
  };

  // Shared plans and lists. "removed" reads as cancelled to the one taken off, so it
  // leaves their phone (calendar too), and nobody else sees them on it anymore.
  const groups = await env.DB.prepare(
    `SELECT g.id, g.created_by FROM share_group g
     JOIN share_member a ON a.group_id = g.id AND a.account_id = ?1 AND a.status <> 'removed'
     JOIN share_member b ON b.group_id = g.id AND b.account_id = ?2 AND b.status <> 'removed'
     WHERE g.created_by IN (?1, ?2)`,
  ).bind(me, them).all<{ id: string; created_by: string }>();
  if (groups.results.length > 0) {
    const current = (await env.DB.prepare("SELECT value FROM meta WHERE key = 'rev'").first<number>("value")) ?? 0;
    const rev = current + 1;
    for (const group of groups.results) {
      const who = goes(group.created_by, group.id)!;
      statements.push(
        env.DB.prepare("UPDATE share_member SET status = 'removed', updated_at = ?1, rev = ?2 WHERE group_id = ?3 AND account_id = ?4")
          .bind(at, rev, group.id, who),
        env.DB.prepare("UPDATE share_group SET rev = ?1 WHERE id = ?2").bind(rev, group.id),
        // Their claims, ratings and comments on it go with them.
        env.DB.prepare(
          `DELETE FROM share_row WHERE group_id = ?1 AND kind IN ('claim', 'rating', 'comment')
           AND json_extract(data, '$.by') = ?2`,
        ).bind(group.id, who),
        env.DB.prepare("DELETE FROM share_nudge WHERE group_id = ?1 AND (from_id = ?2 OR to_id = ?2)").bind(group.id, who),
      );
    }
    statements.push(env.DB.prepare(
      "INSERT INTO meta (key, value) VALUES ('rev', ?1) ON CONFLICT (key) DO UPDATE SET value = MAX(value, excluded.value)",
    ).bind(rev));
  }

  // Occasions. removed = 2: taken off because we parted ways, so it leaves their calendar too.
  const plans = await env.DB.prepare(
    `SELECT p.id, p.host_id FROM plan p
     JOIN plan_member a ON a.plan_id = p.id AND a.account_id = ?1 AND a.removed = 0
     JOIN plan_member b ON b.plan_id = p.id AND b.account_id = ?2 AND b.removed = 0
     WHERE p.host_id IN (?1, ?2)`,
  ).bind(me, them).all<{ id: string; host_id: string }>();
  for (const plan of plans.results) {
    const who = goes(plan.host_id, plan.id)!;
    statements.push(
      env.DB.prepare("UPDATE plan_member SET removed = 2, rsvp = NULL WHERE plan_id = ?1 AND account_id = ?2").bind(plan.id, who),
      env.DB.prepare("DELETE FROM plan_vote WHERE plan_id = ?1 AND voter = ?2").bind(plan.id, `a:${who}`),
    );
  }

  // Challenges: off it, with their check-ins' photos and their reactions.
  const challenges = await env.DB.prepare(
    `SELECT c.id, c.host_id FROM challenge c
     JOIN challenge_member a ON a.challenge_id = c.id AND a.account_id = ?1 AND a.status IN ('in', 'invited')
     JOIN challenge_member b ON b.challenge_id = c.id AND b.account_id = ?2 AND b.status IN ('in', 'invited')
     WHERE c.host_id IN (?1, ?2)`,
  ).bind(me, them).all<{ id: string; host_id: string }>();
  for (const challenge of challenges.results) {
    const who = goes(challenge.host_id, challenge.id)!;
    statements.push(
      env.DB.prepare("UPDATE challenge_member SET status = 'removed', updated_at = ?3 WHERE challenge_id = ?1 AND account_id = ?2")
        .bind(challenge.id, who, at),
      env.DB.prepare("DELETE FROM challenge_photo WHERE challenge_id = ?1 AND account_id = ?2").bind(challenge.id, who),
      env.DB.prepare("UPDATE challenge_check SET photo_id = NULL WHERE challenge_id = ?1 AND account_id = ?2").bind(challenge.id, who),
      env.DB.prepare("DELETE FROM challenge_reaction WHERE challenge_id = ?1 AND (from_id = ?2 OR owner_id = ?2)").bind(challenge.id, who),
    );
  }

  await env.DB.batch(statements);
  return { left, removed };
}

const REASONS = new Set(["harassment", "spam", "inappropriate", "other"]);
/** A few a day is plenty; more is someone spamming the button. */
const MAX_REPORTS_A_DAY = 20;

const REASON_TITLES: Record<string, string> = {
  harassment: "Harassing or bullying",
  spam: "Spam or a stranger",
  inappropriate: "Inappropriate name or picture",
  other: "Something else",
};

export async function report(
  request: Request, env: FriendsEnv, accountId: string, now = new Date(), push: PushSender = sendPush,
): Promise<Response> {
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
  // Tell the owner, so it gets looked at within a few days (F8). No names in the push itself.
  const owner = await ownerId(env);
  if (owner && owner !== accountId) {
    try {
      await push(env, [owner], { title: "🚩 New report", body: `${REASON_TITLES[reason]}. Open Settings → Reports.` });
    } catch (error) {
      console.error("wait. report push failed", error instanceof Error ? error.message : "unknown");
    }
  }
  return Response.json({ ok: true });
}


/** Open reports, oldest first, for the owner. */
export async function listReports(env: FriendsEnv, accountId: string): Promise<Response> {
  if (accountId !== (await ownerId(env))) return Response.json({ error: "not_found" }, { status: 404 });
  const rows = await env.DB.prepare(
    `SELECT r.id, r.reason, r.note, r.created_at, r.reported_id, r.reported_name,
            a.name AS current_name, a.picture IS NOT NULL AS has_picture,
            (SELECT COUNT(*) FROM report o WHERE o.reported_id = r.reported_id) AS times
     FROM report r LEFT JOIN account a ON a.id = r.reported_id
     WHERE r.handled_at IS NULL ORDER BY r.created_at LIMIT 100`,
  ).all<{
    id: string; reason: string; note: string | null; created_at: string; reported_id: string;
    reported_name: string | null; current_name: string | null; has_picture: number; times: number;
  }>();
  return Response.json({
    reports: rows.results.map((row) => ({
      id: row.id,
      reason: row.reason,
      note: row.note,
      createdAt: row.created_at,
      reportedId: row.reported_id,
      nameThen: row.reported_name,
      nameNow: row.current_name,
      hasPicture: row.has_picture === 1,
      timesReported: row.times,
    })),
  });
}

/** Done with a report; can also take down their picture or name. */
export async function handleReport(request: Request, env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  if (accountId !== (await ownerId(env))) return Response.json({ error: "not_found" }, { status: 404 });
  const body = (await readJson(request)) as { id?: unknown; action?: unknown } | null;
  const action = body?.action ?? "none";
  if (typeof body?.id !== "string" || !["none", "picture", "name"].includes(action as string)) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const reported = await env.DB.prepare("SELECT reported_id FROM report WHERE id = ?1").bind(body.id).first<string>("reported_id");
  if (!reported) return Response.json({ error: "not_found" }, { status: 404 });
  const statements = [
    env.DB.prepare("UPDATE report SET handled_at = ?1 WHERE id = ?2").bind(now.toISOString(), body.id),
  ];
  if (action === "picture") {
    statements.push(env.DB.prepare("UPDATE account SET picture = NULL, picture_rev = picture_rev + 1 WHERE id = ?1").bind(reported));
  } else if (action === "name") {
    statements.push(env.DB.prepare("UPDATE account SET name = NULL WHERE id = ?1").bind(reported));
  }
  await env.DB.batch(statements);
  return Response.json({ ok: true });
}

export async function unblock(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const id = ((await readJson(request)) as { id?: unknown } | null)?.id;
  if (typeof id !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  await env.DB.prepare("DELETE FROM block WHERE account_id = ?1 AND blocked_id = ?2").bind(accountId, id).run();
  return Response.json({ ok: true });
}

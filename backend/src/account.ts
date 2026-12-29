// The account beyond signing in (auth.ts): what deleting it takes from friends, and my
// settings for a new phone.
//
//   GET /v1/account/losing → { plans, challenges, lists: [{ title, people }], plus }   (auth)
//       What the delete screen lists (S6): things I host that other people are on, which
//       go for everyone, and whether I pay for Plus (Apple keeps billing until I cancel).
//   GET /v1/settings       → { data, updatedAt } or { data: null }                    (auth)
//   PUT /v1/settings       → { data, updatedAt } → saved when newer than what's here   (auth)
//       My settings (theme, how I plan, notification style, quiet hours…) so a new phone
//       gets them (S2). `data` is the phone's own property list, base64: the server never
//       reads it.
//
// Right before an account is deleted, everyone on what it hosted is told (O3, S6):
// "Cat deleted their account, so Brunch is cancelled."

import { sendPush, type PushEnv, type PushSender } from "./push";
import { titleOf } from "./shares";

export interface AccountEnv extends PushEnv {
  DB: D1Database;
}

/** The largest settings copy kept (base64 characters). */
export const MAX_SETTINGS = 200_000;

export type Losing = { title: string; people: number };

type Hosted = { kind: "plan" | "challenge" | "list"; id: string; title: string; others: string[] };

/** Plans, challenges and shared lists I host that someone else is on. */
async function hosted(env: AccountEnv, accountId: string): Promise<Hosted[]> {
  const [plans, challenges, lists] = await Promise.all([
    env.DB.prepare(
      `SELECT p.id, p.title, p.emoji, m.account_id FROM plan p
       JOIN plan_member m ON m.plan_id = p.id AND m.account_id != ?1 AND m.removed = 0
       WHERE p.host_id = ?1 AND p.state != 'cancelled'`,
    ).bind(accountId).all<{ id: string; title: string; emoji: string; account_id: string }>(),
    env.DB.prepare(
      `SELECT c.id, c.title, c.emoji, m.account_id FROM challenge c
       JOIN challenge_member m ON m.challenge_id = c.id AND m.account_id != ?1 AND m.status IN ('in', 'invited')
       WHERE c.host_id = ?1`,
    ).bind(accountId).all<{ id: string; title: string; emoji: string; account_id: string }>(),
    env.DB.prepare(
      `SELECT g.id, r.data, m.account_id FROM share_group g
       JOIN share_member m ON m.group_id = g.id AND m.account_id != ?1 AND m.status IN ('going', 'invited')
       LEFT JOIN share_row r ON r.group_id = g.id AND r.id = g.id AND r.kind = 'list'
       WHERE g.created_by = ?1 AND g.kind = 'list' AND g.deleted_at IS NULL`,
    ).bind(accountId).all<{ id: string; data: string | null; account_id: string }>(),
  ]);
  const byId = new Map<string, Hosted>();
  const add = (kind: Hosted["kind"], id: string, title: string, other: string) => {
    const key = `${kind}:${id}`;
    const entry = byId.get(key) ?? { kind, id, title, others: [] };
    if (!entry.others.includes(other)) entry.others.push(other);
    byId.set(key, entry);
  };
  const named = (emoji: string, title: string) => (emoji ? `${emoji} ${title}` : title);
  for (const row of plans.results) add("plan", row.id, named(row.emoji, row.title), row.account_id);
  for (const row of challenges.results) add("challenge", row.id, named(row.emoji, row.title), row.account_id);
  for (const row of lists.results) {
    let title: string | null = null;
    try {
      title = row.data ? titleOf(JSON.parse(row.data)) : null;
    } catch {
      title = null;
    }
    add("list", row.id, title ?? "A shared list", row.account_id);
  }
  return [...byId.values()];
}

/** GET /v1/account/losing: what the delete screen lists. */
export async function accountLosing(env: AccountEnv, accountId: string, now = new Date()): Promise<Response> {
  const things = await hosted(env, accountId);
  const of = (kind: Hosted["kind"]): Losing[] =>
    things.filter((t) => t.kind === kind).map((t) => ({ title: t.title, people: t.others.length }));
  const paid = await env.DB.prepare(
    "SELECT COUNT(*) AS n FROM subscription WHERE account_id = ?1 AND revoked = 0 AND expires_at > ?2",
  ).bind(accountId, now.toISOString()).first<number>("n");
  return Response.json({ plans: of("plan"), challenges: of("challenge"), lists: of("list"), plus: (paid ?? 0) > 0 });
}

/** Tells everyone on what I host that it's gone. Never throws: the delete goes ahead either way. */
export async function tellBeforeDelete(env: AccountEnv, accountId: string, push: PushSender = sendPush): Promise<void> {
  try {
    const name = (await env.DB.prepare("SELECT name FROM account WHERE id = ?1").bind(accountId)
      .first<string | null>("name"))?.trim() || "Someone";
    const things = await hosted(env, accountId);
    for (const thing of things) {
      const what = thing.kind === "list" ? "is gone" : "is cancelled";
      await push(env, thing.others, {
        title: `${thing.title} ${what}`,
        body: `${name} deleted their account, so ${thing.title} ${what} for everyone.`,
        // Not about anything that will still exist, so no tap target and nothing in Activity to open.
        activity: false,
      });
    }
  } catch (error) {
    console.error("wait. delete notices failed", error);
  }
}

// MARK: - Settings (S2)

export async function getSettings(env: AccountEnv, accountId: string): Promise<Response> {
  const row = await env.DB.prepare("SELECT data, updated_at FROM account_settings WHERE account_id = ?1")
    .bind(accountId).first<{ data: string; updated_at: string }>();
  return Response.json(row ? { data: row.data, updatedAt: row.updated_at } : { data: null });
}

export async function putSettings(request: Request, env: AccountEnv, accountId: string): Promise<Response> {
  let body: { data?: unknown; updatedAt?: unknown };
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const data = body.data;
  const updatedAt = typeof body.updatedAt === "string" ? new Date(body.updatedAt) : null;
  if (typeof data !== "string" || data.length === 0 || data.length > MAX_SETTINGS || !/^[A-Za-z0-9+/=]+$/.test(data)
      || !updatedAt || Number.isNaN(updatedAt.getTime())) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  // A phone whose clock is far ahead can't lock the others out.
  const at = new Date(Math.min(updatedAt.getTime(), Date.now() + 5 * 60_000)).toISOString();
  await env.DB.prepare(
    `INSERT INTO account_settings (account_id, data, updated_at) VALUES (?1, ?2, ?3)
     ON CONFLICT (account_id) DO UPDATE SET data = excluded.data, updated_at = excluded.updated_at
     WHERE excluded.updated_at > account_settings.updated_at`,
  ).bind(accountId, data, at).run();
  return getSettings(env, accountId);
}

export function accountDeletes(env: AccountEnv, accountId: string): D1PreparedStatement[] {
  return [env.DB.prepare("DELETE FROM account_settings WHERE account_id = ?1").bind(accountId)];
}

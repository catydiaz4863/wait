// The bell's activity history: like Instagram's, everything that happened, newest first.
//
//   GET /v1/activity → { items: [{ id, at, title, body, groupId?, planId?, askId?, from?, mine }] }   (auth)
//
// Every push about a friend's action is saved here too (push.ts), so it's there even with
// notifications off or on another phone. A few of my own steps are saved as well ("You
// joined Gym"), so saying yes never goes nowhere. Kept 30 days, then erased.

import type { PushMessage } from "./push";

export interface ActivityEnv {
  DB: D1Database;
}

export const ACTIVITY_DAYS = 30;
/** The most one list returns. */
export const ACTIVITY_MAX = 300;

export type ActivityItem = {
  id: string;
  at: string;
  title: string;
  body: string;
  groupId?: string;
  planId?: string;
  /** A to-do a friend sent: its id on my phone. */
  askId?: string;
  from?: { id: string; name: string };
  mine: boolean;
};

type Row = {
  id: string; at: string; title: string; body: string; group_id: string | null; plan_id: string | null;
  ask_id: string | null; from_id: string | null; from_name: string | null; mine: number;
};

/** A push worth keeping: about something (a challenge, list, event or plan) or from a friend.
 *  Not owner alerts, and not "a new wait. is ready". */
export function keepsActivity(message: PushMessage): boolean {
  if (message.activity === false || message.opens) return false;
  return Boolean(message.groupId || message.planId || message.askId || message.from);
}

/** Saves one line for each of these people. Never throws: the history is a bonus. */
export async function recordActivity(
  env: ActivityEnv, accountIds: string[], message: PushMessage, options: { mine?: boolean; now?: Date } = {},
): Promise<void> {
  const ids = [...new Set(accountIds)].filter(Boolean);
  if (ids.length === 0) return;
  const at = (options.now ?? new Date()).toISOString();
  try {
    await env.DB.batch(ids.map((accountId) => env.DB.prepare(
      `INSERT INTO activity (id, account_id, at, title, body, group_id, plan_id, from_id, from_name, mine, ask_id)
       VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)`,
    ).bind(crypto.randomUUID(), accountId, at, message.title.slice(0, 120), message.body.slice(0, 300),
      message.groupId ?? null, message.planId ?? null, message.from?.id ?? null,
      message.from?.name.slice(0, 40) ?? null, options.mine ? 1 : 0, message.askId ?? null)));
  } catch (error) {
    console.error("wait. activity failed", error);
  }
}

/** My own step, in my history only: "You joined Gym". */
export function recordMine(env: ActivityEnv, accountId: string, message: PushMessage, now = new Date()): Promise<void> {
  return recordActivity(env, [accountId], message, { mine: true, now });
}

export async function listActivity(env: ActivityEnv, accountId: string, now = new Date()): Promise<Response> {
  const cutoff = new Date(now.getTime() - ACTIVITY_DAYS * 86_400_000).toISOString();
  await env.DB.prepare("DELETE FROM activity WHERE account_id = ?1 AND at < ?2").bind(accountId, cutoff).run();
  // Not from someone I've blocked since.
  const rows = await env.DB.prepare(
    `SELECT id, at, title, body, group_id, plan_id, ask_id, from_id, from_name, mine FROM activity a
     WHERE account_id = ?1 AND at >= ?2
       AND (from_id IS NULL OR NOT EXISTS (SELECT 1 FROM block b WHERE b.account_id = ?1 AND b.blocked_id = a.from_id))
     ORDER BY at DESC, id LIMIT ?3`,
  ).bind(accountId, cutoff, ACTIVITY_MAX).all<Row>();
  const items: ActivityItem[] = rows.results.map((row) => ({
    id: row.id,
    at: row.at,
    title: row.title,
    body: row.body,
    ...(row.group_id ? { groupId: row.group_id } : {}),
    ...(row.plan_id ? { planId: row.plan_id } : {}),
    ...(row.ask_id ? { askId: row.ask_id } : {}),
    ...(row.from_id ? { from: { id: row.from_id, name: row.from_name ?? "" } } : {}),
    mine: row.mine === 1,
  }));
  return Response.json({ items });
}

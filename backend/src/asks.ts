// Asking a friend to do something: "remind Angel to call the landlord".
// It's their to-do, not mine: nothing goes on my calendar. The person receiving
// decides, per friend, whether it goes straight on their list or comes as an ask.
//
//   GET  /v1/asks                → {toMe, fromMe}                                  (auth)
//   POST /v1/asks                {id, to, title, startsAt?, precision} → {state}   (auth)
//   POST /v1/asks/answer         {id, answer: add|decline|done|removed}            (auth)
//   POST /v1/asks/nudge          {id, just?} → 👋 them about it, MAX_NUDGES in all  (auth, sender)
//   POST /v1/asks/drop           {id} → I don't need it anymore: off their list too  (auth, sender)
//   POST /v1/friends/trust       {id, straightOn} → what that friend sends me goes straight on, or not (auth)
//
// Only friends can send. At most MAX_OPEN open ones from one person to another.
// Finished ones are kept a couple of weeks so both phones see how it ended.

import { areFriends, nameOf, readJson, type FriendsEnv } from "./friends";
import { sendPush, type PushSender } from "./push";

/** Open asks (waiting or on their list) one person can have with another. */
export const MAX_OPEN = 5;
/** 👋 nudges per ask, in all: enough to remind, not to pester. */
export const MAX_NUDGES = 3;
/** Finished ones (done, declined, removed, cancelled) are dropped after this many days. */
const KEEP_DAYS = 14;
const PRECISIONS = ["none", "day", "exact"] as const;
type Precision = (typeof PRECISIONS)[number];
/** cancelled: the sender dropped it. removed: the person it was for dropped it. */
export type AskState = "asked" | "added" | "declined" | "done" | "removed" | "cancelled";

type AskRow = {
  id: string; from_id: string; to_id: string; title: string; starts_at: string | null;
  precision: Precision; state: AskState; updated_at: string; nudges: number;
};

export type NewAsk = { id: string; to: string; title: string; startsAt: string | null; precision: Precision };

export function parseAsk(body: unknown): NewAsk | null {
  if (!body || typeof body !== "object") return null;
  const b = body as Record<string, unknown>;
  if (typeof b.id !== "string" || !/^[A-Za-z0-9-]{8,64}$/.test(b.id)) return null;
  if (typeof b.to !== "string" || b.to.length === 0 || b.to.length > 64) return null;
  const title = typeof b.title === "string" ? b.title.replace(/[\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim() : "";
  if (title.length < 1 || title.length > 120) return null;
  const precision = PRECISIONS.includes(b.precision as Precision) ? (b.precision as Precision) : "none";
  let startsAt: string | null = null;
  if (precision !== "none") {
    if (typeof b.startsAt !== "string" || Number.isNaN(Date.parse(b.startsAt))) return null;
    startsAt = new Date(b.startsAt).toISOString();
  }
  return { id: b.id, to: b.to, title, startsAt, precision };
}

/** Does `owner` let `friend` put things straight on their list? */
async function letsStraightOn(env: FriendsEnv, owner: string, friend: string): Promise<boolean> {
  const value = await env.DB.prepare("SELECT straight_on FROM friend WHERE account_id = ?1 AND friend_id = ?2")
    .bind(owner, friend).first<number>("straight_on");
  return value === 1;
}

export async function sendAsk(
  request: Request, env: FriendsEnv, accountId: string, push: PushSender = sendPush, now = new Date(),
): Promise<Response> {
  const ask = parseAsk(await readJson(request));
  if (!ask) return Response.json({ error: "bad_request" }, { status: 400 });
  if (ask.to === accountId || !(await areFriends(env, accountId, ask.to))) {
    return Response.json({ error: "not_friends" }, { status: 403 });
  }
  const existing = await env.DB.prepare("SELECT from_id, state FROM friend_ask WHERE id = ?1")
    .bind(ask.id).first<{ from_id: string; state: AskState }>();
  if (existing) {
    // Sent twice (a retry): same answer. Someone else's id: no.
    if (existing.from_id !== accountId) return Response.json({ error: "bad_request" }, { status: 400 });
    return Response.json({ state: existing.state });
  }
  const open = await env.DB.prepare(
    "SELECT COUNT(*) AS n FROM friend_ask WHERE from_id = ?1 AND to_id = ?2 AND state IN ('asked', 'added')",
  ).bind(accountId, ask.to).first<number>("n");
  if ((open ?? 0) >= MAX_OPEN) return Response.json({ error: "too_many" }, { status: 429 });

  const state: AskState = (await letsStraightOn(env, ask.to, accountId)) ? "added" : "asked";
  const at = now.toISOString();
  await env.DB.prepare(
    `INSERT INTO friend_ask (id, from_id, to_id, title, starts_at, precision, state, created_at, updated_at)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?8)`,
  ).bind(ask.id, accountId, ask.to, ask.title, ask.startsAt, ask.precision, state, at).run();
  const name = await nameOf(env, accountId);
  const from = { id: accountId, name };
  await push(env, [ask.to], state === "added"
    ? { title: `${name} added to your list ✅`, body: ask.title, from, askId: ask.id }
    : { title: `${name} asked you something 👋`, body: ask.title, from, askId: ask.id });
  return Response.json({ state });
}

/** What the person it was sent to says. Only they can answer; each step only goes forward. */
export async function answerAsk(
  request: Request, env: FriendsEnv, accountId: string, push: PushSender = sendPush, now = new Date(),
): Promise<Response> {
  const body = (await readJson(request)) as { id?: unknown; answer?: unknown } | null;
  const answers: Record<string, { from: AskState[]; to: AskState }> = {
    add: { from: ["asked"], to: "added" },
    decline: { from: ["asked"], to: "declined" },
    done: { from: ["asked", "added"], to: "done" },
    removed: { from: ["added"], to: "removed" },
  };
  const rule = typeof body?.answer === "string" ? answers[body.answer] : undefined;
  if (typeof body?.id !== "string" || !rule) return Response.json({ error: "bad_request" }, { status: 400 });
  const ask = await env.DB.prepare("SELECT from_id, title, state FROM friend_ask WHERE id = ?1 AND to_id = ?2")
    .bind(body.id, accountId).first<{ from_id: string; title: string; state: AskState }>();
  if (!ask) return Response.json({ error: "not_found" }, { status: 404 });
  if (ask.state === rule.to) return Response.json({ state: ask.state });
  if (!rule.from.includes(ask.state)) return Response.json({ error: "too_late", state: ask.state }, { status: 409 });
  await env.DB.prepare("UPDATE friend_ask SET state = ?1, updated_at = ?2 WHERE id = ?3")
    .bind(rule.to, now.toISOString(), body.id).run();
  // The sender hears once how it went: accepted, done, a no, or accepted and then dropped.
  const name = await nameOf(env, accountId);
  const from = { id: accountId, name };
  const told: Record<string, { title: string; body: string } | undefined> = {
    added: { title: `${name} accepted 👍`, body: `${ask.title} · ${name} will plan it` },
    done: { title: `${name} did it ✅`, body: ask.title },
    declined: { title: `${name} said no 🙅`, body: ask.title },
    removed: { title: `${name} accepted, then dropped it 🚫`, body: `${ask.title} · it won't get done` },
  };
  const message = told[rule.to];
  if (message) await push(env, [ask.from_id], { ...message, from });
  return Response.json({ state: rule.to });
}

export async function listAsks(env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  const cutoff = new Date(now.getTime() - KEEP_DAYS * 86_400_000).toISOString();
  await env.DB.prepare(
    "DELETE FROM friend_ask WHERE (from_id = ?1 OR to_id = ?1) AND state IN ('declined', 'done', 'removed', 'cancelled') AND updated_at < ?2",
  ).bind(accountId, cutoff).run();
  const rows = await env.DB.prepare(
    `SELECT k.id, k.from_id, k.to_id, k.title, k.starts_at, k.precision, k.state, k.created_at, k.updated_at, k.nudges,
            f.name AS from_name, t.name AS to_name
     FROM friend_ask k LEFT JOIN account f ON f.id = k.from_id LEFT JOIN account t ON t.id = k.to_id
     WHERE k.from_id = ?1 OR k.to_id = ?1 ORDER BY k.created_at`,
  ).bind(accountId).all<AskRow & { created_at: string; from_name: string | null; to_name: string | null }>();
  const shape = (row: AskRow & { created_at: string }, person: string, name: string | null) => ({
    id: row.id, person, name: name ?? "A friend", title: row.title, startsAt: row.starts_at,
    precision: row.precision, state: row.state, createdAt: row.created_at, updatedAt: row.updated_at, nudges: row.nudges ?? 0,
  });
  return Response.json({
    toMe: rows.results.filter((r) => r.to_id === accountId).map((r) => shape(r, r.from_id, r.from_name)),
    fromMe: rows.results.filter((r) => r.from_id === accountId).map((r) => shape(r, r.to_id, r.to_name)),
  });
}

/** What a 👋 says: about the ask, or just a wave. The phone shows the same words first. */
export function nudgeText(title: string, state: AskState, just: boolean): string {
  if (just) return "👋";
  return state === "asked" ? `Did you see my request: ${title}?` : `Any news on: ${title}?`;
}

/** 👋 the person I asked, while it's open: MAX_NUDGES times in all. Only the sender. */
export async function nudgeAsk(
  request: Request, env: FriendsEnv, accountId: string, push: PushSender = sendPush, now = new Date(),
): Promise<Response> {
  const body = (await readJson(request)) as { id?: unknown; just?: unknown } | null;
  if (typeof body?.id !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  const ask = await env.DB.prepare("SELECT to_id, title, state, nudges FROM friend_ask WHERE id = ?1 AND from_id = ?2")
    .bind(body.id, accountId).first<{ to_id: string; title: string; state: AskState; nudges: number }>();
  if (!ask) return Response.json({ error: "not_found" }, { status: 404 });
  if (ask.state !== "asked" && ask.state !== "added") return Response.json({ error: "too_late", state: ask.state }, { status: 409 });
  if (!(await areFriends(env, accountId, ask.to_id))) return Response.json({ error: "not_friends" }, { status: 403 });
  if (ask.nudges >= MAX_NUDGES) return Response.json({ error: "no_nudges_left", nudges: ask.nudges }, { status: 429 });
  // Counted first, so two taps at once can't go over.
  const counted = await env.DB.prepare(
    "UPDATE friend_ask SET nudges = nudges + 1, updated_at = ?1 WHERE id = ?2 AND nudges < ?3",
  ).bind(now.toISOString(), body.id, MAX_NUDGES).run();
  if ((counted.meta?.changes ?? 0) === 0) return Response.json({ error: "no_nudges_left", nudges: MAX_NUDGES }, { status: 429 });
  const name = await nameOf(env, accountId);
  await push(env, [ask.to_id], {
    title: `${name} 👋`, body: nudgeText(ask.title, ask.state, body.just === true), from: { id: accountId, name },
    askId: body.id,
  });
  return Response.json({ nudges: ask.nudges + 1 });
}

/** I don't need it anymore: it's off their list too, quietly. Only the sender, while it's open. */
export async function dropAsk(request: Request, env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  const body = (await readJson(request)) as { id?: unknown } | null;
  if (typeof body?.id !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  const ask = await env.DB.prepare("SELECT state FROM friend_ask WHERE id = ?1 AND from_id = ?2")
    .bind(body.id, accountId).first<{ state: AskState }>();
  if (!ask) return Response.json({ error: "not_found" }, { status: 404 });
  if (ask.state === "cancelled") return Response.json({ state: "cancelled" });
  if (ask.state !== "asked" && ask.state !== "added") return Response.json({ error: "too_late", state: ask.state }, { status: 409 });
  await env.DB.prepare("UPDATE friend_ask SET state = 'cancelled', updated_at = ?1 WHERE id = ?2")
    .bind(now.toISOString(), body.id).run();
  return Response.json({ state: "cancelled" });
}

/** Whether what this friend sends me goes straight on my list. */
export async function setTrust(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const body = (await readJson(request)) as { id?: unknown; straightOn?: unknown } | null;
  if (typeof body?.id !== "string" || typeof body.straightOn !== "boolean") {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const result = await env.DB.prepare("UPDATE friend SET straight_on = ?1 WHERE account_id = ?2 AND friend_id = ?3")
    .bind(body.straightOn ? 1 : 0, accountId, body.id).run();
  if ((result.meta?.changes ?? 0) === 0) return Response.json({ error: "not_friends" }, { status: 404 });
  return Response.json({ ok: true, straightOn: body.straightOn });
}

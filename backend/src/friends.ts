// Friends. People add each other with a friend code; no phone numbers or contacts.
// Being friends shares nothing by itself: see shares.ts.
//
//   GET  /v1/friends          → {me: {name, code}, friends (with straightOn), requests, sent} (auth)
//   POST /v1/friends/name     {name} → the name friends see                 (auth)
//   POST /v1/friends/add      {code} → {requested: {id, name}} or {friend}  (auth)
//   POST /v1/friends/accept   {id}   → {friend: {id, name}}                 (auth)
//   POST /v1/friends/decline  {id}   → their request goes away, quietly     (auth)
//   POST /v1/friends/remove   {id}   → unfriend, or take back my request    (auth)
//
// A code sends a request; they're friends once the other person accepts. If both
// typed each other's code, that counts as accepting.

import { blockedBy, iBlocked, isBlocked } from "./block";
import { defaultShares, freeState } from "./freetime";
import { sendPush, type PushEnv, type PushSender } from "./push";

export interface FriendsEnv extends PushEnv {
  DB: D1Database;
}

/** No 0/O, 1/I/L: easy to read out loud and type. */
const ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
const CODE_LENGTH = 6;
/** Codes one account can try per day, so codes can't be guessed. */
export const DAILY_TRIES = 15;
const MAX_FRIENDS = 200;
/** Requests one person can have waiting on others. */
const MAX_PENDING = 30;

export function makeCode(random: (n: number) => Uint8Array = (n) => crypto.getRandomValues(new Uint8Array(n))): string {
  // 31 letters: reject bytes past the last full multiple so every letter is equally likely.
  const out: string[] = [];
  while (out.length < CODE_LENGTH) {
    for (const byte of random(CODE_LENGTH * 2)) {
      if (byte < 248 && out.length < CODE_LENGTH) out.push(ALPHABET[byte % ALPHABET.length]);
    }
  }
  return out.join("");
}

/** "k7m-4qx", "K7M 4QX" → "K7M4QX"; nil if it can't be a code. */
export function normalizeCode(text: unknown): string | null {
  if (typeof text !== "string") return null;
  const code = text.toUpperCase().replace(/[^A-Z0-9]/g, "");
  if (code.length !== CODE_LENGTH) return null;
  return [...code].every((char) => ALPHABET.includes(char)) ? code : null;
}

/** Shown as "K7M-4QX". */
export function displayCode(code: string): string {
  return `${code.slice(0, 3)}-${code.slice(3)}`;
}

export function cleanName(text: unknown): string | null {
  if (typeof text !== "string") return null;
  const name = text.replace(/[\u0000-\u001f\u007f]/g, "").replace(/\s+/g, " ").trim();
  return name.length >= 1 && name.length <= 30 ? name : null;
}

export async function friendsOf(env: FriendsEnv, accountId: string): Promise<{ id: string; name: string | null }[]> {
  const rows = await env.DB.prepare(
    `SELECT a.id, a.name FROM friend f JOIN account a ON a.id = f.friend_id
     WHERE f.account_id = ?1 ORDER BY f.created_at`,
  ).bind(accountId).all<{ id: string; name: string | null }>();
  return rows.results;
}

export async function areFriends(env: FriendsEnv, a: string, b: string): Promise<boolean> {
  const row = await env.DB.prepare("SELECT 1 AS yes FROM friend WHERE account_id = ?1 AND friend_id = ?2")
    .bind(a, b).first<number>("yes");
  return row !== null;
}

export async function nameOf(env: FriendsEnv, accountId: string): Promise<string> {
  const name = await env.DB.prepare("SELECT name FROM account WHERE id = ?1").bind(accountId).first<string | null>("name");
  return name ?? "A friend";
}

// MARK: - Routes

export async function listFriends(env: FriendsEnv, accountId: string): Promise<Response> {
  const me = await env.DB.prepare("SELECT name, friend_code, picture_rev FROM account WHERE id = ?1")
    .bind(accountId).first<{ name: string | null; friend_code: string | null; picture_rev: number | null }>();
  if (!me) return Response.json({ error: "no_account" }, { status: 400 });
  let code = me.friend_code;
  for (let attempt = 0; !code && attempt < 5; attempt++) {
    const fresh = makeCode();
    // Another account could have it already: the unique index says no, and we try another.
    const result = await env.DB.prepare(
      "UPDATE account SET friend_code = ?1 WHERE id = ?2 AND friend_code IS NULL AND NOT EXISTS (SELECT 1 FROM account WHERE friend_code = ?1)",
    ).bind(fresh, accountId).run();
    if ((result.meta?.changes ?? 0) > 0) code = fresh;
  }
  if (!code) return Response.json({ error: "server_error" }, { status: 500 });
  const requests = await env.DB.prepare(
    `SELECT a.id, a.name FROM friend_request r JOIN account a ON a.id = r.from_id WHERE r.to_id = ?1 ORDER BY r.created_at`,
  ).bind(accountId).all<{ id: string; name: string | null }>();
  const sent = await env.DB.prepare(
    `SELECT a.id, a.name FROM friend_request r JOIN account a ON a.id = r.to_id WHERE r.from_id = ?1 ORDER BY r.created_at`,
  ).bind(accountId).all<{ id: string; name: string | null }>();
  // straightOn: what that friend sends me goes straight on my list. letsMeAdd: the same,
  // their setting for me, so my send card can say what will happen (see asks.ts).
  const friends = await env.DB.prepare(
    `SELECT a.id, a.name, f.straight_on, a.picture_rev, a.vibe, a.vibe_label, a.badges,
            (SELECT g.straight_on FROM friend g WHERE g.account_id = f.friend_id AND g.friend_id = f.account_id) AS lets_me
     FROM friend f JOIN account a ON a.id = f.friend_id
     WHERE f.account_id = ?1 ORDER BY f.created_at`,
  ).bind(accountId).all<{
    id: string; name: string | null; straight_on: number; lets_me: number | null; picture_rev: number | null;
    vibe: string | null; vibe_label: string | null; badges: string | null;
  }>();
  const free = await freeState(env, accountId);
  return Response.json({
    me: { name: me.name, code: displayCode(code), pictureRev: me.picture_rev ?? 0, freeOff: free.off },
    // freeLevel: what they let me see now. myFreeLevel: what I let them see now (myFreeAlways
    // without a "For 1 hour", myFreeUntil when that ends). sharesFree/iShareFree: either isn't none.
    friends: friends.results.map((f) => {
      const theirs = free.theirs.get(f.id) ?? "none";
      const mine = free.mine.get(f.id) ?? { level: "none", always: "none", until: null };
      return {
      id: f.id, name: f.name, straightOn: f.straight_on === 1, letsMeAdd: f.lets_me === 1,
      pictureRev: f.picture_rev ?? 0, sharesFree: theirs !== "none", iShareFree: mine.level !== "none",
      freeLevel: theirs, myFreeLevel: mine.level, myFreeAlways: mine.always, ...(mine.until ? { myFreeUntil: mine.until } : {}),
      // Only when they turned on "Friends can see my vibe".
      ...(f.vibe ? { vibe: f.vibe, vibeLabel: f.vibe_label ?? "" } : {}),
      // Only when they turned on "Show my badges to friends".
      ...(f.badges ? { badges: f.badges.split(",") } : {}),
      };
    }),
    requests: requests.results,
    // "👀 Angel wants to see your work schedule", waiting for my answer.
    freeAsks: free.asks,
    sent: sent.results,
    blocked: await blockedBy(env, accountId),
  });
}

/** The challenge badges the app knows (see ChallengeHistoryView.swift). */
const BADGES = new Set(["gymRat", "bookworm", "challenger", "neverMissed", "comeback", "rideOrDie", "goodSport", "teamPlayer", "onARoll"]);

/** POST /v1/badges {badges: [id]}: up to 2 that friends see. [] turns it off and clears it. */
export async function setBadges(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const body = (await readJson(request)) as { badges?: unknown } | null;
  const badges = Array.isArray(body?.badges) ? body.badges : null;
  if (!badges || badges.length > 2 || !badges.every((b) => typeof b === "string" && BADGES.has(b))) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  await env.DB.prepare("UPDATE account SET badges = ?1 WHERE id = ?2")
    .bind(badges.length ? [...new Set(badges as string[])].join(",") : null, accountId).run();
  return Response.json({ ok: true });
}

/** The vibes the app knows (see Wrap.swift). */
const VIBES = new Set(["social", "home", "hustler", "scholar", "selfCare", "explorer", "balancer", "comeback"]);

/** POST /v1/vibe {vibe, label}: friends see my latest vibe. "" turns it off and clears it. */
export async function setVibe(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const body = (await readJson(request)) as { vibe?: unknown; label?: unknown } | null;
  const vibe = typeof body?.vibe === "string" ? body.vibe : null;
  if (vibe === null || (vibe !== "" && !VIBES.has(vibe))) return Response.json({ error: "bad_request" }, { status: 400 });
  const label = typeof body?.label === "string" ? body.label.trim().slice(0, 24) : "";
  await env.DB.prepare("UPDATE account SET vibe = ?1, vibe_label = ?2 WHERE id = ?3")
    .bind(vibe || null, vibe ? label : null, accountId).run();
  return Response.json({ ok: true });
}

export async function setName(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const name = cleanName(((await readJson(request)) as { name?: unknown })?.name);
  if (!name) return Response.json({ error: "bad_request" }, { status: 400 });
  await env.DB.prepare("UPDATE account SET name = ?1 WHERE id = ?2").bind(name, accountId).run();
  return Response.json({ ok: true, name });
}

export async function addFriend(
  request: Request, env: FriendsEnv, accountId: string, push: PushSender = sendPush, now = new Date(),
): Promise<Response> {
  const code = normalizeCode(((await readJson(request)) as { code?: unknown })?.code);
  if (!code) return Response.json({ error: "not_found" }, { status: 404 });

  // Count the try first, so wrong guesses are limited too. Only today's row is kept.
  const day = now.toISOString().slice(0, 10);
  const tries = await env.DB.prepare("SELECT tries FROM friend_try WHERE account_id = ?1 AND day = ?2")
    .bind(accountId, day).first<number>("tries");
  if ((tries ?? 0) >= DAILY_TRIES) return Response.json({ error: "too_many" }, { status: 429 });
  await env.DB.batch([
    env.DB.prepare("DELETE FROM friend_try WHERE account_id = ?1 AND day <> ?2").bind(accountId, day),
    env.DB.prepare(
      `INSERT INTO friend_try (account_id, day, tries) VALUES (?1, ?2, 1)
       ON CONFLICT (account_id, day) DO UPDATE SET tries = tries + 1`,
    ).bind(accountId, day),
  ]);

  const other = await env.DB.prepare("SELECT id, name FROM account WHERE friend_code = ?1")
    .bind(code).first<{ id: string; name: string | null }>();
  if (!other) return Response.json({ error: "not_found" }, { status: 404 });
  if (other.id === accountId) return Response.json({ error: "own_code" }, { status: 400 });
  return requestFriend(env, accountId, other, push, now);
}

/**
 * Asks someone to be friends, once I know who they are (their code, or a plan we're both on).
 * If they already asked me, it's a yes.
 */
export async function requestFriend(
  env: FriendsEnv, accountId: string, other: { id: string; name: string | null }, push: PushSender = sendPush, now = new Date(),
): Promise<Response> {
  // Blocked: to them my code looks like it doesn't exist; I'm told I blocked them.
  if (await isBlocked(env, accountId, other.id)) {
    return (await iBlocked(env, accountId, other.id))
      ? Response.json({ error: "blocked" }, { status: 409 })
      : Response.json({ error: "not_found" }, { status: 404 });
  }
  if (await areFriends(env, accountId, other.id)) return Response.json({ friend: other });

  // They already asked me: typing their code is a yes.
  const theyAsked = await env.DB.prepare("SELECT 1 AS yes FROM friend_request WHERE from_id = ?1 AND to_id = ?2")
    .bind(other.id, accountId).first<number>("yes");
  if (theyAsked !== null) return befriend(env, accountId, other, push, now);

  const pending = await env.DB.prepare("SELECT COUNT(*) AS n FROM friend_request WHERE from_id = ?1")
    .bind(accountId).first<number>("n");
  if ((pending ?? 0) >= MAX_PENDING) return Response.json({ error: "too_many_requests" }, { status: 429 });
  const result = await env.DB.prepare(
    "INSERT INTO friend_request (from_id, to_id, created_at) VALUES (?1, ?2, ?3) ON CONFLICT DO NOTHING",
  ).bind(accountId, other.id, now.toISOString()).run();
  if ((result.meta?.changes ?? 0) > 0) {
    const name = await nameOf(env, accountId);
    await push(env, [other.id], { title: name, body: "wants to be friends with you", from: { id: accountId, name } });
  }
  return Response.json({ requested: other });
}

/** Yes to someone's request. */
export async function acceptFriend(
  request: Request, env: FriendsEnv, accountId: string, push: PushSender = sendPush, now = new Date(),
): Promise<Response> {
  const id = ((await readJson(request)) as { id?: unknown })?.id;
  if (typeof id !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  const other = await env.DB.prepare(
    `SELECT a.id, a.name FROM friend_request r JOIN account a ON a.id = r.from_id WHERE r.from_id = ?1 AND r.to_id = ?2`,
  ).bind(id, accountId).first<{ id: string; name: string | null }>();
  if (!other) return Response.json({ error: "no_request" }, { status: 404 });
  return befriend(env, accountId, other, push, now);
}

/** "Not now": their request goes away. They aren't told. */
export async function declineFriend(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const id = ((await readJson(request)) as { id?: unknown })?.id;
  if (typeof id !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  await env.DB.prepare("DELETE FROM friend_request WHERE from_id = ?1 AND to_id = ?2").bind(id, accountId).run();
  return Response.json({ ok: true });
}

async function befriend(
  env: FriendsEnv, accountId: string, other: { id: string; name: string | null }, push: PushSender, now: Date,
): Promise<Response> {
  const count = await env.DB.prepare("SELECT COUNT(*) AS n FROM friend WHERE account_id = ?1").bind(accountId).first<number>("n");
  if ((count ?? 0) >= MAX_FRIENDS) return Response.json({ error: "too_many_friends" }, { status: 400 });
  const at = now.toISOString();
  await env.DB.batch([
    env.DB.prepare("INSERT INTO friend (account_id, friend_id, created_at) VALUES (?1, ?2, ?3) ON CONFLICT DO NOTHING")
      .bind(accountId, other.id, at),
    env.DB.prepare("INSERT INTO friend (account_id, friend_id, created_at) VALUES (?1, ?2, ?3) ON CONFLICT DO NOTHING")
      .bind(other.id, accountId, at),
    env.DB.prepare("DELETE FROM friend_request WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)")
      .bind(accountId, other.id),
    // Friends see each other's free and busy by default (either can change it).
    ...defaultShares(env, accountId, other.id),
  ]);
  const name = await nameOf(env, accountId);
  await push(env, [other.id], { title: name, body: "accepted your friend request", from: { id: accountId, name } });
  return Response.json({ friend: other });
}

/** Unfriends both ways (or takes back a request). Things already shared stay shared; nothing new can be. */
export async function removeFriend(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const id = ((await readJson(request)) as { id?: unknown })?.id;
  if (typeof id !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  await env.DB.batch([
    env.DB.prepare("DELETE FROM friend WHERE account_id = ?1 AND friend_id = ?2").bind(accountId, id),
    env.DB.prepare("DELETE FROM friend WHERE account_id = ?1 AND friend_id = ?2").bind(id, accountId),
    env.DB.prepare("DELETE FROM friend_request WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)")
      .bind(accountId, id),
    // Not friends anymore: neither sees the other's free time.
    env.DB.prepare("DELETE FROM free_share WHERE (account_id = ?1 AND friend_id = ?2) OR (account_id = ?2 AND friend_id = ?1)")
      .bind(accountId, id),
    env.DB.prepare("DELETE FROM free_ask WHERE (from_id = ?1 AND to_id = ?2) OR (from_id = ?2 AND to_id = ?1)")
      .bind(accountId, id),
  ]);
  return Response.json({ ok: true });
}

export async function readJson(request: Request): Promise<unknown> {
  try {
    return await request.json();
  } catch {
    return null;
  }
}

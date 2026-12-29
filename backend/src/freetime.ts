// Seeing time with friends (mock section 40) and profile pictures.
//
//   POST /v1/free/share   {id, level}       → what a friend sees of me: none|busy|work|all   (auth)
//                         ({id, level, hours: 24}: that much for 24 hours, then back by itself)
//                         ({id, on} still works: on = busy, off = none)
//   POST /v1/free/off     {off}             → "Friends see when I'm free" off for everyone, or back on (auth)
//   POST /v1/free/blocks  {blocks}          → my busy times for the coming week               (auth)
//   POST /v1/free/of      {id}              → {shared, level, blocks} what a friend lets me see (auth)
//   POST /v1/free/ask     {id, level}       → "👀 Cat wants to see your work schedule"         (auth)
//   POST /v1/free/answer  {id, answer}      → hour | always | notnow | decline                (auth)
//   POST /v1/picture      {data}            → my picture (small JPEG, base64); "" removes it   (auth)
//   POST /v1/picture/of   {id}              → {data, rev} a friend's picture, or "me" for mine (auth)
//
// Friends see free and busy by default. A block is [start, end] in seconds, or
// [start, end, kind] or [start, end, kind, title]: kind 1 work, 2 school, 3 a plan made in
// wait. (only then a title; phone calendar events are never named). Each friend gets
// only what their level allows: labels and titles are stripped here, before they leave.
// Busy times are kept only while someone can see them, only for the coming week, and
// deleted with my account. To-dos, lists and habits are never part of this.

import { areFriends, nameOf, readJson, type FriendsEnv } from "./friends";
import { sendPush, type PushSender } from "./push";

/** How far ahead busy times go. */
export const DAYS_AHEAD = 8;
/** At most this many blocks a week (plenty for shifts, classes and plans). */
export const MAX_BLOCKS = 300;
/** A picture is made small on the phone first; anything bigger is refused. */
export const MAX_PICTURE_BYTES = 80_000;
/** A plan's name, at most. */
export const MAX_TITLE = 60;
/** "For 1 hour". */
export const HOUR_MS = 3600_000;
/** "See everything for 24 hours" (F5). */
export const DAY_MS = 24 * HOUR_MS;
/** After "Not now" they can ask again the next day; after "Decline", in 30 days. */
export const NOT_NOW_MS = 24 * HOUR_MS;
export const DECLINE_MS = 30 * 24 * HOUR_MS;

export const LEVELS = ["none", "busy", "work", "all"] as const;
export type Level = (typeof LEVELS)[number];
const rank = (level: string | null | undefined): number => Math.max(0, LEVELS.indexOf((level ?? "none") as Level));
const higher = (a: string | null | undefined, b: string | null | undefined): Level => LEVELS[Math.max(rank(a), rank(b))];

export const KIND = { busy: 0, work: 1, school: 2, plan: 3 } as const;

/** [start, end] or [start, end, kind] or [start, end, kind, title]. */
export type Block = [number, number] | [number, number, number] | [number, number, number, string];

const isPlain = (b: Block) => b.length === 2 || (b[2] === KIND.busy && b.length === 3);

/** Sorted; overlapping plain busy times joined (labeled ones stay as they are). */
function tidy(blocks: Block[]): Block[] {
  blocks.sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const out: Block[] = [];
  for (const block of blocks) {
    const last = out[out.length - 1];
    if (last && isPlain(last) && isPlain(block) && block[0] <= last[1]) last[1] = Math.max(last[1], block[1]);
    else out.push(isPlain(block) ? [block[0], block[1]] : block);
  }
  return out;
}

/** Valid, upcoming, within the week, sorted, plain overlapping ones merged. */
export function cleanBlocks(value: unknown, now: Date): Block[] | null {
  if (!Array.isArray(value) || value.length > MAX_BLOCKS * 2) return null;
  const from = Math.floor(now.getTime() / 1000) - 24 * 3600;
  const to = from + (DAYS_AHEAD + 1) * 24 * 3600;
  const blocks: Block[] = [];
  for (const entry of value) {
    if (!Array.isArray(entry) || entry.length < 2 || entry.length > 4) return null;
    const [s, e, k, t] = entry;
    if (!Number.isInteger(s) || !Number.isInteger(e) || e <= s) return null;
    if (k !== undefined && !(Number.isInteger(k) && k >= 0 && k <= 3)) return null;
    if (t !== undefined && (typeof t !== "string" || k !== KIND.plan)) return null;
    if (e < from || s > to) continue;
    const span: [number, number] = [Math.max(s, from), Math.min(e, to)];
    const title = typeof t === "string" ? t.replace(/\s+/g, " ").trim().slice(0, MAX_TITLE) : "";
    if (k === undefined || k === KIND.busy) blocks.push(span);
    else if (title) blocks.push([...span, k, title]);
    else blocks.push([...span, k]);
  }
  return tidy(blocks).slice(0, MAX_BLOCKS);
}

/** What one level shows: busy → just times; work → + work/school; all → + plan names. */
export function blocksFor(level: Level, blocks: Block[]): Block[] {
  if (level === "none") return [];
  const out: Block[] = blocks.map((b): Block => {
    const kind = b.length > 2 ? (b[2] as number) : KIND.busy;
    if (level === "all") return b.slice() as Block;
    if (level === "work" && (kind === KIND.work || kind === KIND.school)) return [b[0], b[1], kind];
    return [b[0], b[1]];
  });
  return tidy(out);
}

/** SQL for what a share row means right now (?now = an ISO time). */
const EFFECTIVE = `CASE WHEN s.temp_until IS NOT NULL AND s.temp_until > ?now THEN
    CASE WHEN (CASE s.temp_level WHEN 'all' THEN 3 WHEN 'work' THEN 2 WHEN 'busy' THEN 1 ELSE 0 END)
            > (CASE s.level WHEN 'all' THEN 3 WHEN 'work' THEN 2 WHEN 'busy' THEN 1 ELSE 0 END)
         THEN s.temp_level ELSE s.level END
  ELSE s.level END`;

/** What `viewer` sees of `owner` now ('none' when not friends or nothing shared). */
export async function levelFor(env: FriendsEnv, owner: string, viewer: string, now = new Date()): Promise<Level> {
  const row = await env.DB.prepare(
    `SELECT ${EFFECTIVE.replaceAll("?now", "?3")} AS level FROM free_share s
     JOIN friend f ON f.account_id = s.friend_id AND f.friend_id = s.account_id
     WHERE s.account_id = ?1 AND s.friend_id = ?2`,
  ).bind(owner, viewer, now.toISOString()).first<string>("level");
  return LEVELS[rank(row)];
}

/** The most anyone sees of me now (decides what's worth keeping). */
async function mostShared(env: FriendsEnv, accountId: string, now: Date): Promise<Level> {
  const rows = await env.DB.prepare(`SELECT ${EFFECTIVE.replaceAll("?now", "?2")} AS level FROM free_share s WHERE s.account_id = ?1`)
    .bind(accountId, now.toISOString()).all<{ level: string }>();
  return rows.results.reduce<Level>((most, r) => higher(most, r.level), "none");
}

async function forgetBlocksIfUnseen(env: FriendsEnv, accountId: string, now: Date): Promise<void> {
  if ((await mostShared(env, accountId, now)) === "none") {
    await env.DB.prepare("DELETE FROM busy_block WHERE account_id = ?1").bind(accountId).run();
  }
}

function parseLevel(body: { level?: unknown; on?: unknown } | null): Level | null {
  if (typeof body?.level === "string") return (LEVELS as readonly string[]).includes(body.level) ? (body.level as Level) : null;
  if (typeof body?.on === "boolean") return body.on ? "busy" : "none";
  return null;
}

export async function setFreeShare(request: Request, env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  const body = (await readJson(request)) as { id?: unknown; level?: unknown; on?: unknown; hours?: unknown } | null;
  const level = parseLevel(body);
  if (typeof body?.id !== "string" || !level) return Response.json({ error: "bad_request" }, { status: 400 });
  if (body.hours !== undefined) {
    // F5: "See everything for 24 hours", then it goes back to what I picked by itself.
    if (body.hours !== 24 || level === "none") return Response.json({ error: "bad_request" }, { status: 400 });
    if (!(await areFriends(env, accountId, body.id))) return Response.json({ error: "not_found" }, { status: 404 });
    const until = new Date(now.getTime() + DAY_MS).toISOString();
    await env.DB.batch([
      env.DB.prepare(
        `INSERT INTO free_share (account_id, friend_id, level, temp_level, temp_until) VALUES (?1, ?2, 'none', ?3, ?4)
         ON CONFLICT (account_id, friend_id) DO UPDATE SET temp_level = excluded.temp_level, temp_until = excluded.temp_until`,
      ).bind(accountId, body.id, level, until),
      env.DB.prepare("UPDATE account SET free_off = 0 WHERE id = ?1").bind(accountId),
    ]);
    return Response.json({ ok: true, level, until });
  }
  if (level === "none") {
    await env.DB.prepare("DELETE FROM free_share WHERE account_id = ?1 AND friend_id = ?2").bind(accountId, body.id).run();
    await forgetBlocksIfUnseen(env, accountId, now);
    return Response.json({ ok: true, level });
  }
  if (!(await areFriends(env, accountId, body.id))) return Response.json({ error: "not_found" }, { status: 404 });
  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO free_share (account_id, friend_id, level) VALUES (?1, ?2, ?3)
       ON CONFLICT (account_id, friend_id) DO UPDATE SET level = excluded.level, temp_level = NULL, temp_until = NULL`,
    ).bind(accountId, body.id, level),
    // Picking someone means sharing is on again.
    env.DB.prepare("UPDATE account SET free_off = 0 WHERE id = ?1").bind(accountId),
  ]);
  return Response.json({ ok: true, level });
}

/** "Friends see when I'm free": off → nobody sees anything and nothing is kept. On → free and busy for every friend. */
export async function setFreeOff(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const off = ((await readJson(request)) as { off?: unknown } | null)?.off;
  if (typeof off !== "boolean") return Response.json({ error: "bad_request" }, { status: 400 });
  if (off) {
    await env.DB.batch([
      env.DB.prepare("UPDATE account SET free_off = 1 WHERE id = ?1").bind(accountId),
      env.DB.prepare("DELETE FROM free_share WHERE account_id = ?1").bind(accountId),
      env.DB.prepare("DELETE FROM busy_block WHERE account_id = ?1").bind(accountId),
    ]);
  } else {
    await env.DB.batch([
      env.DB.prepare("UPDATE account SET free_off = 0 WHERE id = ?1").bind(accountId),
      env.DB.prepare("INSERT OR IGNORE INTO free_share (account_id, friend_id, level) SELECT account_id, friend_id, 'busy' FROM friend WHERE account_id = ?1")
        .bind(accountId),
    ]);
  }
  return Response.json({ ok: true, off });
}

/** New friends: each sees the other's free and busy, unless they turned it all off. */
export function defaultShares(env: FriendsEnv, a: string, b: string): D1PreparedStatement[] {
  const one = (owner: string, viewer: string) => env.DB.prepare(
    `INSERT OR IGNORE INTO free_share (account_id, friend_id, level)
     SELECT ?1, ?2, 'busy' WHERE NOT EXISTS (SELECT 1 FROM account WHERE id = ?1 AND free_off = 1)`,
  ).bind(owner, viewer);
  return [one(a, b), one(b, a)];
}

export async function saveBlocks(request: Request, env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  const blocks = cleanBlocks(((await readJson(request)) as { blocks?: unknown } | null)?.blocks, now);
  if (!blocks) return Response.json({ error: "bad_request" }, { status: 400 });
  const most = await mostShared(env, accountId, now);
  if (most === "none") {
    await env.DB.prepare("DELETE FROM busy_block WHERE account_id = ?1").bind(accountId).run();
    return Response.json({ ok: true, kept: false, most });
  }
  // Keep no more than the most anyone may see.
  await env.DB.prepare(
    `INSERT INTO busy_block (account_id, blocks, updated_at) VALUES (?1, ?2, ?3)
     ON CONFLICT (account_id) DO UPDATE SET blocks = excluded.blocks, updated_at = excluded.updated_at`,
  ).bind(accountId, JSON.stringify(blocksFor(most, blocks)), now.toISOString()).run();
  return Response.json({ ok: true, kept: true, most });
}

export async function freeOf(request: Request, env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  const id = ((await readJson(request)) as { id?: unknown } | null)?.id;
  if (typeof id !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  const level = await levelFor(env, id, accountId, now);
  if (level === "none") return Response.json({ shared: false, level, blocks: [] });
  const row = await env.DB.prepare("SELECT blocks, updated_at FROM busy_block WHERE account_id = ?1")
    .bind(id).first<{ blocks: string; updated_at: string }>();
  const nowSeconds = Math.floor(now.getTime() / 1000);
  const blocks = row ? blocksFor(level, (JSON.parse(row.blocks) as Block[]).filter((b) => b[1] > nowSeconds)) : [];
  return Response.json({ shared: true, level, blocks, updatedAt: row?.updated_at ?? null });
}

/** What the ask says: "wants to see your work schedule". */
export function askText(level: Level): string {
  if (level === "all") return "wants to see your calendar";
  if (level === "work") return "wants to see your work schedule";
  return "wants to see when you're free";
}

/**
 * "Ask to see more": the friend gets a plain notification and answers in the app.
 * After Not now (a day) or Decline (30 days), or while one is waiting, nothing is sent,
 * and the asker can't tell which: it always looks the same to them.
 */
export async function askToSee(
  request: Request, env: FriendsEnv, accountId: string, push: PushSender = sendPush, now = new Date(),
): Promise<Response> {
  const body = (await readJson(request)) as { id?: unknown; level?: unknown } | null;
  const level = typeof body?.level === "string" && (LEVELS as readonly string[]).includes(body.level) ? (body.level as Level) : null;
  if (typeof body?.id !== "string" || !level || level === "none") return Response.json({ error: "bad_request" }, { status: 400 });
  if (!(await areFriends(env, accountId, body.id))) return Response.json({ error: "not_found" }, { status: 404 });
  // Already sees that much: nothing to ask.
  if (rank(await levelFor(env, body.id, accountId, now)) >= rank(level)) return Response.json({ ok: true });
  const last = await env.DB.prepare("SELECT answer, answered_at FROM free_ask WHERE from_id = ?1 AND to_id = ?2")
    .bind(accountId, body.id).first<{ answer: string | null; answered_at: string | null }>();
  if (last) {
    const since = last.answered_at ? now.getTime() - Date.parse(last.answered_at) : 0;
    const quiet = last.answer === null
      || (last.answer === "notnow" && since < NOT_NOW_MS)
      || (last.answer === "decline" && since < DECLINE_MS);
    if (quiet) return Response.json({ ok: true });
  }
  await env.DB.prepare(
    `INSERT INTO free_ask (from_id, to_id, level, created_at) VALUES (?1, ?2, ?3, ?4)
     ON CONFLICT (from_id, to_id) DO UPDATE SET level = excluded.level, created_at = excluded.created_at, answer = NULL, answered_at = NULL`,
  ).bind(accountId, body.id, level, now.toISOString()).run();
  const name = await nameOf(env, accountId);
  await push(env, [body.id], {
    title: `👀 ${name} ${askText(level)}`, body: "Tap to choose.", from: { id: accountId, name }, category: "FREE_ASK",
  });
  return Response.json({ ok: true });
}

const ANSWERS = ["hour", "always", "notnow", "decline"] as const;

export async function answerSee(request: Request, env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  const body = (await readJson(request)) as { id?: unknown; answer?: unknown } | null;
  const answer = (ANSWERS as readonly unknown[]).includes(body?.answer) ? (body!.answer as (typeof ANSWERS)[number]) : null;
  if (typeof body?.id !== "string" || !answer) return Response.json({ error: "bad_request" }, { status: 400 });
  const ask = await env.DB.prepare("SELECT level FROM free_ask WHERE from_id = ?1 AND to_id = ?2 AND answer IS NULL")
    .bind(body.id, accountId).first<string>("level");
  if (!ask) return Response.json({ error: "not_found" }, { status: 404 });
  const statements = [
    env.DB.prepare("UPDATE free_ask SET answer = ?3, answered_at = ?4 WHERE from_id = ?1 AND to_id = ?2")
      .bind(body.id, accountId, answer, now.toISOString()),
  ];
  if ((answer === "hour" || answer === "always") && (await areFriends(env, accountId, body.id))) {
    statements.push(env.DB.prepare("UPDATE account SET free_off = 0 WHERE id = ?1").bind(accountId));
    if (answer === "always") {
      statements.push(env.DB.prepare(
        `INSERT INTO free_share (account_id, friend_id, level) VALUES (?1, ?2, ?3)
         ON CONFLICT (account_id, friend_id) DO UPDATE SET
           level = CASE WHEN (CASE excluded.level WHEN 'all' THEN 3 WHEN 'work' THEN 2 ELSE 1 END)
                          > (CASE free_share.level WHEN 'all' THEN 3 WHEN 'work' THEN 2 WHEN 'busy' THEN 1 ELSE 0 END)
                     THEN excluded.level ELSE free_share.level END,
           temp_level = NULL, temp_until = NULL`,
      ).bind(accountId, body.id, ask));
    } else {
      statements.push(env.DB.prepare(
        `INSERT INTO free_share (account_id, friend_id, level, temp_level, temp_until) VALUES (?1, ?2, 'none', ?3, ?4)
         ON CONFLICT (account_id, friend_id) DO UPDATE SET temp_level = excluded.temp_level, temp_until = excluded.temp_until`,
      ).bind(accountId, body.id, ask, new Date(now.getTime() + HOUR_MS).toISOString()));
    }
  }
  await env.DB.batch(statements);
  return Response.json({ ok: true });
}

/** Asks waiting for me, and the levels between me and each friend (for GET /v1/friends). */
export async function freeState(env: FriendsEnv, accountId: string, now = new Date()) {
  const at = now.toISOString();
  const theirs = await env.DB.prepare(`SELECT s.account_id AS id, ${EFFECTIVE.replaceAll("?now", "?2")} AS level FROM free_share s WHERE s.friend_id = ?1`)
    .bind(accountId, at).all<{ id: string; level: string }>();
  const mine = await env.DB.prepare(
    `SELECT s.friend_id AS id, s.level, ${EFFECTIVE.replaceAll("?now", "?2")} AS now_level,
            CASE WHEN s.temp_until > ?2 THEN s.temp_until END AS until FROM free_share s WHERE s.account_id = ?1`,
  ).bind(accountId, at).all<{ id: string; level: string; now_level: string; until: string | null }>();
  const asks = await env.DB.prepare(
    "SELECT from_id AS id, level FROM free_ask WHERE to_id = ?1 AND answer IS NULL ORDER BY created_at",
  ).bind(accountId).all<{ id: string; level: string }>();
  const off = await env.DB.prepare("SELECT free_off FROM account WHERE id = ?1").bind(accountId).first<number>("free_off");
  return {
    theirs: new Map(theirs.results.map((r) => [r.id, LEVELS[rank(r.level)]])),
    mine: new Map(mine.results.map((r) => [r.id, { level: LEVELS[rank(r.now_level)], always: LEVELS[rank(r.level)], until: r.until }])),
    asks: asks.results,
    off: off === 1,
  };
}

/** A JPEG, base64, small enough. */
export function cleanPicture(value: unknown): string | null {
  if (typeof value !== "string" || !/^[A-Za-z0-9+/]+={0,2}$/.test(value)) return null;
  const bytes = Math.floor((value.length * 3) / 4);
  if (bytes > MAX_PICTURE_BYTES) return null;
  return value.startsWith("/9j/") ? value : null; // JPEG files start with FF D8 FF
}

export async function setPicture(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const data = ((await readJson(request)) as { data?: unknown } | null)?.data;
  const picture = data === "" ? null : cleanPicture(data);
  if (data !== "" && !picture) return Response.json({ error: "bad_request" }, { status: 400 });
  await env.DB.prepare("UPDATE account SET picture = ?1, picture_rev = picture_rev + 1 WHERE id = ?2")
    .bind(picture, accountId).run();
  const rev = await env.DB.prepare("SELECT picture_rev FROM account WHERE id = ?1").bind(accountId).first<number>("picture_rev");
  return Response.json({ ok: true, rev });
}

export async function pictureOf(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const asked = ((await readJson(request)) as { id?: unknown } | null)?.id;
  if (typeof asked !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  // "me": my own, for a new phone.
  const id = asked === "me" ? accountId : asked;
  if (id !== accountId && !(await areFriends(env, accountId, id))) {
    return Response.json({ error: "not_found" }, { status: 404 });
  }
  const row = await env.DB.prepare("SELECT picture, picture_rev FROM account WHERE id = ?1")
    .bind(id).first<{ picture: string | null; picture_rev: number }>();
  return Response.json({ data: row?.picture ?? null, rev: row?.picture_rev ?? 0 });
}

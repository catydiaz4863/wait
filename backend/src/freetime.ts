// "Share when I'm free" and profile pictures.
//
//   POST /v1/free/share   {id, on}          → I share (or stop sharing) my free time with a friend (auth)
//   POST /v1/free/blocks  {blocks: [[s,e]]} → my busy times for the coming week              (auth)
//   POST /v1/free/of      {id}              → {shared, blocks} a friend's busy times, if they share (auth)
//   POST /v1/picture      {data}            → my picture (small JPEG, base64); "" removes it    (auth)
//   POST /v1/picture/of   {id}              → {data, rev} a friend's picture, or "me" for mine  (auth)
//
// Busy times are only start and end, never what or where. They're kept only while I share
// with at least one friend, only for the coming week, and deleted with my account.

import { areFriends, readJson, type FriendsEnv } from "./friends";

/** How far ahead busy times go. */
export const DAYS_AHEAD = 8;
/** At most this many blocks a week (plenty for shifts, classes and plans). */
export const MAX_BLOCKS = 300;
/** A picture is made small on the phone first; anything bigger is refused. */
export const MAX_PICTURE_BYTES = 80_000;

type Block = [number, number];

/** Valid, upcoming, within the week, sorted, overlapping ones merged. */
export function cleanBlocks(value: unknown, now: Date): Block[] | null {
  if (!Array.isArray(value) || value.length > MAX_BLOCKS * 2) return null;
  const from = Math.floor(now.getTime() / 1000) - 24 * 3600;
  const to = from + (DAYS_AHEAD + 1) * 24 * 3600;
  const blocks: Block[] = [];
  for (const entry of value) {
    if (!Array.isArray(entry) || entry.length !== 2) return null;
    const [s, e] = entry;
    if (!Number.isInteger(s) || !Number.isInteger(e) || e <= s) return null;
    if (e < from || s > to) continue;
    blocks.push([Math.max(s, from), Math.min(e, to)]);
  }
  blocks.sort((a, b) => a[0] - b[0]);
  const merged: Block[] = [];
  for (const block of blocks) {
    const last = merged[merged.length - 1];
    if (last && block[0] <= last[1]) last[1] = Math.max(last[1], block[1]);
    else merged.push([block[0], block[1]]);
  }
  return merged.slice(0, MAX_BLOCKS);
}

async function sharesWithAnyone(env: FriendsEnv, accountId: string): Promise<boolean> {
  return (await env.DB.prepare("SELECT 1 AS yes FROM free_share WHERE account_id = ?1 LIMIT 1")
    .bind(accountId).first<number>("yes")) !== null;
}

export async function setFreeShare(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const body = (await readJson(request)) as { id?: unknown; on?: unknown } | null;
  if (typeof body?.id !== "string" || typeof body.on !== "boolean") {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  if (body.on) {
    if (!(await areFriends(env, accountId, body.id))) return Response.json({ error: "not_found" }, { status: 404 });
    await env.DB.prepare("INSERT OR IGNORE INTO free_share (account_id, friend_id) VALUES (?1, ?2)")
      .bind(accountId, body.id).run();
  } else {
    await env.DB.prepare("DELETE FROM free_share WHERE account_id = ?1 AND friend_id = ?2").bind(accountId, body.id).run();
    // Nobody left to see it: don't keep it.
    if (!(await sharesWithAnyone(env, accountId))) {
      await env.DB.prepare("DELETE FROM busy_block WHERE account_id = ?1").bind(accountId).run();
    }
  }
  return Response.json({ ok: true });
}

export async function saveBlocks(request: Request, env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  const blocks = cleanBlocks(((await readJson(request)) as { blocks?: unknown } | null)?.blocks, now);
  if (!blocks) return Response.json({ error: "bad_request" }, { status: 400 });
  if (!(await sharesWithAnyone(env, accountId))) {
    await env.DB.prepare("DELETE FROM busy_block WHERE account_id = ?1").bind(accountId).run();
    return Response.json({ ok: true, kept: false });
  }
  await env.DB.prepare(
    `INSERT INTO busy_block (account_id, blocks, updated_at) VALUES (?1, ?2, ?3)
     ON CONFLICT (account_id) DO UPDATE SET blocks = excluded.blocks, updated_at = excluded.updated_at`,
  ).bind(accountId, JSON.stringify(blocks), now.toISOString()).run();
  return Response.json({ ok: true, kept: true });
}

export async function freeOf(request: Request, env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  const id = ((await readJson(request)) as { id?: unknown } | null)?.id;
  if (typeof id !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  const shared = (await env.DB.prepare(
    `SELECT 1 AS yes FROM free_share s JOIN friend f ON f.account_id = s.friend_id AND f.friend_id = s.account_id
     WHERE s.account_id = ?1 AND s.friend_id = ?2`,
  ).bind(id, accountId).first<number>("yes")) !== null;
  if (!shared) return Response.json({ shared: false, blocks: [] });
  const row = await env.DB.prepare("SELECT blocks, updated_at FROM busy_block WHERE account_id = ?1")
    .bind(id).first<{ blocks: string; updated_at: string }>();
  const nowSeconds = Math.floor(now.getTime() / 1000);
  const blocks = row ? (JSON.parse(row.blocks) as Block[]).filter(([, e]) => e > nowSeconds) : [];
  return Response.json({ shared: true, blocks, updatedAt: row?.updated_at ?? null });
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

// Sharing one event or one list with friends. It's one thing, not copies: whoever's
// on it can change or cancel it, and everyone sees the change. Nothing else of
// anyone's is ever shared. Only an event's shared fields travel (title, time, place,
// note); whether it's done, reminders and the rest stay on each person's phone.
//
//   POST /v1/shares          {kind, id, rows, invite: [friendId], summary?}  share it   (auth)
//   POST /v1/shares/invite   {groupId, friendId, summary?}  invite (or re-invite)     (auth)
//   POST /v1/shares/answer   {groupId, answer: yes|maybe|no} (or old {going})          (auth)
//   POST /v1/shares/nudge    {groupId, to, text}            a right-now nudge (max 3) (auth)
//   POST /v1/shares/nudges   {groupId, to, minutesBefore}   scheduled nudges          (auth)
//   POST /v1/shares/view-only {groupId, on}                 lists: others can only look (auth)
//   POST /v1/shares/heading  {groupId}                      "Heading to the store" (auth)
//   POST /v1/shares/remove   {groupId, who}                 lists: the owner takes someone off, quietly (auth)
//
// Lists (L2): anyone can leave (answer no) and the owner can take people off. Nobody is told
// either way, so there's no drama. Someone taken off can't rejoin unless the owner invites them.
// L1: deleting an account deletes the lists that person shared, for everyone.
//
// Lists (48): an entry can say who it's for (`forAccount`): that person never gets it,
// even if they're on the list. A "claim" ("I'm getting this") is its own row; on a
// can-see-only list it never goes to the person who shared it, so gifts stay a surprise.
//
// Changes made after sharing travel with /v1/sync (`shares` in the push and the pull).

import { hiddenFor, isBlocked } from "./block";
import { areFriends, nameOf, readJson, type FriendsEnv } from "./friends";
import { clip, sendPush, type PushSender } from "./push";

export type ShareKind = "event" | "list";
export type RowKind = "event" | "list" | "listEntry" | "claim" | "rating" | "comment";

/** Rows that are one person's own on a list (54): who's getting it, my rating, my comment. */
const OWN_PREFIX: Partial<Record<RowKind, string>> = { claim: "c", rating: "r", comment: "m" };
/** A comment is a few sentences at most. */
export const MAX_COMMENT = 500;

export type ShareRowPush = {
  kind: RowKind;
  id: string;
  groupId: string;
  updatedAt: string;
  deletedAt: string | null;
  data: unknown;
  /** Told to the others on it when this change lands, e.g. "Now Fri 6:00 PM (was 5:00 PM)". */
  announce?: string;
};

/** Right-now nudges one person can send another, for the whole life of an event. */
export const NUDGES_NOW = 3;
/** "Heading to the store" at most this often per person per list. */
export const HEADING_EVERY_MS = 30 * 60_000;
/** Invites one person can get for one thing (the first one and two re-invites). */
export const MAX_INVITES = 3;
export const MAX_SCHEDULED = 4;
const MAX_ROWS = 500;
const MAX_ROW_BYTES = 20_000;
const ID = /^[A-Za-z0-9-]{1,100}$/;
const ISO = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/;

export function groupKindFor(kind: RowKind): ShareKind {
  return kind === "event" ? "event" : "list";
}

/** Throws on anything that isn't a sane shared row. */
export function parseShareRows(raw: unknown): ShareRowPush[] {
  if (raw === undefined || raw === null) return [];
  if (!Array.isArray(raw)) throw new Error("shares must be an array");
  if (raw.length > MAX_ROWS) throw new Error("too many shared changes in one sync");
  return raw.map((row) => {
    const r = row as Record<string, unknown>;
    if (!["event", "list", "listEntry", "claim", "rating", "comment"].includes(r?.kind as string)) throw new Error("unknown shared kind");
    if (typeof r.id !== "string" || !ID.test(r.id) || typeof r.groupId !== "string" || !ID.test(r.groupId)) {
      throw new Error("shared rows need an id and a groupId");
    }
    if (typeof r.updatedAt !== "string" || !ISO.test(r.updatedAt)) throw new Error("shared rows need updatedAt");
    if (r.deletedAt !== undefined && r.deletedAt !== null && (typeof r.deletedAt !== "string" || !ISO.test(r.deletedAt))) {
      throw new Error("deletedAt must be a date or null");
    }
    if (typeof r.data !== "object" || r.data === null || JSON.stringify(r.data).length > MAX_ROW_BYTES) {
      throw new Error("shared rows need data");
    }
    // The event or the list is the group itself; entries belong to their list.
    if ((r.kind === "event" || r.kind === "list") && r.id !== r.groupId) throw new Error("an event or list is its own group");
    return {
      kind: r.kind as RowKind, id: r.id, groupId: r.groupId, updatedAt: r.updatedAt,
      deletedAt: (r.deletedAt as string | null | undefined) ?? null, data: r.data,
      announce: typeof r.announce === "string" && r.announce.trim() ? clip(r.announce, 120) : undefined,
    };
  });
}

// MARK: - Sync: pushing changes

/** A claim is mine alone: its id starts with my account, and it says it's by me. */
export function isOwnClaim(row: ShareRowPush, accountId: string): boolean {
  return isOwnRow(row, accountId);
}

/**
 * Claims, ratings and comments are each person's own (54): the id starts with my account,
 * the row says it's by me, and it's about one thing. Nobody changes someone else's.
 */
export function isOwnRow(row: ShareRowPush, accountId: string): boolean {
  const prefix = OWN_PREFIX[row.kind];
  if (!prefix) return true;
  const data = row.data as { by?: unknown; entryId?: unknown; text?: unknown; values?: unknown };
  if (!row.id.startsWith(`${prefix}-${accountId}-`) || data.by !== accountId || typeof data.entryId !== "string") return false;
  if (row.kind === "comment" && !row.deletedAt) {
    return typeof data.text === "string" && data.text.trim().length > 0 && data.text.length <= MAX_COMMENT;
  }
  if (row.kind === "rating" && !row.deletedAt) {
    const values = data.values;
    return typeof values === "object" && values !== null && !Array.isArray(values)
      && Object.values(values).every((v) => Number.isInteger(v) && (v as number) >= 1 && (v as number) <= 10);
  }
  return true;
}

/**
 * Writes shared rows a member changed. Only someone going can change it, only within
 * its own group, and the newest edit wins. Pushing the event or list itself as deleted
 * cancels it for everyone. On a can-see-only list only the person who shared it changes
 * it; the others can only claim. Claims are each person's own. A list's own settings
 * (its name, fields, deleting it) are the owner's alone (51.9): the others add to it.
 */
export function shareStatements(env: FriendsEnv, accountId: string, rows: ShareRowPush[], rev: number) {
  const statements: D1PreparedStatement[] = [];
  const announcements: { index: number; row: ShareRowPush }[] = [];
  for (const row of rows) {
    if (!isOwnRow(row, accountId)) continue;
    if (row.announce || ((row.kind === "event" || row.kind === "list") && row.deletedAt)) announcements.push({ index: statements.length, row });
    statements.push(env.DB.prepare(
      `INSERT INTO share_row (kind, id, group_id, data, updated_at, deleted_at, rev)
       SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7 WHERE EXISTS (
         SELECT 1 FROM share_member m JOIN share_group g ON g.id = m.group_id
         WHERE m.group_id = ?3 AND m.account_id = ?8 AND m.status = 'going' AND g.deleted_at IS NULL AND g.kind = ?9
           AND (g.view_only = 0 OR g.created_by = ?8 OR ?1 = 'claim')
           AND (?1 <> 'list' OR g.created_by = ?8))
       ON CONFLICT (kind, id) DO UPDATE SET
         data = excluded.data, updated_at = excluded.updated_at, deleted_at = excluded.deleted_at, rev = excluded.rev
       WHERE excluded.updated_at > share_row.updated_at AND share_row.group_id = excluded.group_id`,
    ).bind(row.kind, row.id, row.groupId, JSON.stringify(row.data), row.updatedAt, row.deletedAt, rev, accountId,
      groupKindFor(row.kind)));
    if ((row.kind === "event" || row.kind === "list") && row.deletedAt) {
      // Cancelled: only if that delete is the one that just landed.
      statements.push(env.DB.prepare(
        `UPDATE share_group SET deleted_at = ?1, rev = ?2 WHERE id = ?3 AND deleted_at IS NULL
         AND EXISTS (SELECT 1 FROM share_row WHERE kind = ?4 AND id = ?3 AND rev = ?2 AND deleted_at IS NOT NULL)`,
      ).bind(row.deletedAt, rev, row.groupId, row.kind));
    }
  }
  return { statements, announcements };
}

/** After the batch: tell the others about changes that landed ("Date night moved"). */
export async function announce(
  env: FriendsEnv, accountId: string, landed: ShareRowPush[], push: PushSender = sendPush,
): Promise<void> {
  for (const row of landed) {
    const others = await otherMembers(env, row.groupId, accountId);
    if (others.length === 0) continue;
    const title = titleOf(row.data) ?? "A shared plan";
    const name = await nameOf(env, accountId);
    const cancelled = row.deletedAt !== null;
    await push(env, others, {
      title: cancelled ? `${title} was cancelled` : `${title} changed`,
      body: cancelled ? `${name} cancelled it.` : `${row.announce} · by ${name}`,
      groupId: row.groupId,
      from: { id: accountId, name },
    });
  }
}

// MARK: - Sync: pulling

export type SharedGroup = {
  id: string;
  kind: ShareKind;
  createdBy: string;
  cancelled: boolean;
  /** Lists: only the person who shared it changes it. */
  viewOnly: boolean;
  myStatus: string;
  members: { id: string; name: string | null; status: string; me: boolean }[];
  /** Scheduled nudges others set for me: my phone sets these reminders itself. */
  nudgesForMe: { from: string; fromName: string | null; minutesBefore: number[] }[];
  /** Nudges I've set or sent, per person. */
  myNudges: { to: string; sent: number; minutesBefore: number[] }[];
};

export type SharedRow = { kind: RowKind; id: string; groupId: string; deleted: boolean; data: unknown };

/**
 * What's new for me since `since`: the groups I'm on whose people or nudges changed,
 * and the rows I can see. Someone invited sees the event or list itself (for the
 * invite), not the list's entries; someone who said no sees nothing but that.
 * Whoever just joined gets every row again.
 */
export async function pullShares(env: FriendsEnv, accountId: string, since: number) {
  const groups = await env.DB.prepare(
    `SELECT g.id, g.kind, g.created_by, g.deleted_at, g.view_only, m.status FROM share_member m JOIN share_group g ON g.id = m.group_id
     WHERE m.account_id = ?1 AND (g.rev > ?2 OR m.rev > ?2) ORDER BY g.rev`,
  ).bind(accountId, since).all<{ id: string; kind: ShareKind; created_by: string; deleted_at: string | null; view_only: number; status: string }>();

  const out: SharedGroup[] = [];
  // Someone I blocked (or who blocked me) isn't shown on things a third friend hosts (B1).
  const hidden = await hiddenFor(env, accountId);
  for (let start = 0; start < groups.results.length; start += 50) {
    const chunk = groups.results.slice(start, start + 50);
    const ids = chunk.map((group) => group.id);
    const marks = ids.map((_, i) => `?${i + 2}`).join(", ");
    const members = await env.DB.prepare(
      `SELECT m.group_id, m.account_id, m.status, a.name FROM share_member m LEFT JOIN account a ON a.id = m.account_id
       WHERE m.group_id IN (${marks}) AND ?1 = ?1 ORDER BY m.rowid`,
    ).bind(accountId, ...ids).all<{ group_id: string; account_id: string; status: string; name: string | null }>();
    const nudges = await env.DB.prepare(
      `SELECT n.group_id, n.from_id, n.to_id, n.sent, n.scheduled, a.name AS from_name
       FROM share_nudge n LEFT JOIN account a ON a.id = n.from_id
       WHERE n.group_id IN (${marks}) AND (n.from_id = ?1 OR n.to_id = ?1)`,
    ).bind(accountId, ...ids).all<{ group_id: string; from_id: string; to_id: string; sent: number; scheduled: string; from_name: string | null }>();

    for (const group of chunk) {
      const mine = nudges.results.filter((n) => n.group_id === group.id);
      // Taken off it (L2, or when we parted ways in block.ts): to me it's as if it was cancelled,
      // so it leaves my phone, calendar too.
      const gone = group.status === "removed";
      out.push({
        id: group.id,
        kind: group.kind,
        createdBy: group.created_by,
        cancelled: group.deleted_at !== null || gone,
        viewOnly: group.view_only === 1,
        myStatus: group.status,
        // Someone taken off (L2, or when we parted ways) isn't shown to the others, nor is
        // someone hidden from me by a block.
        members: gone ? [] : members.results.filter((m) => m.group_id === group.id && m.status !== "removed" && !hidden.has(m.account_id))
          .map((m) => ({ id: m.account_id, name: m.name, status: m.status, me: m.account_id === accountId })),
        nudgesForMe: group.status === "going"
          ? mine.filter((n) => n.to_id === accountId)
            .map((n) => ({ from: n.from_id, fromName: n.from_name, minutesBefore: parseMinutes(n.scheduled) }))
            .filter((n) => n.minutesBefore.length > 0)
          : [],
        myNudges: mine.filter((n) => n.from_id === accountId)
          .map((n) => ({ to: n.to_id, sent: n.sent, minutesBefore: parseMinutes(n.scheduled) })),
      });
    }
  }

  // Not for me: anything for me (a gift), and claims on my own can-see-only list.
  const rows = await env.DB.prepare(
    `SELECT r.kind, r.id, r.group_id, r.data, r.deleted_at FROM share_row r
     JOIN share_member m ON m.group_id = r.group_id AND m.account_id = ?1
     JOIN share_group g ON g.id = r.group_id
     WHERE (m.status = 'going' OR (m.status IN ('invited', 'maybe') AND r.kind IN ('event', 'list')))
       AND (r.rev > ?2 OR m.rev > ?2)
       AND NOT (r.kind IN ('listEntry', 'claim', 'rating', 'comment') AND json_extract(r.data, '$.forAccount') IS ?1)
       AND NOT (r.kind = 'claim' AND g.view_only = 1 AND g.created_by = ?1)
     ORDER BY r.rev`,
  ).bind(accountId, since).all<{ kind: RowKind; id: string; group_id: string; data: string; deleted_at: string | null }>();

  // Claims, ratings and comments by someone hidden from me stay out too.
  const visible = hidden.size === 0 ? rows.results : rows.results.filter((row) => {
    if (!OWN_PREFIX[row.kind]) return true;
    const by = (JSON.parse(row.data) as { by?: unknown }).by;
    return typeof by !== "string" || !hidden.has(by);
  });
  return {
    groups: out,
    rows: visible.map((row): SharedRow => ({
      kind: row.kind, id: row.id, groupId: row.group_id, deleted: row.deleted_at !== null, data: JSON.parse(row.data),
    })),
  };
}

// MARK: - Routes

type Revision = { rev: number; bump: D1PreparedStatement };

async function nextRevision(env: FriendsEnv): Promise<Revision> {
  const current = (await env.DB.prepare("SELECT value FROM meta WHERE key = 'rev'").first<number>("value")) ?? 0;
  const rev = current + 1;
  return {
    rev,
    bump: env.DB.prepare(
      "INSERT INTO meta (key, value) VALUES ('rev', ?1) ON CONFLICT (key) DO UPDATE SET value = MAX(value, excluded.value)",
    ).bind(rev),
  };
}

/** Shares an event or a list I have, and invites friends to it. */
export async function createShare(
  request: Request, env: FriendsEnv, accountId: string, push: PushSender = sendPush, now = new Date(),
): Promise<Response> {
  const body = (await readJson(request)) as Record<string, unknown> | null;
  let rows: ShareRowPush[];
  try {
    rows = parseShareRows(body?.rows);
  } catch (error) {
    return Response.json({ error: "bad_request", detail: String(error) }, { status: 400 });
  }
  const kind = body?.kind;
  const id = body?.id;
  if ((kind !== "event" && kind !== "list") || typeof id !== "string" || !ID.test(id)) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const main = rows.find((row) => row.kind === kind && row.id === id && !row.deletedAt);
  if (!main || rows.some((row) => row.groupId !== id || groupKindFor(row.kind) !== kind)) {
    return Response.json({ error: "bad_request", detail: "rows must be this event or list" }, { status: 400 });
  }
  const invite = Array.isArray(body?.invite) ? body.invite.filter((x): x is string => typeof x === "string").slice(0, 20) : [];
  for (const friendId of invite) {
    if (friendId === accountId || !(await areFriends(env, accountId, friendId))) {
      return Response.json({ error: "not_friends" }, { status: 403 });
    }
  }

  const existing = await env.DB.prepare("SELECT created_by, deleted_at FROM share_group WHERE id = ?1")
    .bind(id).first<{ created_by: string; deleted_at: string | null }>();
  if (existing) {
    // Already shared: if I'm on it, this just invites more people. On a list, only its owner.
    const status = await memberStatus(env, id, accountId);
    if (status !== "going" || existing.deleted_at || (kind === "list" && existing.created_by !== accountId)) {
      return Response.json({ error: "not_yours" }, { status: 403 });
    }
  }

  const at = now.toISOString();
  const { rev, bump } = await nextRevision(env);
  const statements: D1PreparedStatement[] = [];
  if (!existing) {
    statements.push(
      env.DB.prepare("INSERT INTO share_group (id, kind, created_by, created_at, rev) VALUES (?1, ?2, ?3, ?4, ?5)")
        .bind(id, kind, accountId, at, rev),
      env.DB.prepare(
        "INSERT INTO share_member (group_id, account_id, status, updated_at, rev) VALUES (?1, ?2, 'going', ?3, ?4)",
      ).bind(id, accountId, at, rev),
    );
    for (const row of rows) {
      statements.push(env.DB.prepare(
        `INSERT INTO share_row (kind, id, group_id, data, updated_at, deleted_at, rev) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
         ON CONFLICT (kind, id) DO NOTHING`,
      ).bind(row.kind, row.id, id, JSON.stringify(row.data), row.updatedAt, row.deletedAt, rev));
    }
    // It lives in the shared tables now: the private backup copy goes, so there's one.
    if (kind === "event") {
      statements.push(env.DB.prepare("DELETE FROM item WHERE id = ?1 AND account_id = ?2").bind(id, accountId));
    } else {
      statements.push(
        env.DB.prepare("DELETE FROM record WHERE account_id = ?1 AND kind = 'list' AND id = ?2").bind(accountId, id),
        env.DB.prepare(
          "DELETE FROM record WHERE account_id = ?1 AND kind = 'listEntry' AND json_extract(data, '$.listId') = ?2",
        ).bind(accountId, id),
      );
    }
  }
  const invited: string[] = [];
  for (const friendId of invite) {
    const statement = await inviteStatement(env, id, friendId, accountId, at, rev);
    if (statement) {
      statements.push(statement);
      invited.push(friendId);
    }
  }
  statements.push(env.DB.prepare("UPDATE share_group SET rev = ?1 WHERE id = ?2").bind(rev, id), bump);
  await env.DB.batch(statements);

  await tellInvited(env, accountId, invited, id, titleOf(main.data), body?.summary, push);
  return Response.json({ ok: true, invited });
}

/** Invites a friend, or asks again after a no ("let's try again"). */
/** Anyone going can invite to an event; only the owner decides who's on a list (51.9). */
async function mayInvite(env: FriendsEnv, groupId: string, accountId: string): Promise<boolean> {
  const group = await env.DB.prepare("SELECT kind, created_by FROM share_group WHERE id = ?1")
    .bind(groupId).first<{ kind: string; created_by: string }>();
  return !!group && (group.kind !== "list" || group.created_by === accountId);
}

export async function inviteToShare(
  request: Request, env: FriendsEnv, accountId: string, push: PushSender = sendPush, now = new Date(),
): Promise<Response> {
  const body = (await readJson(request)) as Record<string, unknown> | null;
  const groupId = body?.groupId;
  const friendId = body?.friendId;
  if (typeof groupId !== "string" || typeof friendId !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  if (!(await isOpen(env, groupId)) || (await memberStatus(env, groupId, accountId)) !== "going"
      || !(await mayInvite(env, groupId, accountId))) {
    return Response.json({ error: "not_yours" }, { status: 403 });
  }
  if (friendId === accountId || !(await areFriends(env, accountId, friendId))) {
    return Response.json({ error: "not_friends" }, { status: 403 });
  }
  const at = now.toISOString();
  const { rev, bump } = await nextRevision(env);
  const statement = await inviteStatement(env, groupId, friendId, accountId, at, rev);
  if (!statement) return Response.json({ error: "too_many_invites" }, { status: 429 });
  await env.DB.batch([statement, env.DB.prepare("UPDATE share_group SET rev = ?1 WHERE id = ?2").bind(rev, groupId), bump]);
  const main = await mainRow(env, groupId);
  await tellInvited(env, accountId, [friendId], groupId, titleOf(main), body?.summary, push);
  return Response.json({ ok: true });
}

/** Yes, maybe, or can't go (36.2). Changed anytime, even after saying no. Maybe is for events only. */
export async function answerShare(
  request: Request, env: FriendsEnv, accountId: string, push: PushSender = sendPush, now = new Date(),
): Promise<Response> {
  const body = (await readJson(request)) as Record<string, unknown> | null;
  const groupId = body?.groupId;
  const answer = body?.answer === "yes" || body?.answer === "maybe" || body?.answer === "no" ? body.answer
    : typeof body?.going === "boolean" ? (body.going ? "yes" : "no") : null;
  if (typeof groupId !== "string" || !answer) return Response.json({ error: "bad_request" }, { status: 400 });
  const status = await memberStatus(env, groupId, accountId);
  if (!status || !["invited", "going", "maybe", "declined"].includes(status)) {
    return Response.json({ error: "not_invited" }, { status: 403 });
  }
  const next = answer === "yes" ? "going" : answer === "maybe" ? "maybe" : "declined";
  if (next === "maybe") {
    const kind = await env.DB.prepare("SELECT kind FROM share_group WHERE id = ?1").bind(groupId).first<string>("kind");
    if (kind !== "event") return Response.json({ error: "bad_request" }, { status: 400 });
  }
  if (next === status) return Response.json({ ok: true });

  const { rev, bump } = await nextRevision(env);
  await env.DB.batch([
    env.DB.prepare("UPDATE share_member SET status = ?1, updated_at = ?2, rev = ?3 WHERE group_id = ?4 AND account_id = ?5")
      .bind(next, now.toISOString(), rev, groupId, accountId),
    env.DB.prepare("UPDATE share_group SET rev = ?1 WHERE id = ?2").bind(rev, groupId),
    bump,
  ]);
  const others = await otherMembers(env, groupId, accountId);
  // L2: leaving a list is quiet. Events still say who's in or can't make it.
  const quiet = next === "declined" && (await env.DB.prepare("SELECT kind FROM share_group WHERE id = ?1").bind(groupId).first<string>("kind")) === "list";
  if (others.length > 0 && !quiet) {
    const name = await nameOf(env, accountId);
    const title = titleOf(await mainRow(env, groupId)) ?? "your plan";
    await push(env, others, {
      title: next === "going" ? `${name} is in` : next === "maybe" ? `${name} might come` : `${name} can't make it`,
      body: title,
      groupId,
      from: { id: accountId, name },
    });
  }
  return Response.json({ ok: true });
}

/** L2: the owner takes someone off a list. They aren't told; it just leaves their phone. */
export async function removeFromList(request: Request, env: FriendsEnv, accountId: string, now = new Date()): Promise<Response> {
  const body = (await readJson(request)) as Record<string, unknown> | null;
  const groupId = body?.groupId;
  const who = body?.who;
  if (typeof groupId !== "string" || typeof who !== "string" || who === accountId) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const group = await env.DB.prepare("SELECT kind, created_by, deleted_at FROM share_group WHERE id = ?1")
    .bind(groupId).first<{ kind: string; created_by: string; deleted_at: string | null }>();
  if (!group || group.kind !== "list" || group.created_by !== accountId || group.deleted_at !== null) {
    return Response.json({ error: "not_yours" }, { status: 403 });
  }
  const status = await memberStatus(env, groupId, who);
  if (!status || status === "removed") return Response.json({ ok: true });
  const { rev, bump } = await nextRevision(env);
  await env.DB.batch([
    env.DB.prepare("UPDATE share_member SET status = 'removed', updated_at = ?1, rev = ?2 WHERE group_id = ?3 AND account_id = ?4")
      .bind(now.toISOString(), rev, groupId, who),
    env.DB.prepare("DELETE FROM share_nudge WHERE group_id = ?1 AND (from_id = ?2 OR to_id = ?2)").bind(groupId, who),
    env.DB.prepare("UPDATE share_group SET rev = ?1 WHERE id = ?2").bind(rev, groupId),
    bump,
  ]);
  return Response.json({ ok: true });
}

/**
 * L1: deleting my account deletes the lists I shared, for everyone: each is marked gone, so
 * every phone on it takes it off at its next sync, and the sweep erases it a week later.
 * Telling people is done once, by the account delete (see account.ts), not here.
 */
export async function hostedListDeletes(env: FriendsEnv, accountId: string, now = new Date()): Promise<D1PreparedStatement[]> {
  const any = await env.DB.prepare("SELECT 1 AS yes FROM share_group WHERE created_by = ?1 AND kind = 'list' AND deleted_at IS NULL LIMIT 1")
    .bind(accountId).first<number>("yes");
  if (any === null) return [];
  const { rev, bump } = await nextRevision(env);
  const at = now.toISOString();
  return [
    env.DB.prepare("UPDATE share_group SET deleted_at = ?1, rev = ?2 WHERE created_by = ?3 AND kind = 'list' AND deleted_at IS NULL")
      .bind(at, rev, accountId),
    env.DB.prepare(
      `UPDATE share_row SET deleted_at = COALESCE(deleted_at, ?1), rev = ?2
       WHERE group_id IN (SELECT id FROM share_group WHERE created_by = ?3 AND kind = 'list')`,
    ).bind(at, rev, accountId),
    bump,
  ];
}

/** "Nudge Angel": right now, at most 3 times per person for the whole event. */
export async function nudgeNow(
  request: Request, env: FriendsEnv, accountId: string, push: PushSender = sendPush,
): Promise<Response> {
  const body = (await readJson(request)) as Record<string, unknown> | null;
  const groupId = body?.groupId;
  const to = body?.to;
  if (typeof groupId !== "string" || typeof to !== "string" || to === accountId) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  if (!(await canNudge(env, groupId, accountId, to))) return Response.json({ error: "not_on_it" }, { status: 403 });

  const { rev, bump } = await nextRevision(env);
  const results = await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO share_nudge (group_id, from_id, to_id, sent) VALUES (?1, ?2, ?3, 1)
       ON CONFLICT (group_id, from_id, to_id) DO UPDATE SET sent = sent + 1 WHERE share_nudge.sent < ?4`,
    ).bind(groupId, accountId, to, NUDGES_NOW),
    env.DB.prepare("UPDATE share_group SET rev = ?1 WHERE id = ?2").bind(rev, groupId),
    bump,
  ]);
  if ((results[0].meta?.changes ?? 0) === 0) return Response.json({ error: "no_nudges_left", left: 0 }, { status: 429 });
  const sent = (await env.DB.prepare("SELECT sent FROM share_nudge WHERE group_id = ?1 AND from_id = ?2 AND to_id = ?3")
    .bind(groupId, accountId, to).first<number>("sent")) ?? NUDGES_NOW;

  const name = await nameOf(env, accountId);
  const title = titleOf(await mainRow(env, groupId)) ?? "your plan";
  const text = typeof body?.text === "string" && body.text.trim() ? clip(body.text, 140) : `Don't forget: ${title}`;
  await push(env, [to], { title: `👋 ${name} nudged you`, body: text, groupId, from: { id: accountId, name } });
  return Response.json({ ok: true, left: Math.max(0, NUDGES_NOW - sent) });
}

/** "1 week before, 1 day before": the other phone sets these reminders itself. */
export async function setScheduledNudges(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const body = (await readJson(request)) as Record<string, unknown> | null;
  const groupId = body?.groupId;
  const to = body?.to;
  const minutes = cleanMinutes(body?.minutesBefore);
  if (typeof groupId !== "string" || typeof to !== "string" || to === accountId || minutes === null) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  if (!(await canNudge(env, groupId, accountId, to))) return Response.json({ error: "not_on_it" }, { status: 403 });
  const { rev, bump } = await nextRevision(env);
  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO share_nudge (group_id, from_id, to_id, scheduled) VALUES (?1, ?2, ?3, ?4)
       ON CONFLICT (group_id, from_id, to_id) DO UPDATE SET scheduled = excluded.scheduled`,
    ).bind(groupId, accountId, to, JSON.stringify(minutes)),
    env.DB.prepare("UPDATE share_group SET rev = ?1 WHERE id = ?2").bind(rev, groupId),
    bump,
  ]);
  return Response.json({ ok: true, minutesBefore: minutes });
}

/** "Others can only look": only the person who shared the list can turn it on or off. */
export async function setViewOnly(request: Request, env: FriendsEnv, accountId: string): Promise<Response> {
  const body = (await readJson(request)) as Record<string, unknown> | null;
  const groupId = body?.groupId;
  if (typeof groupId !== "string" || typeof body?.on !== "boolean") {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const group = await env.DB.prepare("SELECT kind, created_by, deleted_at FROM share_group WHERE id = ?1")
    .bind(groupId).first<{ kind: string; created_by: string; deleted_at: string | null }>();
  if (!group || group.kind !== "list" || group.deleted_at || group.created_by !== accountId) {
    return Response.json({ error: "not_yours" }, { status: 403 });
  }
  const { rev, bump } = await nextRevision(env);
  await env.DB.batch([
    env.DB.prepare("UPDATE share_group SET view_only = ?1, rev = ?2 WHERE id = ?3").bind(body.on ? 1 : 0, rev, groupId),
    bump,
  ]);
  return Response.json({ ok: true, viewOnly: body.on });
}

/**
 * "Heading to the store": tells the others on a list so they can add things. It never
 * says where anyone is. At most once every 30 minutes per person per list.
 */
export async function headingToStore(
  request: Request, env: FriendsEnv, accountId: string, push: PushSender = sendPush, now = new Date(),
): Promise<Response> {
  const body = (await readJson(request)) as Record<string, unknown> | null;
  const groupId = body?.groupId;
  if (typeof groupId !== "string") return Response.json({ error: "bad_request" }, { status: 400 });
  const kind = await env.DB.prepare("SELECT kind FROM share_group WHERE id = ?1 AND deleted_at IS NULL")
    .bind(groupId).first<string>("kind");
  if (kind !== "list" || (await memberStatus(env, groupId, accountId)) !== "going") {
    return Response.json({ error: "not_on_it" }, { status: 403 });
  }
  const last = await env.DB.prepare("SELECT at FROM share_heading WHERE group_id = ?1 AND account_id = ?2")
    .bind(groupId, accountId).first<string>("at");
  if (last && now.getTime() - Date.parse(last) < HEADING_EVERY_MS) {
    return Response.json({ error: "too_soon" }, { status: 429 });
  }
  await env.DB.prepare(
    `INSERT INTO share_heading (group_id, account_id, at) VALUES (?1, ?2, ?3)
     ON CONFLICT (group_id, account_id) DO UPDATE SET at = excluded.at`,
  ).bind(groupId, accountId, now.toISOString()).run();
  const others = [];
  for (const id of await otherMembers(env, groupId, accountId)) {
    if (!(await isBlocked(env, accountId, id))) others.push(id);
  }
  if (others.length > 0) {
    const name = await nameOf(env, accountId);
    const list = titleOf(await mainRow(env, groupId)) ?? "the list";
    await push(env, others, {
      title: `🛒 ${name} is heading to the store`,
      body: `Need anything? Add it to ${list} now.`,
      groupId,
      from: { id: accountId, name },
    });
  }
  return Response.json({ ok: true, told: others.length });
}

// MARK: - Helpers

/** 5 minutes to 30 days before, at most 4, no repeats, longest first. Nil if it isn't a list. */
export function cleanMinutes(raw: unknown): number[] | null {
  if (!Array.isArray(raw)) return null;
  const minutes = [...new Set(raw.filter((m): m is number => Number.isInteger(m) && m >= 5 && m <= 43_200))];
  if (minutes.length !== raw.length || minutes.length > MAX_SCHEDULED) return null;
  return minutes.sort((a, b) => b - a);
}

function parseMinutes(text: string): number[] {
  try {
    return cleanMinutes(JSON.parse(text)) ?? [];
  } catch {
    return [];
  }
}

export function titleOf(data: unknown): string | null {
  const d = data as { title?: unknown; name?: unknown } | null;
  const title = typeof d?.title === "string" ? d.title : typeof d?.name === "string" ? d.name : null;
  return title ? clip(title, 60) : null;
}

async function memberStatus(env: FriendsEnv, groupId: string, accountId: string): Promise<string | null> {
  return env.DB.prepare("SELECT status FROM share_member WHERE group_id = ?1 AND account_id = ?2")
    .bind(groupId, accountId).first<string>("status");
}

async function isOpen(env: FriendsEnv, groupId: string): Promise<boolean> {
  const row = await env.DB.prepare("SELECT deleted_at FROM share_group WHERE id = ?1")
    .bind(groupId).first<{ deleted_at: string | null }>();
  return row !== null && row.deleted_at === null;
}

async function canNudge(env: FriendsEnv, groupId: string, from: string, to: string): Promise<boolean> {
  const kind = await env.DB.prepare("SELECT kind FROM share_group WHERE id = ?1 AND deleted_at IS NULL")
    .bind(groupId).first<string>("kind");
  return kind === "event"
    && !(await isBlocked(env, from, to))
    && (await memberStatus(env, groupId, from)) === "going"
    && (await memberStatus(env, groupId, to)) === "going";
}

async function mainRow(env: FriendsEnv, groupId: string): Promise<unknown> {
  const data = await env.DB.prepare("SELECT data FROM share_row WHERE id = ?1 AND kind IN ('event', 'list')")
    .bind(groupId).first<string>("data");
  return data ? JSON.parse(data) : null;
}

async function otherMembers(env: FriendsEnv, groupId: string, accountId: string): Promise<string[]> {
  const rows = await env.DB.prepare(
    `SELECT account_id FROM share_member m WHERE group_id = ?1 AND account_id <> ?2 AND status = 'going'
     AND NOT EXISTS (SELECT 1 FROM block b WHERE (b.account_id = ?2 AND b.blocked_id = m.account_id)
                                            OR (b.account_id = m.account_id AND b.blocked_id = ?2))`,
  ).bind(groupId, accountId).all<{ account_id: string }>();
  return rows.results.map((row) => row.account_id);
}

/** Invites (or re-invites) someone who isn't on it yet or said no. Nil when they can't be. */
async function inviteStatement(
  env: FriendsEnv, groupId: string, friendId: string, from: string, at: string, rev: number,
): Promise<D1PreparedStatement | null> {
  const row = await env.DB.prepare("SELECT status, invites FROM share_member WHERE group_id = ?1 AND account_id = ?2")
    .bind(groupId, friendId).first<{ status: string; invites: number }>();
  if (row && (row.status === "going" || row.invites >= MAX_INVITES)) return null;
  // Someone else on it can't bring back a person its host blocked (B1).
  const host = await env.DB.prepare("SELECT created_by FROM share_group WHERE id = ?1").bind(groupId).first<string>("created_by");
  if (host && host !== from && (await isBlocked(env, host, friendId))) return null;
  return env.DB.prepare(
    `INSERT INTO share_member (group_id, account_id, status, invited_by, invites, updated_at, rev)
     VALUES (?1, ?2, 'invited', ?3, 1, ?4, ?5)
     ON CONFLICT (group_id, account_id) DO UPDATE SET
       status = 'invited', invited_by = excluded.invited_by, invites = share_member.invites + 1,
       updated_at = excluded.updated_at, rev = excluded.rev`,
  ).bind(groupId, friendId, from, at, rev);
}

async function tellInvited(
  env: FriendsEnv, from: string, invited: string[], groupId: string, title: string | null, summary: unknown,
  push: PushSender,
): Promise<void> {
  if (invited.length === 0) return;
  const name = await nameOf(env, from);
  const body = typeof summary === "string" && summary.trim() ? clip(summary, 120) : (title ?? "Something to share");
  await push(env, invited, { title: `${name} invited you`, body, groupId, from: { id: from, name } });
}

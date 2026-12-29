// Push notifications through Apple (APNs): invites, changes to shared events, nudges.
//
//   POST /v1/push/token {token, sandbox, build?, quietStart?, quietEnd?, tz?} → this phone gets pushes (auth)
//
// Needs three secrets the owner sets with `wrangler secret put` (never in the repo):
//   APNS_KEY     the .p8 key from developer.apple.com → Keys (Apple Push Notifications service)
//   APNS_KEY_ID  that key's 10-character id
//   APNS_TEAM_ID the Apple team id
// Without them nothing is sent, and shared things still show up the next time the
// other phone syncs.

import { keepsActivity, recordActivity } from "./activity";

export interface PushEnv {
  DB: D1Database;
  APNS_KEY?: string;
  APNS_KEY_ID?: string;
  APNS_TEAM_ID?: string;
  APPLE_BUNDLE_ID?: string;
}

export type PushMessage = {
  title: string;
  body: string;
  /** What it's about, so tapping it can open the right thing. */
  groupId?: string;
  /** The friend it's from: the phone shows their face instead of the app's icon.
   *  Only their id (the phone already knows it) and the name it already shows. */
  from?: { id: string; name: string };
  /** A shared plan it's about (plans.ts), so tapping it opens that plan. */
  planId?: string;
  /** A to-do a friend sent (asks.ts): it's that to-do's id on my phone, so a tap opens it. */
  askId?: string;
  /** Which buttons show when it's pressed and held (the app registers them). */
  category?: string;
  /** Who it's about ("a:<id>" or "g:<id>"), for a button like 📍 Approve. */
  who?: string;
  /** "testflight": a tap opens TestFlight ("a new wait. is ready", updates.ts). */
  opens?: "testflight";
  /** What it's from, for the phone: "friends" (the default) syncs when it arrives;
   *  "chat" is a chat reply that finished after I left the app (replies.ts). */
  source?: "friends" | "chat";
  /** That chat reply, so the phone picks it up; also its collapse id, so it shows once. */
  replyId?: string;
  /** false: not kept in the bell's history (activity.ts). Kept by default when it's about something. */
  activity?: boolean;
};

/** How pushes leave this Worker; replaced in tests. */
export type PushSender = (env: PushEnv, accountIds: string[], message: PushMessage) => Promise<void>;

const DEFAULT_BUNDLE_ID = "com.waitplanner.wait";
const TOKEN = /^[0-9a-f]{64,200}$/;

export async function savePushToken(request: Request, env: PushEnv, accountId: string): Promise<Response> {
  let body: { token?: unknown; sandbox?: unknown; build?: unknown; quietStart?: unknown; quietEnd?: unknown; tz?: unknown };
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const token = typeof body.token === "string" ? body.token.toLowerCase() : "";
  if (!TOKEN.test(token)) return Response.json({ error: "bad_request" }, { status: 400 });
  // Which build this phone runs (builds before 13 don't say), for "a new wait. is ready".
  const build = buildNumber(body.build);
  // Quiet hours (minutes after midnight) and time zone: friends' pushes wait until they end (N12).
  const quiet = quietHours(body.quietStart, body.quietEnd, body.tz);
  // A phone that changed hands moves to the new account.
  await env.DB.prepare(
    `INSERT INTO push_token (token, account_id, sandbox, updated_at, build, quiet_start, quiet_end, tz)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
     ON CONFLICT (token) DO UPDATE SET account_id = excluded.account_id, sandbox = excluded.sandbox,
       updated_at = excluded.updated_at, build = excluded.build,
       quiet_start = excluded.quiet_start, quiet_end = excluded.quiet_end, tz = excluded.tz`,
  ).bind(token, accountId, body.sandbox === true ? 1 : 0, new Date().toISOString(), build,
    quiet?.start ?? null, quiet?.end ?? null, quiet?.tz ?? null).run();
  return Response.json({ ok: true });
}

/** Sends to every phone of these accounts. Never throws: a push is a bonus. */
export const sendPush: PushSender = async (env, accountIds, message) => {
  if (accountIds.length === 0) return;
  // In the bell's history too, even with notifications off or no push key.
  if (keepsActivity(message)) await recordActivity(env, accountIds, message);
  if (!canPush(env)) return;
  try {
    const placeholders = accountIds.map((_, i) => `?${i + 1}`).join(", ");
    const rows = await env.DB.prepare(
      `SELECT token, sandbox, quiet_start, quiet_end, tz FROM push_token WHERE account_id IN (${placeholders})`,
    ).bind(...accountIds).all<PushPhone & QuietRow>();
    const now = new Date();
    // A chat reply I'm waiting on comes right away; friends' news waits for my quiet hours to end.
    const held = message.source === "chat" ? [] : rows.results.filter((row) => quietEndsIn(row, now) !== null);
    const right = rows.results.filter((row) => !held.includes(row));
    if (held.length > 0) {
      const payload = JSON.stringify(apnsPayload(message));
      await env.DB.batch(held.map((row) => env.DB.prepare(
        "INSERT INTO push_later (token, sandbox, payload, send_at) VALUES (?1, ?2, ?3, ?4)",
      ).bind(row.token, row.sandbox, payload, new Date(now.getTime() + quietEndsIn(row, now)! * 60_000).toISOString())));
    }
    await sendToPhones(env, right, message);
  } catch (error) {
    console.error("wait. push failed", error);
  }
};

export type PushPhone = { token: string; sandbox: number };
type QuietRow = { quiet_start: number | null; quiet_end: number | null; tz: string | null };

/** Quiet hours a phone sent, if they make sense. */
export function quietHours(start: unknown, end: unknown, tz: unknown): { start: number; end: number; tz: string } | null {
  const minute = (v: unknown) => typeof v === "number" && Number.isInteger(v) && v >= 0 && v < 1440;
  if (!minute(start) || !minute(end) || start === end || typeof tz !== "string" || tz.length > 64) return null;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: tz });
  } catch {
    return null;
  }
  return { start: start as number, end: end as number, tz };
}

/** Minutes until this phone's quiet hours end, or null when it isn't in them now. */
export function quietEndsIn(row: QuietRow, now: Date): number | null {
  if (row.quiet_start === null || row.quiet_end === null || !row.tz) return null;
  let local: number;
  try {
    const parts = new Intl.DateTimeFormat("en-US", { timeZone: row.tz, hour: "numeric", minute: "numeric", hourCycle: "h23" })
      .formatToParts(now);
    const get = (type: string) => Number(parts.find((p) => p.type === type)?.value ?? 0);
    local = get("hour") * 60 + get("minute");
  } catch {
    return null;
  }
  const { quiet_start: start, quiet_end: end } = row;
  const inQuiet = start > end ? local >= start || local < end : local >= start && local < end;
  if (!inQuiet) return null;
  return (end - local + 1440) % 1440 || 1440;
}

/**
 * Every minute: pushes held during quiet hours whose time came. One goes as itself;
 * more than one for the same phone go as one line, so the morning isn't a pile (N12).
 */
export async function sendLaterPushes(env: PushEnv, now = new Date()): Promise<void> {
  const due = (await env.DB.prepare("SELECT id, token, sandbox, payload FROM push_later WHERE send_at <= ?1 ORDER BY id LIMIT 500")
    .bind(now.toISOString()).all<{ id: number; token: string; sandbox: number; payload: string }>()).results;
  if (due.length === 0) return;
  await env.DB.batch(due.map((row) => env.DB.prepare("DELETE FROM push_later WHERE id = ?1").bind(row.id)));
  if (!canPush(env)) return;
  const byPhone = new Map<string, typeof due>();
  for (const row of due) byPhone.set(row.token, [...(byPhone.get(row.token) ?? []), row]);
  for (const rows of byPhone.values()) {
    const phone = { token: rows[0].token, sandbox: rows[0].sandbox };
    const payload = rows.length === 1 ? rows[0].payload : JSON.stringify(apnsPayload({
      title: "While you were quiet",
      body: `${rows.length} updates from friends. Tap to see them.`,
      activity: false,
    }));
    try {
      await sendPayloads(env, [phone], payload, {});
    } catch (error) {
      console.error("wait. later push failed", error);
    }
  }
}

/**
 * I changed something on one phone: my other phones hear it quietly and sync, so they
 * don't ring for what I already did (N6). At most once a minute per phone.
 */
export async function pingMyOtherPhones(env: PushEnv, accountId: string, exceptToken: string | null, now = new Date()): Promise<void> {
  if (!canPush(env)) return;
  try {
    const since = new Date(now.getTime() - 60_000).toISOString();
    const phones = (await env.DB.prepare(
      `SELECT token, sandbox FROM push_token WHERE account_id = ?1 AND token <> ?2 AND (pinged_at IS NULL OR pinged_at < ?3)`,
    ).bind(accountId, exceptToken ?? "", since).all<PushPhone>()).results;
    if (phones.length === 0) return;
    await env.DB.batch(phones.map((p) => env.DB.prepare("UPDATE push_token SET pinged_at = ?1 WHERE token = ?2").bind(now.toISOString(), p.token)));
    await sendPayloads(env, phones, JSON.stringify({ aps: { "content-available": 1 }, source: "sync" }), { background: true });
  } catch (error) {
    console.error("wait. sync ping failed", error);
  }
}

/** Apple's push key is set up (three secrets). Without it nothing is sent. */
export function canPush(env: PushEnv): boolean {
  return Boolean(env.APNS_KEY && env.APNS_KEY_ID && env.APNS_TEAM_ID);
}

/** Sends to these phones. Throws only if Apple's key itself can't be used. */
export async function sendToPhones(env: PushEnv, phones: PushPhone[], message: PushMessage): Promise<void> {
  const collapse = message.replyId ? message.replyId.slice(0, 64) : undefined;
  await sendPayloads(env, phones, JSON.stringify(apnsPayload(message)), { collapse });
}

/** Sends a ready payload. `background`: a silent "sync now" (no alert, low priority). */
async function sendPayloads(
  env: PushEnv, phones: PushPhone[], payload: string, options: { collapse?: string; background?: boolean },
): Promise<void> {
  if (!env.APNS_KEY || !env.APNS_KEY_ID || !env.APNS_TEAM_ID || phones.length === 0) return;
  const jwt = await providerToken(env.APNS_KEY, env.APNS_KEY_ID, env.APNS_TEAM_ID);
  await Promise.all(phones.map(async (row) => {
    const host = row.sandbox ? "api.sandbox.push.apple.com" : "api.push.apple.com";
    const response = await fetch(`https://${host}/3/device/${row.token}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${jwt}`,
        "apns-topic": env.APPLE_BUNDLE_ID ?? DEFAULT_BUNDLE_ID,
        "apns-push-type": options.background ? "background" : "alert",
        "apns-priority": options.background ? "5" : "10",
        ...(options.collapse ? { "apns-collapse-id": options.collapse } : {}),
      },
      body: payload,
    });
    // The app was deleted or the token is stale: stop sending to it.
    if (response.status === 410 || response.status === 400) {
      const reason = await response.text();
      if (response.status === 410 || reason.includes("BadDeviceToken")) {
        await env.DB.prepare("DELETE FROM push_token WHERE token = ?1").bind(row.token).run();
      }
    }
  }));
}

/** A build number the app sent ("13" or 13), or null. */
export function buildNumber(value: unknown): number | null {
  const number = typeof value === "string" ? Number(value) : value;
  return typeof number === "number" && Number.isInteger(number) && number > 0 && number < 1_000_000 ? number : null;
}

export function apnsPayload(message: PushMessage) {
  return {
    aps: {
      alert: { title: clip(message.title, 80), body: clip(message.body, 180) },
      sound: "default",
      // Lets the app sync in the background, so the change is already there when opened.
      "content-available": 1,
      // The phone adds the friend's face before showing it (WaitNotify).
      ...(message.from ? { "mutable-content": 1 } : {}),
      ...(message.category ? { category: message.category } : {}),
    },
    source: message.source ?? "friends",
    ...(message.replyId ? { replyId: message.replyId } : {}),
    ...(message.groupId ? { groupId: message.groupId } : {}),
    ...(message.planId ? { planId: message.planId } : {}),
    ...(message.askId ? { askId: message.askId } : {}),
    ...(message.who ? { who: message.who } : {}),
    ...(message.opens ? { opens: message.opens } : {}),
    ...(message.from ? { from: { id: message.from.id, name: clip(message.from.name, 40) } } : {}),
  };
}

export function clip(text: string, max: number): string {
  const clean = text.replace(/\s+/g, " ").trim();
  return clean.length <= max ? clean : `${clean.slice(0, max - 1)}…`;
}

// MARK: - Apple's provider token (ES256 JWT), reused for 50 minutes

let cached: { jwt: string; at: number; keyId: string } | null = null;

export async function providerToken(p8: string, keyId: string, teamId: string, now = Date.now()): Promise<string> {
  if (cached && cached.keyId === keyId && now - cached.at < 50 * 60_000) return cached.jwt;
  const der = pemBytes(p8);
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const header = base64url(JSON.stringify({ alg: "ES256", kid: keyId }));
  const claims = base64url(JSON.stringify({ iss: teamId, iat: Math.floor(now / 1000) }));
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${header}.${claims}`));
  const jwt = `${header}.${claims}.${base64url(new Uint8Array(signature))}`;
  cached = { jwt, at: now, keyId };
  return jwt;
}

function pemBytes(pem: string): ArrayBuffer {
  const base64 = pem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const binary = atob(base64);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0)).buffer;
}

function base64url(data: string | Uint8Array): string {
  const bytes = typeof data === "string" ? new TextEncoder().encode(data) : data;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

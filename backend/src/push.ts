// Push notifications through Apple (APNs): invites, changes to shared events, nudges.
//
//   POST /v1/push/token {token, sandbox} → this phone gets pushes   (auth)
//
// Needs three secrets the owner sets with `wrangler secret put` (never in the repo):
//   APNS_KEY     the .p8 key from developer.apple.com → Keys (Apple Push Notifications service)
//   APNS_KEY_ID  that key's 10-character id
//   APNS_TEAM_ID the Apple team id
// Without them nothing is sent, and shared things still show up the next time the
// other phone syncs.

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
  /** Which buttons show when it's pressed and held (the app registers them). */
  category?: string;
  /** Who it's about ("a:<id>" or "g:<id>"), for a button like 📍 Approve. */
  who?: string;
};

/** How pushes leave this Worker; replaced in tests. */
export type PushSender = (env: PushEnv, accountIds: string[], message: PushMessage) => Promise<void>;

const DEFAULT_BUNDLE_ID = "com.waitplanner.wait";
const TOKEN = /^[0-9a-f]{64,200}$/;

export async function savePushToken(request: Request, env: PushEnv, accountId: string): Promise<Response> {
  let body: { token?: unknown; sandbox?: unknown };
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const token = typeof body.token === "string" ? body.token.toLowerCase() : "";
  if (!TOKEN.test(token)) return Response.json({ error: "bad_request" }, { status: 400 });
  // A phone that changed hands moves to the new account.
  await env.DB.prepare(
    `INSERT INTO push_token (token, account_id, sandbox, updated_at) VALUES (?1, ?2, ?3, ?4)
     ON CONFLICT (token) DO UPDATE SET account_id = excluded.account_id, sandbox = excluded.sandbox, updated_at = excluded.updated_at`,
  ).bind(token, accountId, body.sandbox === true ? 1 : 0, new Date().toISOString()).run();
  return Response.json({ ok: true });
}

/** Sends to every phone of these accounts. Never throws: a push is a bonus. */
export const sendPush: PushSender = async (env, accountIds, message) => {
  if (!env.APNS_KEY || !env.APNS_KEY_ID || !env.APNS_TEAM_ID || accountIds.length === 0) return;
  try {
    const placeholders = accountIds.map((_, i) => `?${i + 1}`).join(", ");
    const rows = await env.DB.prepare(`SELECT token, sandbox FROM push_token WHERE account_id IN (${placeholders})`)
      .bind(...accountIds).all<{ token: string; sandbox: number }>();
    if (rows.results.length === 0) return;
    const jwt = await providerToken(env.APNS_KEY, env.APNS_KEY_ID, env.APNS_TEAM_ID);
    const payload = JSON.stringify(apnsPayload(message));
    await Promise.all(rows.results.map(async (row) => {
      const host = row.sandbox ? "api.sandbox.push.apple.com" : "api.push.apple.com";
      const response = await fetch(`https://${host}/3/device/${row.token}`, {
        method: "POST",
        headers: {
          authorization: `bearer ${jwt}`,
          "apns-topic": env.APPLE_BUNDLE_ID ?? DEFAULT_BUNDLE_ID,
          "apns-push-type": "alert",
          "apns-priority": "10",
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
  } catch (error) {
    console.error("wait. push failed", error);
  }
};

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
    source: "friends",
    ...(message.groupId ? { groupId: message.groupId } : {}),
    ...(message.planId ? { planId: message.planId } : {}),
    ...(message.who ? { who: message.who } : {}),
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

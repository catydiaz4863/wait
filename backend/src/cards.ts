// Big cards (Live Activities) on the lock screen, started by the server while the app
// is closed. iOS only lets an app start one while it's open, or by a push from its server.
//
//   POST /v1/cards {token?, sandbox, cards: [...]} → the next day's cards   (auth)
//
// The phone works out each card (what it says, when it shows) and sends the list
// whenever something changes; this only keeps it and sends each one at its time. A
// cron runs `sendDueCards` every minute (`triggers` in wrangler.jsonc). Rows are
// deleted once their card ends, and with the account.

import { type PushEnv, clip, providerToken } from "./push";

const DEFAULT_BUNDLE_ID = "com.waitplanner.wait";
const TOKEN = /^[0-9a-f]{64,400}$/;
const MAX_CARDS = 12;
const KINDS = new Set(["plan", "todo", "evening"]);

export type CardAttributes = { itemID: string; kind: string; accent: number };
export type CardState = { title: string; subtitle: string; startsAt: number; lines: string[] };
export type Card = {
  key: string;
  fireAt: number;
  staleAt: number;
  endAt: number;
  attributes: CardAttributes;
  state: CardState;
};

/** How cards leave this Worker; replaced in tests. Returns false when the token is dead. */
export type CardSender = (env: PushEnv, token: { token: string; sandbox: number }, payload: unknown) => Promise<boolean>;

export async function saveCards(request: Request, env: PushEnv, accountId: string): Promise<Response> {
  let body: { token?: unknown; sandbox?: unknown; cards?: unknown };
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const cards = Array.isArray(body.cards) ? body.cards.slice(0, MAX_CARDS).map(parseCard) : null;
  if (!cards || cards.some((card) => card === null)) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const statements: D1PreparedStatement[] = [];
  if (typeof body.token === "string") {
    const token = body.token.toLowerCase();
    if (!TOKEN.test(token)) return Response.json({ error: "bad_request" }, { status: 400 });
    statements.push(env.DB.prepare(
      `INSERT INTO card_token (token, account_id, sandbox, updated_at) VALUES (?1, ?2, ?3, ?4)
       ON CONFLICT (token) DO UPDATE SET account_id = excluded.account_id, sandbox = excluded.sandbox, updated_at = excluded.updated_at`,
    ).bind(token, accountId, body.sandbox === true ? 1 : 0, new Date().toISOString()));
  }
  // The new list replaces the cards not sent yet. Sent ones stay sent.
  statements.push(env.DB.prepare("DELETE FROM live_card WHERE account_id = ?1 AND sent = 0").bind(accountId));
  for (const card of cards as Card[]) {
    statements.push(env.DB.prepare(
      `INSERT INTO live_card (account_id, key, fire_at, stale_at, end_at, attributes, state)
       VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7) ON CONFLICT (account_id, key) DO NOTHING`,
    ).bind(accountId, card.key, card.fireAt, card.staleAt, card.endAt,
      JSON.stringify(card.attributes), JSON.stringify(card.state)));
  }
  await env.DB.batch(statements);
  return Response.json({ ok: true });
}

export function parseCard(raw: unknown): Card | null {
  if (!raw || typeof raw !== "object") return null;
  const card = raw as Record<string, unknown>;
  const attributes = card.attributes as Record<string, unknown> | undefined;
  const state = card.state as Record<string, unknown> | undefined;
  const isTime = (value: unknown) => typeof value === "number" && Number.isFinite(value) && value >= 0;
  if (typeof card.key !== "string" || card.key.length === 0 || card.key.length > 100) return null;
  if (!isTime(card.fireAt) || !isTime(card.staleAt) || !isTime(card.endAt)) return null;
  if (!attributes || !state) return null;
  if (typeof attributes.itemID !== "string" || attributes.itemID.length > 64) return null;
  if (typeof attributes.kind !== "string" || !KINDS.has(attributes.kind)) return null;
  if (typeof attributes.accent !== "number" || !Number.isInteger(attributes.accent)) return null;
  if (typeof state.title !== "string" || typeof state.subtitle !== "string" || !isTime(state.startsAt)) return null;
  const lines = Array.isArray(state.lines) ? state.lines.filter((line): line is string => typeof line === "string") : [];
  return {
    key: card.key,
    fireAt: Math.floor(card.fireAt as number),
    staleAt: Math.floor(card.staleAt as number),
    endAt: Math.floor(card.endAt as number),
    attributes: { itemID: attributes.itemID, kind: attributes.kind, accent: attributes.accent & 0xffffff },
    state: {
      title: clip(state.title, 120),
      subtitle: clip(state.subtitle, 200),
      startsAt: state.startsAt as number,
      lines: lines.slice(0, 3).map((line) => clip(line, 120)),
    },
  };
}

/** What Apple gets to start one card. The alert has no sound: the reminder already rang. */
export function startPayload(card: Card, now: number) {
  return {
    aps: {
      timestamp: now,
      event: "start",
      "attributes-type": "WaitCardAttributes",
      attributes: card.attributes,
      "content-state": card.state,
      "stale-date": card.staleAt,
      "dismissal-date": card.endAt,
      alert: { title: card.state.title, body: card.state.subtitle || card.state.title },
    },
  };
}

/** Every minute: start the cards whose time came, forget the ones that ended. */
export async function sendDueCards(env: PushEnv, now = Math.floor(Date.now() / 1000), send: CardSender = sendCard) {
  await env.DB.prepare("DELETE FROM live_card WHERE end_at <= ?1").bind(now).run();
  const due = await env.DB.prepare(
    `SELECT account_id, key, fire_at, stale_at, end_at, attributes, state FROM live_card
     WHERE sent = 0 AND fire_at <= ?1 AND end_at > ?1 LIMIT 200`,
  ).bind(now).all<{ account_id: string; key: string; fire_at: number; stale_at: number; end_at: number; attributes: string; state: string }>();
  for (const row of due.results) {
    // Marked first, so a slow send never sends it twice.
    await env.DB.prepare("UPDATE live_card SET sent = 1 WHERE account_id = ?1 AND key = ?2").bind(row.account_id, row.key).run();
    const card: Card = {
      key: row.key, fireAt: row.fire_at, staleAt: row.stale_at, endAt: row.end_at,
      attributes: JSON.parse(row.attributes), state: JSON.parse(row.state),
    };
    const tokens = await env.DB.prepare("SELECT token, sandbox FROM card_token WHERE account_id = ?1")
      .bind(row.account_id).all<{ token: string; sandbox: number }>();
    const payload = startPayload(card, now);
    for (const token of tokens.results) {
      const alive = await send(env, token, payload);
      if (!alive) await env.DB.prepare("DELETE FROM card_token WHERE token = ?1").bind(token.token).run();
    }
  }
}

const sendCard: CardSender = async (env, token, payload) => {
  if (!env.APNS_KEY || !env.APNS_KEY_ID || !env.APNS_TEAM_ID) return true;
  try {
    const jwt = await providerToken(env.APNS_KEY, env.APNS_KEY_ID, env.APNS_TEAM_ID);
    const host = token.sandbox ? "api.sandbox.push.apple.com" : "api.push.apple.com";
    const response = await fetch(`https://${host}/3/device/${token.token}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${jwt}`,
        "apns-topic": `${env.APPLE_BUNDLE_ID ?? DEFAULT_BUNDLE_ID}.push-type.liveactivity`,
        "apns-push-type": "liveactivity",
        "apns-priority": "10",
      },
      body: JSON.stringify(payload),
    });
    if (response.status === 410) return false;
    if (response.status === 400) return !(await response.text()).includes("BadDeviceToken");
    return true;
  } catch (error) {
    console.error("wait. card push failed", error);
    return true;
  }
};

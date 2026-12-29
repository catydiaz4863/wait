// Accounts: Sign in with Apple.
//
//   POST   /v1/auth/apple  → { identityToken, nonce } → { token, accountId, isNew, isOwner }   (no auth)
//   POST   /v1/auth/signout → { pushToken? } → forgets this phone's key and push address (auth)
//   DELETE /v1/account      → { authorizationCode? } → deletes the account and everything in it,
//                             and cancels its Sign in with Apple (see apple.ts)  (auth)
//
// The phone signs in with Apple and sends Apple's identity token. It's checked here
// (Apple's signature, issuer, this app's bundle ID, not expired, the nonce), then the
// phone gets its own random key. Only a hash of that key is stored.
//
// API_TOKEN (the old shared key) still works while it's set, as the owner, so the
// app from before accounts keeps working until it's replaced. Delete the secret
// once everyone's on accounts.

import { revokeAppleSignIn, type AppleRevokeEnv } from "./apple";
import { accountPlanStatements } from "./plans";
import { challengeDeletes } from "./challenges";
import { hostedListDeletes } from "./shares";
import { ownerId } from "./owner";
import { accountDeletes, tellBeforeDelete } from "./account";
import type { PushEnv, PushSender } from "./push";

export interface AuthEnv extends AppleRevokeEnv, PushEnv {
  DB: D1Database;
  API_TOKEN?: string;
  /** The app's bundle ID, which Apple puts in the token's audience. */
  APPLE_BUNDLE_ID?: string;
}

export type Caller = { accountId: string };

const APPLE_ISSUER = "https://appleid.apple.com";
const APPLE_KEYS_URL = "https://appleid.apple.com/auth/keys";
const DEFAULT_BUNDLE_ID = "com.waitplanner.wait";
/** Rows from before accounts. */
export const UNCLAIMED = "";

export type AppleKey = JsonWebKey & { kid: string };
export type KeySource = () => Promise<AppleKey[]>;

let cachedKeys: { keys: AppleKey[]; at: number } | null = null;

/** Apple's public keys, kept for an hour. */
export const appleKeys: KeySource = async () => {
  if (cachedKeys && Date.now() - cachedKeys.at < 3600_000) return cachedKeys.keys;
  const response = await fetch(APPLE_KEYS_URL);
  if (!response.ok) throw new Error(`apple keys: ${response.status}`);
  const body = (await response.json()) as { keys: AppleKey[] };
  cachedKeys = { keys: body.keys, at: Date.now() };
  return body.keys;
};

// MARK: - Checking Apple's token

export type AppleClaims = { sub: string; email?: string };

export class AuthError extends Error {}

/** Checks an identity token from Sign in with Apple and returns who it's for. */
export async function verifyAppleToken(
  token: string,
  options: { audience: string; nonce?: string; now?: number; keys: AppleKey[] },
): Promise<AppleClaims> {
  const parts = token.split(".");
  if (parts.length !== 3) throw new AuthError("not a JWT");
  const [headerPart, payloadPart, signaturePart] = parts;
  let header: { alg?: string; kid?: string };
  let claims: Record<string, unknown>;
  try {
    header = JSON.parse(decodeText(headerPart));
    claims = JSON.parse(decodeText(payloadPart));
  } catch {
    throw new AuthError("unreadable token");
  }
  if (header.alg !== "RS256") throw new AuthError("unexpected algorithm");
  const jwk = options.keys.find((key) => key.kid === header.kid);
  if (!jwk) throw new AuthError("unknown key");

  const key = await crypto.subtle.importKey(
    "jwk", { kty: jwk.kty, n: jwk.n, e: jwk.e, alg: "RS256", ext: true },
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["verify"]);
  const valid = await crypto.subtle.verify(
    "RSASSA-PKCS1-v1_5", key, base64urlBytes(signaturePart),
    new TextEncoder().encode(`${headerPart}.${payloadPart}`));
  if (!valid) throw new AuthError("bad signature");

  const now = Math.floor((options.now ?? Date.now()) / 1000);
  if (claims.iss !== APPLE_ISSUER) throw new AuthError("wrong issuer");
  const audience = Array.isArray(claims.aud) ? claims.aud : [claims.aud];
  if (!audience.includes(options.audience)) throw new AuthError("wrong app");
  if (typeof claims.exp !== "number" || claims.exp < now - 60) throw new AuthError("expired");
  if (typeof claims.sub !== "string" || claims.sub.length === 0) throw new AuthError("no subject");
  // The phone put the SHA-256 of its nonce in the request, so a stolen token can't be replayed.
  if (options.nonce !== undefined && claims.nonce !== (await sha256Hex(options.nonce))) {
    throw new AuthError("wrong nonce");
  }
  return { sub: claims.sub, email: typeof claims.email === "string" ? claims.email : undefined };
}

// MARK: - Routes

export async function signInWithApple(request: Request, env: AuthEnv, keys: KeySource = appleKeys): Promise<Response> {
  let body: { identityToken?: unknown; nonce?: unknown; name?: unknown };
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  if (typeof body.identityToken !== "string" || typeof body.nonce !== "string" || body.identityToken.length > 8000) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }

  let claims: AppleClaims;
  try {
    claims = await verifyAppleToken(body.identityToken, {
      audience: env.APPLE_BUNDLE_ID ?? DEFAULT_BUNDLE_ID, nonce: body.nonce, keys: await keys(),
    });
  } catch (error) {
    if (error instanceof AuthError) {
      return Response.json({ error: "sign_in_failed", detail: error.message }, { status: 401 });
    }
    throw error;
  }

  const now = new Date().toISOString();
  let accountId = await env.DB.prepare("SELECT id FROM account WHERE apple_sub = ?1").bind(claims.sub).first<string>("id");
  const isNew = accountId === null;
  if (accountId === null) {
    accountId = crypto.randomUUID();
    const isFirst = ((await env.DB.prepare("SELECT COUNT(*) AS n FROM account").first<number>("n")) ?? 0) === 0;
    const statements = [
      env.DB.prepare("INSERT INTO account (id, apple_sub, created_at) VALUES (?1, ?2, ?3)").bind(accountId, claims.sub, now),
    ];
    if (isFirst) {
      // The owner: everything backed up before accounts is theirs.
      for (const table of ["item", "item_event", "record"]) {
        statements.push(env.DB.prepare(`UPDATE ${table} SET account_id = ?1 WHERE account_id = ?2`).bind(accountId, UNCLAIMED));
      }
    }
    await env.DB.batch(statements);
  }

  // Apple shares the person's name only on their very first sign-in: keep it as the
  // name friends see, unless they've picked one.
  const name = typeof body.name === "string" ? body.name.replace(/\s+/g, " ").trim().slice(0, 30) : "";
  if (name) {
    await env.DB.prepare("UPDATE account SET name = ?1 WHERE id = ?2 AND name IS NULL").bind(name, accountId).run();
  }

  const token = randomToken();
  await env.DB.prepare("INSERT INTO account_session (token_hash, account_id, created_at) VALUES (?1, ?2, ?3)")
    .bind(await sha256Hex(token), accountId, now).run();
  // The owner (see owner.ts) sees test mode and the developer tools on TestFlight builds.
  const owner = await ownerId(env);
  return Response.json({ token, accountId, isNew, isOwner: owner === accountId });
}

export async function signOut(request: Request, env: AuthEnv): Promise<Response> {
  const token = bearer(request);
  if (!token) return Response.json({ ok: true });
  const hash = await sha256Hex(token);
  // This phone's push address too, so a signed-out phone stops getting friends' news.
  let pushToken = "";
  try {
    const body = (await request.json()) as { pushToken?: unknown };
    if (typeof body?.pushToken === "string") pushToken = body.pushToken.toLowerCase();
  } catch {
    // No body: an older app. Only the key goes.
  }
  const accountId = await env.DB.prepare("SELECT account_id FROM account_session WHERE token_hash = ?1")
    .bind(hash).first<string>("account_id");
  await env.DB.batch([
    env.DB.prepare("DELETE FROM account_session WHERE token_hash = ?1").bind(hash),
    ...(accountId && pushToken
      ? [env.DB.prepare("DELETE FROM push_token WHERE token = ?1 AND account_id = ?2").bind(pushToken, accountId)]
      : []),
  ]);
  return Response.json({ ok: true });
}

/** Everything goes: plans, lists, history, spend, sessions, the account, and Apple's link. */
export async function deleteAccount(
  caller: Caller, env: AuthEnv, request?: Request, fetcher: typeof fetch = fetch, push?: PushSender,
): Promise<Response> {
  if (caller.accountId === UNCLAIMED) return Response.json({ error: "no_account" }, { status: 400 });
  const id = caller.accountId;
  let code: string | undefined;
  try {
    const body = (await request?.json()) as { authorizationCode?: unknown } | undefined;
    if (typeof body?.authorizationCode === "string") code = body.authorizationCode;
  } catch {
    // No body (older app): delete anyway.
  }
  const apple = await revokeAppleSignIn(code, env, fetcher);
  // Everyone on what I host hears it's gone, while my name and their spots still exist (O3, S6).
  await tellBeforeDelete(env, id, push);
  // L1: lists I shared are deleted for everyone (marked gone first, so their phones hear).
  const hostedLists = await hostedListDeletes(env, id);
  await env.DB.batch([
    ...hostedLists,
    env.DB.prepare("DELETE FROM item WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM item_event WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM record WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM account_spend WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM subscription WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM place_use WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM crash_use WHERE account_id = ?1").bind(id),
    // Friends and sharing: off everything shared; what others still share stays theirs.
    env.DB.prepare("DELETE FROM friend WHERE account_id = ?1 OR friend_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM friend_try WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM friend_request WHERE from_id = ?1 OR to_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM friend_ask WHERE from_id = ?1 OR to_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM activity WHERE account_id = ?1 OR from_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM free_share WHERE account_id = ?1 OR friend_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM busy_block WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM free_ask WHERE from_id = ?1 OR to_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM block WHERE account_id = ?1 OR blocked_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM report WHERE reporter_id = ?1 OR reported_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM share_nudge WHERE from_id = ?1 OR to_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM share_member WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM share_row WHERE group_id NOT IN (SELECT group_id FROM share_member WHERE status = 'going')").bind(),
    env.DB.prepare("DELETE FROM share_member WHERE group_id NOT IN (SELECT group_id FROM share_member WHERE status = 'going')").bind(),
    env.DB.prepare("DELETE FROM share_nudge WHERE group_id NOT IN (SELECT id FROM share_group WHERE id IN (SELECT group_id FROM share_member))").bind(),
    env.DB.prepare("DELETE FROM share_group WHERE id NOT IN (SELECT group_id FROM share_member)").bind(),
    // Shared plans: the ones I host go (with their guests); I'm off the rest.
    ...accountPlanStatements(env, id),
    ...challengeDeletes(env, id),
    ...accountDeletes(env, id),
    env.DB.prepare("DELETE FROM push_token WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM card_token WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM live_card WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM account_session WHERE account_id = ?1").bind(id),
    env.DB.prepare("DELETE FROM account WHERE id = ?1").bind(id),
  ]);
  return Response.json({ ok: true, apple });
}

/** Who's calling: a phone's own key, or (for now) the old shared API_TOKEN as the owner. */
export async function identify(request: Request, env: AuthEnv): Promise<Caller | null> {
  const token = bearer(request);
  if (!token) return null;
  const accountId = await env.DB.prepare("SELECT account_id FROM account_session WHERE token_hash = ?1")
    .bind(await sha256Hex(token)).first<string>("account_id");
  if (accountId !== null) return { accountId };

  if (await isLegacyToken(token, env)) {
    const owner = await ownerId(env);
    return { accountId: owner ?? UNCLAIMED };
  }
  return null;
}

// MARK: - Helpers

function bearer(request: Request): string {
  const header = request.headers.get("Authorization") ?? "";
  return header.startsWith("Bearer ") ? header.slice("Bearer ".length).trim() : "";
}

async function isLegacyToken(given: string, env: AuthEnv): Promise<boolean> {
  const expected = env.API_TOKEN;
  if (!expected || expected.length < 32) return false;
  // Compare digests so the timing doesn't reveal the token, whatever its length.
  const encoder = new TextEncoder();
  const [a, b] = await Promise.all([
    crypto.subtle.digest("SHA-256", encoder.encode(given)),
    crypto.subtle.digest("SHA-256", encoder.encode(expected)),
  ]);
  return timingSafeEqual(new Uint8Array(a), new Uint8Array(b));
}

function timingSafeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a[i] ^ b[i];
  return diff === 0;
}

export async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

function randomToken(): string {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return [...bytes].map((byte) => byte.toString(16).padStart(2, "0")).join("");
}

function base64urlBytes(text: string): Uint8Array {
  const base64 = text.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(text.length / 4) * 4, "=");
  const binary = atob(base64);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}

function decodeText(part: string): string {
  return new TextDecoder().decode(base64urlBytes(part));
}

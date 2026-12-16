// Deleting an account also cancels its Sign in with Apple (Apple requires it).
//
// When someone deletes their account, the phone first asks Apple for a fresh
// authorization code. Here that code is traded for Apple's token and the token is
// revoked right away, so nothing from Apple is ever stored.
//
// Needs three secrets from the Apple Developer account (Keys → a key with
// "Sign in with Apple"). Set them with `npx wrangler secret put <NAME>`:
//   APPLE_TEAM_ID      the 10-character Team ID
//   APPLE_KEY_ID       the key's 10-character Key ID
//   APPLE_PRIVATE_KEY  the whole .p8 file, BEGIN/END lines included
// Without them, the account is still deleted; only this extra step is skipped.

export interface AppleRevokeEnv {
  APPLE_BUNDLE_ID?: string;
  APPLE_TEAM_ID?: string;
  APPLE_KEY_ID?: string;
  APPLE_PRIVATE_KEY?: string;
}

type Fetcher = typeof fetch;

const TOKEN_URL = "https://appleid.apple.com/auth/token";
const REVOKE_URL = "https://appleid.apple.com/auth/revoke";
const DEFAULT_BUNDLE_ID = "com.waitplanner.wait";

export type RevokeResult = "revoked" | "not_set_up" | "no_code" | "failed";

/** Trades the code for Apple's token and revokes it. Never throws. */
export async function revokeAppleSignIn(
  code: string | undefined, env: AppleRevokeEnv, fetcher: Fetcher = fetch, now = Date.now(),
): Promise<RevokeResult> {
  if (!env.APPLE_TEAM_ID || !env.APPLE_KEY_ID || !env.APPLE_PRIVATE_KEY) return "not_set_up";
  if (!code || code.length > 2000) return "no_code";
  try {
    const clientId = env.APPLE_BUNDLE_ID ?? DEFAULT_BUNDLE_ID;
    const secret = await clientSecret(env.APPLE_TEAM_ID, env.APPLE_KEY_ID, env.APPLE_PRIVATE_KEY, clientId, now);

    const traded = await fetcher(TOKEN_URL, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ client_id: clientId, client_secret: secret, code, grant_type: "authorization_code" }),
    });
    if (!traded.ok) {
      console.error("wait. apple token trade failed", traded.status);
      return "failed";
    }
    const tokens = (await traded.json()) as { refresh_token?: string; access_token?: string };
    const token = tokens.refresh_token ?? tokens.access_token;
    if (!token) return "failed";

    const revoked = await fetcher(REVOKE_URL, {
      method: "POST",
      headers: { "content-type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        client_id: clientId, client_secret: secret, token,
        token_type_hint: tokens.refresh_token ? "refresh_token" : "access_token",
      }),
    });
    if (!revoked.ok) {
      console.error("wait. apple revoke failed", revoked.status);
      return "failed";
    }
    return "revoked";
  } catch (error) {
    console.error("wait. apple revoke error", error instanceof Error ? error.message : "unknown");
    return "failed";
  }
}

/** The short-lived ES256 token Apple wants as client_secret. */
export async function clientSecret(teamId: string, keyId: string, pem: string, clientId: string, now: number): Promise<string> {
  const key = await crypto.subtle.importKey(
    "pkcs8", pemBytes(pem), { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const iat = Math.floor(now / 1000);
  const header = encode({ alg: "ES256", kid: keyId });
  const claims = encode({ iss: teamId, iat, exp: iat + 300, aud: "https://appleid.apple.com", sub: clientId });
  const signature = await crypto.subtle.sign(
    { name: "ECDSA", hash: "SHA-256" }, key, new TextEncoder().encode(`${header}.${claims}`));
  return `${header}.${claims}.${base64url(new Uint8Array(signature))}`;
}

function pemBytes(pem: string): Uint8Array {
  const body = pem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  return Uint8Array.from(atob(body), (char) => char.charCodeAt(0));
}

function encode(value: unknown): string {
  return base64url(new TextEncoder().encode(JSON.stringify(value)));
}

function base64url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

import { describe, expect, it, beforeAll } from "vitest";
import { AuthError, sha256Hex, verifyAppleToken, type AppleKey } from "../src/auth";

// A stand-in for Apple: our own RSA key, signing tokens shaped like Apple's.
let privateKey: CryptoKey;
let publicJwk: AppleKey;
let otherJwk: AppleKey;

const AUDIENCE = "com.waitplanner.wait";
const NOW = Date.UTC(2026, 11, 8, 12);

async function makeKey(kid: string) {
  const pair = (await crypto.subtle.generateKey(
    { name: "RSASSA-PKCS1-v1_5", modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: "SHA-256" },
    true, ["sign", "verify"])) as CryptoKeyPair;
  const jwk = (await crypto.subtle.exportKey("jwk", pair.publicKey)) as JsonWebKey;
  return { pair, jwk: { ...jwk, kid } as AppleKey };
}

function base64url(bytes: Uint8Array | string): string {
  const data = typeof bytes === "string" ? new TextEncoder().encode(bytes) : bytes;
  let binary = "";
  for (const byte of data) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

async function token(claims: Record<string, unknown>, kid = "test", key = privateKey): Promise<string> {
  const header = base64url(JSON.stringify({ alg: "RS256", kid }));
  const payload = base64url(JSON.stringify(claims));
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(`${header}.${payload}`));
  return `${header}.${payload}.${base64url(new Uint8Array(signature))}`;
}

async function claims(overrides: Record<string, unknown> = {}) {
  return {
    iss: "https://appleid.apple.com", aud: AUDIENCE, sub: "001234.abcd", exp: NOW / 1000 + 600,
    iat: NOW / 1000, nonce: await sha256Hex("raw-nonce"), ...overrides,
  };
}

beforeAll(async () => {
  const main = await makeKey("test");
  privateKey = main.pair.privateKey;
  publicJwk = main.jwk;
  otherJwk = (await makeKey("other")).jwk;
});

describe("verifyAppleToken", () => {
  const options = () => ({ audience: AUDIENCE, nonce: "raw-nonce", now: NOW, keys: [otherJwk, publicJwk] });

  it("accepts a good token and says who it's for", async () => {
    const result = await verifyAppleToken(await token(await claims({ email: "x@privaterelay.appleid.com" })), options());
    expect(result).toEqual({ sub: "001234.abcd", email: "x@privaterelay.appleid.com" });
  });

  it("refuses a token for another app", async () => {
    await expect(verifyAppleToken(await token(await claims({ aud: "com.someone.else" })), options()))
      .rejects.toThrow("wrong app");
  });

  it("refuses an expired token", async () => {
    await expect(verifyAppleToken(await token(await claims({ exp: NOW / 1000 - 3600 })), options()))
      .rejects.toThrow("expired");
  });

  it("refuses a token not from Apple", async () => {
    await expect(verifyAppleToken(await token(await claims({ iss: "https://evil.example" })), options()))
      .rejects.toThrow("wrong issuer");
  });

  it("refuses a replayed token with a different nonce", async () => {
    await expect(verifyAppleToken(await token(await claims()), { ...options(), nonce: "another" }))
      .rejects.toThrow("wrong nonce");
  });

  it("refuses a forged signature", async () => {
    const good = await token(await claims());
    const forged = good.slice(0, good.lastIndexOf(".") + 1) + base64url(new Uint8Array(256));
    await expect(verifyAppleToken(forged, options())).rejects.toThrow("bad signature");
  });

  it("refuses a token signed with a key Apple doesn't list", async () => {
    await expect(verifyAppleToken(await token(await claims(), "unknown"), options())).rejects.toThrow("unknown key");
  });

  it("refuses junk", async () => {
    await expect(verifyAppleToken("not-a-token", options())).rejects.toBeInstanceOf(AuthError);
  });
});

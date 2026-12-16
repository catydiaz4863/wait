// Cancelling Sign in with Apple when an account is deleted.
import { beforeAll, describe, expect, it } from "vitest";
import { clientSecret, revokeAppleSignIn } from "../src/apple";

let pem: string;
let publicKey: CryptoKey;

beforeAll(async () => {
  const pair = (await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"])) as CryptoKeyPair;
  publicKey = pair.publicKey;
  const pkcs8 = new Uint8Array((await crypto.subtle.exportKey("pkcs8", pair.privateKey)) as ArrayBuffer);
  let binary = "";
  for (const byte of pkcs8) binary += String.fromCharCode(byte);
  pem = `-----BEGIN PRIVATE KEY-----\n${btoa(binary).match(/.{1,64}/g)!.join("\n")}\n-----END PRIVATE KEY-----\n`;
});

const env = () => ({ APPLE_TEAM_ID: "TEAM123456", APPLE_KEY_ID: "KEY1234567", APPLE_PRIVATE_KEY: pem });

function bytes(part: string): Uint8Array {
  const base64 = part.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(part.length / 4) * 4, "=");
  return Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
}

describe("Apple client secret", () => {
  it("is an ES256 token Apple can check", async () => {
    const now = Date.UTC(2026, 11, 16);
    const secret = await clientSecret("TEAM123456", "KEY1234567", pem, "com.waitplanner.wait", now);
    const [header, claims, signature] = secret.split(".");
    expect(JSON.parse(new TextDecoder().decode(bytes(header)))).toEqual({ alg: "ES256", kid: "KEY1234567" });
    expect(JSON.parse(new TextDecoder().decode(bytes(claims)))).toMatchObject({
      iss: "TEAM123456", aud: "https://appleid.apple.com", sub: "com.waitplanner.wait", iat: now / 1000,
    });
    const valid = await crypto.subtle.verify(
      { name: "ECDSA", hash: "SHA-256" }, publicKey, bytes(signature), new TextEncoder().encode(`${header}.${claims}`));
    expect(valid).toBe(true);
  });
});

describe("revoking", () => {
  it("trades the code, then revokes the refresh token", async () => {
    const calls: { url: string; body: URLSearchParams }[] = [];
    const fetcher = (async (url: string, init: RequestInit) => {
      calls.push({ url, body: init.body as URLSearchParams });
      return url.endsWith("/token")
        ? Response.json({ refresh_token: "r-1", access_token: "a-1" })
        : new Response(null, { status: 200 });
    }) as unknown as typeof fetch;
    expect(await revokeAppleSignIn("code-1", env(), fetcher)).toBe("revoked");
    expect(calls.map((c) => c.url)).toEqual(["https://appleid.apple.com/auth/token", "https://appleid.apple.com/auth/revoke"]);
    expect(calls[0].body.get("code")).toBe("code-1");
    expect(calls[0].body.get("grant_type")).toBe("authorization_code");
    expect(calls[1].body.get("token")).toBe("r-1");
    expect(calls[1].body.get("token_type_hint")).toBe("refresh_token");
  });

  it("skips quietly when not set up or no code", async () => {
    const fetcher = (async () => { throw new Error("should not call"); }) as unknown as typeof fetch;
    expect(await revokeAppleSignIn("code", {}, fetcher)).toBe("not_set_up");
    expect(await revokeAppleSignIn(undefined, env(), fetcher)).toBe("no_code");
  });

  it("never throws when Apple says no", async () => {
    const fetcher = (async () => new Response("nope", { status: 400 })) as unknown as typeof fetch;
    expect(await revokeAppleSignIn("code", env(), fetcher)).toBe("failed");
    const broken = (async () => { throw new Error("network"); }) as unknown as typeof fetch;
    expect(await revokeAppleSignIn("code", env(), broken)).toBe("failed");
    expect(await revokeAppleSignIn("code", { ...env(), APPLE_PRIVATE_KEY: "junk" }, broken)).toBe("failed");
  });
});

// Edge cases from the review (docs: the fix plan, batch 1): the owner is a saved account,
// signing out stops that phone's pushes, and a friend's to-do push says which to-do.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { ownerId } from "../src/owner";
import { makeD1 } from "./d1";

let env: Env;
let pushes: { token: string; body: any }[];

async function pem(): Promise<string> {
  const pair = (await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign"])) as CryptoKeyPair;
  const der = new Uint8Array((await crypto.subtle.exportKey("pkcs8", pair.privateKey)) as ArrayBuffer);
  let binary = "";
  for (const byte of der) binary += String.fromCharCode(byte);
  return `-----BEGIN PRIVATE KEY-----\n${btoa(binary)}\n-----END PRIVATE KEY-----`;
}

const tokenOf = (id: string) => id.padEnd(64, "0").replace(/[^0-9a-f]/g, "a");

async function account(id: string, name: string, createdAt: string): Promise<void> {
  await env.DB.prepare("INSERT INTO account (id, apple_sub, created_at, name) VALUES (?1, ?2, ?3, ?4)")
    .bind(id, `sub-${id}`, createdAt, name).run();
  await env.DB.prepare("INSERT INTO account_session (token_hash, account_id, created_at) VALUES (?1, ?2, ?3)")
    .bind(await sha256Hex(`token-${id}`), id, createdAt).run();
  await call(id, "POST", "/v1/push/token", { token: tokenOf(id), sandbox: false });
}

async function call(who: string, method: string, path: string, body?: unknown) {
  const response = await worker.fetch(new Request(`https://wait.test${path}`, {
    method,
    headers: { Authorization: `Bearer token-${who}`, "content-type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  }), env);
  return { status: response.status, body: (await response.json()) as any };
}

async function befriend(a: string, b: string) {
  const code = (await call(b, "GET", "/v1/friends")).body.me.code;
  await call(a, "POST", "/v1/friends/add", { code });
  await call(b, "POST", "/v1/friends/accept", { id: a });
}

beforeEach(async () => {
  env = { DB: makeD1(), APNS_KEY: await pem(), APNS_KEY_ID: "KEY1234567", APNS_TEAM_ID: "TEAM123456" } as Env;
  pushes = [];
  vi.stubGlobal("fetch", async (url: string, init: RequestInit) => {
    pushes.push({ token: new URL(url).pathname.split("/").pop()!, body: JSON.parse(String(init.body)) });
    return new Response(null, { status: 200 });
  });
  await account("cat", "Cat", "2026-01-01T00:00:00.000Z");
  await account("angel", "Angel", "2026-02-01T00:00:00.000Z");
});

afterEach(() => vi.unstubAllGlobals());

describe("the owner (V1)", () => {
  it("is the first account, and stays saved", async () => {
    expect(await ownerId(env)).toBe("cat");
    expect((await call("cat", "GET", "/v1/crashes")).status).toBe(200);
    expect((await call("angel", "GET", "/v1/crashes")).status).toBe(404);
  });

  it("never passes to the next oldest account when the owner's account is deleted", async () => {
    expect(await ownerId(env)).toBe("cat");
    expect((await call("cat", "DELETE", "/v1/account")).status).toBe(200);
    expect(await ownerId(env)).toBe("cat"); // points at nobody now
    expect((await call("angel", "GET", "/v1/crashes")).status).toBe(404);
  });
});

describe("signing out (N5)", () => {
  it("forgets this phone's push address, so friends' news stops reaching it", async () => {
    await befriend("cat", "angel");
    expect((await call("angel", "POST", "/v1/auth/signout", { pushToken: tokenOf("angel").toUpperCase() })).status).toBe(200);
    const left = await env.DB.prepare("SELECT COUNT(*) AS n FROM push_token WHERE account_id = 'angel'").first<number>("n");
    expect(left).toBe(0);
    // Signed out: the key doesn't work anymore.
    expect((await call("angel", "GET", "/v1/friends")).status).toBe(401);
  });

  it("only takes my own push address, and works without one (older apps)", async () => {
    await call("angel", "POST", "/v1/auth/signout", { pushToken: tokenOf("cat") });
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM push_token WHERE account_id = 'cat'").first<number>("n")).toBe(1);
    const old = await worker.fetch(new Request("https://wait.test/v1/auth/signout", {
      method: "POST", headers: { Authorization: "Bearer token-cat" },
    }), env);
    expect(old.status).toBe(200);
  });
});

describe("a friend's to-do (N1)", () => {
  it("says which to-do it is, so a tap opens it", async () => {
    await befriend("cat", "angel");
    pushes = [];
    await call("cat", "POST", "/v1/asks", { id: "ask-landlord-1", to: "angel", title: "Call the landlord" });
    const sent = pushes.filter((p) => p.token === tokenOf("angel"));
    expect(sent.at(-1)?.body.askId).toBe("ask-landlord-1");
    pushes = [];
    await call("cat", "POST", "/v1/asks/nudge", { id: "ask-landlord-1" });
    expect(pushes.find((p) => p.token === tokenOf("angel"))?.body.askId).toBe("ask-landlord-1");
  });
});

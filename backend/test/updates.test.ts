// "A new wait. is ready": the newest tester build, and the one-time notice for older builds.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { makeD1 } from "./d1";

let env: Env;
let pushes: { host: string; token: string; body: any }[];

async function pem(): Promise<string> {
  const pair = (await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign"])) as CryptoKeyPair;
  const der = new Uint8Array((await crypto.subtle.exportKey("pkcs8", pair.privateKey)) as ArrayBuffer);
  let binary = "";
  for (const byte of der) binary += String.fromCharCode(byte);
  return `-----BEGIN PRIVATE KEY-----\n${btoa(binary)}\n-----END PRIVATE KEY-----`;
}

const tokenOf = (id: string) => id.padEnd(64, "0").replace(/[^0-9a-f]/g, "a");

async function account(id: string): Promise<void> {
  await env.DB.prepare("INSERT INTO account (id, apple_sub, created_at, name) VALUES (?1, ?2, ?3, ?4)")
    .bind(id, `sub-${id}`, new Date().toISOString(), id).run();
  await env.DB.prepare("INSERT INTO account_session (token_hash, account_id, created_at) VALUES (?1, ?2, ?3)")
    .bind(await sha256Hex(`token-${id}`), id, new Date().toISOString()).run();
}

async function call(who: string, method: string, path: string, body?: unknown) {
  const response = await worker.fetch(new Request(`https://wait.test${path}`, {
    method,
    headers: { Authorization: `Bearer token-${who}`, "content-type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  }), env);
  return { status: response.status, body: (await response.json()) as any };
}

const phone = (who: string, build?: number, sandbox = false) =>
  call(who, "POST", "/v1/push/token", { token: tokenOf(who), sandbox, ...(build ? { build } : {}) });
const opens = (who: string, build: number, testFlight = true) => call(who, "POST", "/v1/app/build", { build, testFlight });

beforeEach(async () => {
  env = { DB: makeD1(), APNS_KEY: await pem(), APNS_KEY_ID: "KEY1234567", APNS_TEAM_ID: "TEAM123456" } as Env;
  pushes = [];
  vi.stubGlobal("fetch", async (url: string, init: RequestInit) => {
    const { host, pathname } = new URL(url);
    pushes.push({ host, token: pathname.split("/").pop()!, body: JSON.parse(String(init.body)) });
    return new Response(null, { status: 200 });
  });
  // The first account is the owner.
  await account("cat");
  await env.DB.prepare("UPDATE account SET created_at = '2026-01-01T00:00:00.000Z' WHERE id = 'cat'").run();
  await account("angel");
  await account("jenny");
});

afterEach(() => vi.unstubAllGlobals());

describe("the newest build", () => {
  it("is nothing until a tester opens one from TestFlight", async () => {
    expect((await opens("angel", 12, false)).body.latest).toBeNull();
    expect((await opens("angel", 13)).body.latest).toBe(13);
    // An older phone learns about it.
    expect((await opens("jenny", 12)).body.latest).toBe(13);
    // It never goes back down.
    expect((await opens("jenny", 11)).body.latest).toBe(13);
  });

  it("doesn't count the owner's phone, which often has a build before testers can get it", async () => {
    expect((await opens("cat", 14)).body.latest).toBeNull();
    await opens("angel", 13);
    expect((await opens("cat", 14)).body.latest).toBe(13);
  });

  it("ignores builds that aren't numbers", async () => {
    expect((await call("angel", "POST", "/v1/app/build", { build: "abc", testFlight: true })).body.latest).toBeNull();
    expect((await call("angel", "POST", "/v1/app/build", { build: "13", testFlight: true })).body.latest).toBe(13);
  });

  it("gives the TestFlight link only when one is set", async () => {
    expect((await opens("angel", 13)).body.link).toBeUndefined();
    env.TESTFLIGHT_LINK = "https://testflight.apple.com/join/ABCDEF";
    expect((await opens("angel", 13)).body.link).toBe("https://testflight.apple.com/join/ABCDEF");
    env.TESTFLIGHT_LINK = "https://example.com/";
    expect((await opens("angel", 13)).body.link).toBeUndefined();
  });

  it("keeps each phone's build with its push address", async () => {
    await phone("angel", 13);
    await phone("jenny");
    const rows = await env.DB.prepare("SELECT token, build FROM push_token ORDER BY token").all<{ token: string; build: number | null }>();
    expect(rows.results).toEqual([
      { token: tokenOf("angel"), build: 13 },
      { token: tokenOf("jenny"), build: null },
    ]);
  });
});

describe("the notice for older builds", () => {
  it("is for the owner only", async () => {
    expect((await call("angel", "GET", "/v1/app/notice")).status).toBe(404);
    expect((await call("angel", "POST", "/v1/app/notice", { build: 13 })).status).toBe(404);
  });

  it("goes once to phones on older builds, and ones too old to say", async () => {
    await phone("angel", 13);
    await phone("jenny");           // build 12 or older: doesn't say
    await phone("cat", 12);
    await call("cat", "POST", "/v1/push/token", { token: tokenOf("xcode"), sandbox: true }); // run from Xcode

    // The owner's build counts as out once they send it.
    const status = await call("cat", "GET", "/v1/app/notice");
    expect(status.body).toEqual({ latest: null, sentFor: null, waiting: 0, canPush: true });
    const sent = await call("cat", "POST", "/v1/app/notice", { build: 13 });
    expect(sent.body).toEqual({ sent: 2, latest: 13 });
    expect(pushes.map((p) => p.token).sort()).toEqual([tokenOf("cat"), tokenOf("jenny")].sort());
    expect(pushes.every((p) => p.host === "api.push.apple.com")).toBe(true);
    expect(pushes[0].body.aps.alert).toEqual({
      title: "A new wait. is ready",
      body: "Open TestFlight and tap Update. You can turn on Automatic Updates there too.",
    });
    expect(pushes[0].body.opens).toBe("testflight");

    // Not twice for the same build.
    expect((await call("cat", "POST", "/v1/app/notice", { build: 13 })).body.error).toBe("already_sent");
    expect(pushes).toHaveLength(2);
    expect((await call("cat", "GET", "/v1/app/notice")).body).toMatchObject({ latest: 13, sentFor: 13 });

    // Testers now get the pop-up too.
    expect((await opens("jenny", 12)).body.latest).toBe(13);
  });

  it("says so when Apple's push key isn't set up, and doesn't count it as sent", async () => {
    delete env.APNS_KEY;
    await phone("jenny");
    expect((await call("cat", "POST", "/v1/app/notice", { build: 13 })).body.error).toBe("no_push");
    env.APNS_KEY = await pem();
    expect((await call("cat", "POST", "/v1/app/notice", { build: 13 })).body.sent).toBe(1);
  });

  it("needs a build to tell people about", async () => {
    expect((await call("cat", "POST", "/v1/app/notice", {})).body.error).toBe("no_build");
  });
});

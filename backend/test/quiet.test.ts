// Friends' pushes wait for quiet hours (N12), and my other phones hear my changes (N6).
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { quietEndsIn, quietHours, sendLaterPushes, sendPush } from "../src/push";
import { makeD1 } from "./d1";

let env: Env;
let sent: { token: string; headers: Record<string, string>; body: any }[];

async function pem(): Promise<string> {
  const pair = (await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign"])) as CryptoKeyPair;
  const der = new Uint8Array((await crypto.subtle.exportKey("pkcs8", pair.privateKey)) as ArrayBuffer);
  let binary = "";
  for (const byte of der) binary += String.fromCharCode(byte);
  return `-----BEGIN PRIVATE KEY-----\n${btoa(binary)}\n-----END PRIVATE KEY-----`;
}

const phone = (name: string) => name.padEnd(64, "0").replace(/[^0-9a-f]/g, "a");

async function call(who: string, method: string, path: string, body?: unknown, headers: Record<string, string> = {}) {
  const response = await worker.fetch(new Request(`https://wait.test${path}`, {
    method,
    headers: { Authorization: `Bearer token-${who}`, "content-type": "application/json", ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  }), env);
  return { status: response.status, body: (await response.json()) as any };
}

beforeEach(async () => {
  env = { DB: makeD1(), APNS_KEY: await pem(), APNS_KEY_ID: "KEY1234567", APNS_TEAM_ID: "TEAM123456" } as Env;
  sent = [];
  vi.stubGlobal("fetch", async (url: string, init: RequestInit) => {
    sent.push({ token: new URL(url).pathname.split("/").pop()!, headers: init.headers as Record<string, string>, body: JSON.parse(String(init.body)) });
    return new Response(null, { status: 200 });
  });
  await env.DB.prepare("INSERT INTO account (id, apple_sub, created_at, name) VALUES ('cat', 'sub-cat', '2026-01-01T00:00:00.000Z', 'Cat')").run();
  await env.DB.prepare("INSERT INTO account_session (token_hash, account_id, created_at) VALUES (?1, 'cat', '2026-01-01T00:00:00.000Z')")
    .bind(await sha256Hex("token-cat")).run();
});

afterEach(() => {
  vi.unstubAllGlobals();
  vi.useRealTimers();
});

describe("quiet hours", () => {
  const row = { quiet_start: 22 * 60, quiet_end: 7 * 60 + 30, tz: "America/Chicago" };

  it("knows when a phone is in them, across midnight, in its own time zone", () => {
    // 11 PM in Chicago (05:00 UTC): 8.5 hours to go.
    expect(quietEndsIn(row, new Date("2026-12-29T05:00:00Z"))).toBe(8 * 60 + 30);
    // 7 AM: half an hour left.
    expect(quietEndsIn(row, new Date("2026-12-29T13:00:00Z"))).toBe(30);
    // Noon: not quiet.
    expect(quietEndsIn(row, new Date("2026-12-29T18:00:00Z"))).toBeNull();
    // A phone that never said: never held.
    expect(quietEndsIn({ quiet_start: null, quiet_end: null, tz: null }, new Date())).toBeNull();
  });

  it("only takes quiet hours that make sense", () => {
    expect(quietHours(1320, 450, "America/Chicago")).toEqual({ start: 1320, end: 450, tz: "America/Chicago" });
    expect(quietHours(1320, 1320, "America/Chicago")).toBeNull();
    expect(quietHours(1320, 450, "Not/AZone")).toBeNull();
    expect(quietHours(2000, 450, "America/Chicago")).toBeNull();
  });

  it("holds friends' pushes until morning, then sends one, or one line for several", async () => {
    vi.useFakeTimers({ toFake: ["Date"] });
    vi.setSystemTime(new Date("2026-12-29T05:00:00Z")); // 11 PM in Chicago
    await call("cat", "POST", "/v1/push/token", { token: phone("cat"), sandbox: false, quietStart: 1320, quietEnd: 450, tz: "America/Chicago" });
    await sendPush(env, ["cat"], { title: "Angel", body: "nudged you", activity: false });
    expect(sent).toHaveLength(0);

    // A chat reply I'm waiting on isn't held.
    await sendPush(env, ["cat"], { title: "wait. replied", body: "Done", source: "chat", activity: false });
    expect(sent).toHaveLength(1);
    sent = [];

    await sendLaterPushes(env, new Date("2026-12-29T13:00:00Z")); // 7 AM: not yet
    expect(sent).toHaveLength(0);
    await sendLaterPushes(env, new Date("2026-12-29T13:31:00Z")); // 7:31 AM
    expect(sent.map((s) => s.body.aps.alert.body)).toEqual(["nudged you"]);

    sent = [];
    vi.setSystemTime(new Date("2026-12-30T05:00:00Z"));
    await sendPush(env, ["cat"], { title: "Angel", body: "nudged you", activity: false });
    await sendPush(env, ["cat"], { title: "Maya", body: "invited you", activity: false });
    await sendLaterPushes(env, new Date("2026-12-30T14:00:00Z"));
    expect(sent).toHaveLength(1);
    expect(sent[0].body.aps.alert).toEqual({ title: "While you were quiet", body: "2 updates from friends. Tap to see them." });
    // Nothing left to send twice.
    sent = [];
    await sendLaterPushes(env, new Date("2026-12-30T15:00:00Z"));
    expect(sent).toHaveLength(0);
  });
});

describe("my other phones (N6)", () => {
  it("hear quietly when I change something on one, once a minute at most", async () => {
    await call("cat", "POST", "/v1/push/token", { token: phone("phone"), sandbox: false });
    await call("cat", "POST", "/v1/push/token", { token: phone("ipad"), sandbox: false });
    const item = { id: "dentist", item: { id: "dentist", title: "Dentist" }, updatedAt: "2026-12-29T10:00:00.000Z", deletedAt: null };
    const push = { since: 0, items: [item], events: [], records: [], shares: [] };
    await call("cat", "POST", "/v1/sync", push, { "x-wait-push-token": phone("phone") });
    expect(sent.map((s) => s.token)).toEqual([phone("ipad")]);
    expect(sent[0].headers["apns-push-type"]).toBe("background");
    expect(sent[0].body).toEqual({ aps: { "content-available": 1 }, source: "sync" });

    sent = [];
    await call("cat", "POST", "/v1/sync", { ...push, items: [{ ...item, updatedAt: "2026-12-29T10:00:05.000Z" }] },
      { "x-wait-push-token": phone("phone") });
    expect(sent).toHaveLength(0);
    // Only pulling sends nothing.
    await call("cat", "POST", "/v1/sync", { since: 0, items: [], events: [], records: [], shares: [] });
    expect(sent).toHaveLength(0);
  });
});

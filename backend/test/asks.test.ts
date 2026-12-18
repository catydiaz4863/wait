// Sending a friend a to-do ("remind Angel to call the landlord"), end to end against real SQL.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { MAX_NUDGES, MAX_OPEN, parseAsk } from "../src/asks";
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

async function account(id: string, name: string | null): Promise<string> {
  await env.DB.prepare("INSERT INTO account (id, apple_sub, created_at, name) VALUES (?1, ?2, ?3, ?4)")
    .bind(id, `sub-${id}`, new Date().toISOString(), name).run();
  const token = `token-${id}`;
  await env.DB.prepare("INSERT INTO account_session (token_hash, account_id, created_at) VALUES (?1, ?2, ?3)")
    .bind(await sha256Hex(token), id, new Date().toISOString()).run();
  // Each has a phone that gets pushes.
  await call(id, "POST", "/v1/push/token", { token: id.padEnd(64, "0").replace(/[^0-9a-f]/g, "a"), sandbox: false });
  return id;
}

async function call(who: string, method: string, path: string, body?: unknown) {
  const response = await worker.fetch(new Request(`https://wait.test${path}`, {
    method,
    headers: { Authorization: `Bearer token-${who}`, "content-type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  }), env);
  return { status: response.status, body: (await response.json()) as any };
}

const sync = (who: string, since: number, shares: unknown[] = []) =>
  call(who, "POST", "/v1/sync", { since, items: [], events: [], records: [], shares });

const event = (overrides: Record<string, unknown> = {}) => ({
  kind: "event", id: "date-night", groupId: "date-night", updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null,
  data: { id: "date-night", title: "Date night", timePrecision: "exact", startAt: "2026-12-12T23:00:00.000Z", ...overrides },
});

const tokenOf = (id: string) => id.padEnd(64, "0").replace(/[^0-9a-f]/g, "a");
const pushedTo = (id: string) => pushes.filter((p) => p.token === tokenOf(id)).map((p) => p.body.aps.alert);

beforeEach(async () => {
  env = { DB: makeD1(), APNS_KEY: await pem(), APNS_KEY_ID: "KEY1234567", APNS_TEAM_ID: "TEAM123456" } as Env;
  pushes = [];
  vi.stubGlobal("fetch", async (url: string, init: RequestInit) => {
    const { host, pathname } = new URL(url);
    pushes.push({ host, token: pathname.split("/").pop()!, body: JSON.parse(String(init.body)) });
    expect(String((init.headers as Record<string, string>).authorization)).toMatch(/^bearer [\w-]+\.[\w-]+\.[\w-]+$/);
    return new Response(null, { status: 200 });
  });
  await account("cat", "Cat");
  await account("angel", "Angel");
  await account("stranger", "Stranger");
});

afterEach(() => vi.unstubAllGlobals());

async function request(a: string, b: string) {
  const code = (await call(b, "GET", "/v1/friends")).body.me.code;
  return call(a, "POST", "/v1/friends/add", { code: code.toLowerCase().replace("-", " ") });
}

async function befriend(a: string, b: string) {
  const asked = await request(a, b);
  if (asked.status !== 200) return asked;
  return call(b, "POST", "/v1/friends/accept", { id: a });
}

const landlord = (overrides: Record<string, unknown> = {}) => ({
  id: "ask-landlord-1", to: "angel", title: "Call the landlord",
  startsAt: "2026-12-15T22:00:00.000Z", precision: "exact", ...overrides,
});

describe("asking a friend", () => {
  beforeEach(async () => {
    await befriend("cat", "angel");
    pushes = [];
  });

  it("only friends can send, and only good ones", async () => {
    expect((await call("stranger", "POST", "/v1/asks", landlord())).status).toBe(403);
    expect((await call("cat", "POST", "/v1/asks", landlord({ to: "stranger" }))).status).toBe(403);
    expect((await call("cat", "POST", "/v1/asks", landlord({ to: "cat" }))).status).toBe(403);
    expect((await call("cat", "POST", "/v1/asks", landlord({ title: "  " }))).status).toBe(400);
    expect(parseAsk(landlord({ precision: "day", startsAt: "soon" }))).toBeNull();
    expect(parseAsk(landlord({ precision: "none", startsAt: "soon" }))?.startsAt).toBeNull();
    expect(pushedTo("angel")).toEqual([]);
  });

  it("comes as an ask by default; Add it puts it on; Done pings the sender", async () => {
    expect((await call("cat", "POST", "/v1/asks", landlord())).body).toEqual({ state: "asked" });
    expect(pushedTo("angel")).toEqual([{ title: "Cat asked you something 👋", body: "Call the landlord" }]);
    // Retrying the same send changes nothing and pings no one again.
    expect((await call("cat", "POST", "/v1/asks", landlord())).body).toEqual({ state: "asked" });
    expect(pushedTo("angel")).toHaveLength(1);

    const angel = (await call("angel", "GET", "/v1/asks")).body;
    expect(angel.toMe).toEqual([expect.objectContaining({
      id: "ask-landlord-1", person: "cat", name: "Cat", title: "Call the landlord",
      startsAt: "2026-12-15T22:00:00.000Z", precision: "exact", state: "asked",
    })]);
    expect(angel.fromMe).toEqual([]);
    expect((await call("cat", "GET", "/v1/asks")).body.fromMe[0]).toMatchObject({ person: "angel", name: "Angel", state: "asked" });

    // Only Angel can answer.
    expect((await call("cat", "POST", "/v1/asks/answer", { id: "ask-landlord-1", answer: "add" })).status).toBe(404);
    expect((await call("angel", "POST", "/v1/asks/answer", { id: "ask-landlord-1", answer: "add" })).body).toEqual({ state: "added" });
    expect(pushedTo("cat")).toEqual([{ title: "Angel accepted 👍", body: "Call the landlord · Angel will plan it" }]);
    expect((await call("angel", "POST", "/v1/asks/answer", { id: "ask-landlord-1", answer: "done" })).body).toEqual({ state: "done" });
    expect(pushedTo("cat").at(-1)).toEqual({ title: "Angel did it ✅", body: "Call the landlord" });
    // Can't go backwards.
    expect((await call("angel", "POST", "/v1/asks/answer", { id: "ask-landlord-1", answer: "removed" })).status).toBe(409);
  });

  it("No thanks tells the sender once", async () => {
    await call("cat", "POST", "/v1/asks", landlord());
    expect((await call("angel", "POST", "/v1/asks/answer", { id: "ask-landlord-1", answer: "decline" })).body).toEqual({ state: "declined" });
    expect(pushedTo("cat")).toEqual([{ title: "Angel said no 🙅", body: "Call the landlord" }]);
    expect((await call("cat", "GET", "/v1/asks")).body.fromMe[0].state).toBe("declined");
  });

  it("goes straight on when the person receiving says so (not the sender)", async () => {
    // Cat can't make herself straight-on for Angel: her setting is about Angel sending to her.
    expect((await call("cat", "POST", "/v1/friends/trust", { id: "angel", straightOn: true })).body).toEqual({ ok: true, straightOn: true });
    expect((await call("cat", "POST", "/v1/asks", landlord())).body).toEqual({ state: "asked" });

    expect((await call("angel", "POST", "/v1/friends/trust", { id: "cat", straightOn: true })).status).toBe(200);
    expect((await call("angel", "GET", "/v1/friends")).body.friends).toEqual([{ id: "cat", name: "Cat", straightOn: true, letsMeAdd: true, pictureRev: 0, sharesFree: true, iShareFree: true, freeLevel: "busy", myFreeLevel: "busy", myFreeAlways: "busy" }]);
    // Cat sees it too, so her send card can say "goes straight on his list".
    expect((await call("cat", "GET", "/v1/friends")).body.friends[0]).toMatchObject({ id: "angel", letsMeAdd: true });
    expect((await call("cat", "POST", "/v1/asks", landlord({ id: "ask-cake-2", title: "Pick up the cake" }))).body).toEqual({ state: "added" });
    expect(pushedTo("angel").at(-1)).toEqual({ title: "Cat added to your list ✅", body: "Pick up the cake" });
    // He can still take it off.
    expect((await call("angel", "POST", "/v1/asks/answer", { id: "ask-cake-2", answer: "removed" })).body).toEqual({ state: "removed" });
    expect(pushedTo("cat").at(-1)).toEqual({ title: "Angel accepted, then dropped it 🚫", body: "Pick up the cake · it won't get done" });

    expect((await call("angel", "POST", "/v1/friends/trust", { id: "stranger", straightOn: true })).status).toBe(404);
    expect((await call("angel", "POST", "/v1/friends/trust", { id: "cat", straightOn: "yes" })).status).toBe(400);
  });

  it(`👋 nudges: only the sender, while it's open, ${MAX_NUDGES} in all`, async () => {
    await call("cat", "POST", "/v1/asks", landlord());
    expect((await call("angel", "POST", "/v1/asks/nudge", { id: "ask-landlord-1" })).status).toBe(404);
    expect((await call("cat", "POST", "/v1/asks/nudge", { id: "ask-landlord-1" })).body).toEqual({ nudges: 1 });
    expect(pushedTo("angel").at(-1)).toEqual({ title: "Cat 👋", body: "Did you see my request: Call the landlord?" });
    await call("angel", "POST", "/v1/asks/answer", { id: "ask-landlord-1", answer: "add" });
    expect((await call("cat", "POST", "/v1/asks/nudge", { id: "ask-landlord-1" })).body).toEqual({ nudges: 2 });
    expect(pushedTo("angel").at(-1)).toEqual({ title: "Cat 👋", body: "Any news on: Call the landlord?" });
    expect((await call("cat", "POST", "/v1/asks/nudge", { id: "ask-landlord-1", just: true })).body).toEqual({ nudges: 3 });
    expect(pushedTo("angel").at(-1)).toEqual({ title: "Cat 👋", body: "👋" });
    const before = pushedTo("angel").length;
    expect((await call("cat", "POST", "/v1/asks/nudge", { id: "ask-landlord-1" })).status).toBe(429);
    expect(pushedTo("angel")).toHaveLength(before);
    expect((await call("cat", "GET", "/v1/asks")).body.fromMe[0].nudges).toBe(3);
    // Finished: no more.
    await call("angel", "POST", "/v1/asks/answer", { id: "ask-landlord-1", answer: "done" });
    expect((await call("cat", "POST", "/v1/asks/nudge", { id: "ask-landlord-1" })).status).toBe(409);
  });

  it("the sender can drop it: quietly off both, once it's open", async () => {
    await call("cat", "POST", "/v1/asks", landlord());
    const before = pushedTo("angel").length;
    expect((await call("angel", "POST", "/v1/asks/drop", { id: "ask-landlord-1" })).status).toBe(404);
    expect((await call("cat", "POST", "/v1/asks/drop", { id: "ask-landlord-1" })).body).toEqual({ state: "cancelled" });
    expect((await call("cat", "POST", "/v1/asks/drop", { id: "ask-landlord-1" })).body).toEqual({ state: "cancelled" });
    expect(pushedTo("angel")).toHaveLength(before);
    expect((await call("angel", "GET", "/v1/asks")).body.toMe[0].state).toBe("cancelled");
    expect((await call("angel", "POST", "/v1/asks/answer", { id: "ask-landlord-1", answer: "add" })).status).toBe(409);
  });

  it(`stops at ${MAX_OPEN} open ones per friend`, async () => {
    for (let i = 0; i < MAX_OPEN; i++) {
      expect((await call("cat", "POST", "/v1/asks", landlord({ id: `ask-number-${i}` }))).status).toBe(200);
    }
    expect((await call("cat", "POST", "/v1/asks", landlord({ id: "ask-one-more" }))).status).toBe(429);
    // A finished one makes room.
    await call("angel", "POST", "/v1/asks/answer", { id: "ask-number-0", answer: "decline" });
    expect((await call("cat", "POST", "/v1/asks", landlord({ id: "ask-one-more" }))).status).toBe(200);
  });

  it("someone else can't reuse an id", async () => {
    await befriend("stranger", "angel");
    await call("cat", "POST", "/v1/asks", landlord());
    expect((await call("stranger", "POST", "/v1/asks", landlord())).status).toBe(400);
  });

  it("goes away with either account", async () => {
    await call("cat", "POST", "/v1/asks", landlord());
    expect((await call("cat", "DELETE", "/v1/account")).status).toBe(200);
    const left = await env.DB.prepare("SELECT COUNT(*) AS n FROM friend_ask").first<number>("n");
    expect(left).toBe(0);
  });
});

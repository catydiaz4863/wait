// Friends and sharing, end to end against real SQL (test/d1.ts): friend codes,
// sharing one event, both editing it, saying no and re-inviting, nudges, pushes.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { cleanMinutes, NUDGES_NOW } from "../src/shares";
import { displayCode, makeCode, normalizeCode } from "../src/friends";
import { apnsPayload } from "../src/push";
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

describe("friend codes", () => {
  it("are 6 easy letters, shown as ABC-DEF, and typed any way", () => {
    const code = makeCode();
    expect(code).toMatch(/^[A-HJKMNP-Z2-9]{6}$/);
    expect(displayCode("K7M4QX")).toBe("K7M-4QX");
    expect(normalizeCode(" k7m-4qx ")).toBe("K7M4QX");
    expect(normalizeCode("K7M4Q0")).toBeNull(); // 0 is never in a code
    expect(normalizeCode("K7M")).toBeNull();
  });

  it("is a request until they accept, and then both ways", async () => {
    const asked = await request("cat", "angel");
    expect(asked.body).toEqual({ requested: { id: "angel", name: "Angel" } });
    expect(pushedTo("angel")).toEqual([{ title: "Cat", body: "wants to be friends with you" }]);
    expect((await call("angel", "GET", "/v1/friends")).body).toMatchObject({
      friends: [], requests: [{ id: "cat", name: "Cat" }], sent: [],
    });
    expect((await call("cat", "GET", "/v1/friends")).body).toMatchObject({ friends: [], sent: [{ id: "angel", name: "Angel" }] });
    // Not friends yet: nothing can be shared.
    expect((await call("cat", "POST", "/v1/shares", { kind: "event", id: "date-night", rows: [event()], invite: ["angel"] })).status).toBe(403);

    expect((await call("angel", "POST", "/v1/friends/accept", { id: "cat" })).body).toEqual({ friend: { id: "cat", name: "Cat" } });
    expect(pushedTo("cat")).toEqual([{ title: "Angel", body: "accepted your friend request" }]);
    expect((await call("angel", "GET", "/v1/friends")).body).toMatchObject({ friends: [{ id: "cat", name: "Cat" }], requests: [] });
    expect((await call("cat", "GET", "/v1/friends")).body).toMatchObject({ friends: [{ id: "angel", name: "Angel" }], sent: [] });
    // Cat's own plans never reach Angel.
    await call("cat", "POST", "/v1/sync", {
      since: 0, items: [{ id: "therapy", updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null, item: { id: "therapy" } }],
      events: [], records: [],
    });
    const pulled = (await sync("angel", 0)).body;
    expect(pulled.items).toEqual([]);
    expect(pulled.shares).toEqual({ groups: [], rows: [] });
  });

  it("Not now removes it quietly; both typing codes is a yes; a request can be taken back", async () => {
    await request("cat", "angel");
    await call("angel", "POST", "/v1/friends/decline", { id: "cat" });
    expect((await call("angel", "GET", "/v1/friends")).body.requests).toEqual([]);
    expect(pushedTo("cat")).toEqual([]);
    expect((await call("angel", "POST", "/v1/friends/accept", { id: "cat" })).status).toBe(404);

    await request("cat", "angel");
    expect((await request("angel", "cat")).body).toEqual({ friend: { id: "cat", name: "Cat" } });
    expect((await call("cat", "GET", "/v1/friends")).body.friends).toEqual([{ id: "angel", name: "Angel", straightOn: false, letsMeAdd: false, pictureRev: 0, sharesFree: true, iShareFree: true, freeLevel: "busy", myFreeLevel: "busy", myFreeAlways: "busy" }]);

    await request("stranger", "cat");
    await call("stranger", "POST", "/v1/friends/remove", { id: "cat" });
    expect((await call("cat", "GET", "/v1/friends")).body.requests).toEqual([]);
  });

  it("can't be guessed: wrong codes count, and stop after the daily limit", async () => {
    expect((await call("cat", "POST", "/v1/friends/add", { code: "AAAAAA" })).status).toBe(404);
    expect((await call("cat", "POST", "/v1/friends/add", { code: (await call("cat", "GET", "/v1/friends")).body.me.code })).status).toBe(400);
    for (let i = 0; i < 13; i++) await call("cat", "POST", "/v1/friends/add", { code: "AAAAAA" });
    expect((await befriend("cat", "angel")).status).toBe(429);
  });

  it("keeps a name to 30 plain characters", async () => {
    expect((await call("cat", "POST", "/v1/friends/name", { name: "  Cat\n D " })).body.name).toBe("Cat D");
    expect((await call("cat", "POST", "/v1/friends/name", { name: "x".repeat(31) })).status).toBe(400);
  });
});

describe("a shared event", () => {
  beforeEach(async () => {
    await befriend("cat", "angel");
  });

  it("is one event: invite, going, either edits, both see it", async () => {
    const shared = await call("cat", "POST", "/v1/shares", {
      kind: "event", id: "date-night", rows: [event()], invite: ["angel"], summary: "Date night · Sat 5 PM",
    });
    expect(shared.body).toEqual({ ok: true, invited: ["angel"] });
    expect(pushedTo("angel").at(-1)).toEqual({ title: "Cat invited you", body: "Date night · Sat 5 PM" });

    // Angel sees the invite: the event, and who's on it.
    let pull = (await sync("angel", 0)).body;
    expect(pull.shares.groups[0]).toMatchObject({
      id: "date-night", kind: "event", myStatus: "invited", cancelled: false,
      members: [{ id: "cat", name: "Cat", status: "going", me: false }, { id: "angel", name: "Angel", status: "invited", me: true }],
    });
    expect(pull.shares.rows.map((r: any) => r.data.title)).toEqual(["Date night"]);
    // Not going yet: can't change it.
    await sync("angel", pull.cursor, [event({ title: "Hacked" }) as any].map((r) => ({ ...r, updatedAt: "2026-12-11T11:00:00.000Z" })));

    expect((await call("angel", "POST", "/v1/shares/answer", { groupId: "date-night", going: true })).status).toBe(200);
    expect(pushedTo("cat").at(-1)).toEqual({ title: "Angel is in", body: "Date night" });

    // Angel moves it to 6; Cat sees the change and gets told.
    const moved = { ...event({ startAt: "2026-12-13T00:00:00.000Z" }), updatedAt: "2026-12-11T12:00:00.000Z", announce: "Now Sat 6:00 PM (was 5:00 PM)" };
    await sync("angel", pull.cursor, [moved]);
    expect(pushedTo("cat").at(-1)).toEqual({ title: "Date night changed", body: "Now Sat 6:00 PM (was 5:00 PM) · by Angel" });
    pull = (await sync("cat", 0)).body;
    expect(pull.shares.rows).toEqual([
      { kind: "event", id: "date-night", groupId: "date-night", deleted: false, data: expect.objectContaining({ title: "Date night", startAt: "2026-12-13T00:00:00.000Z" }) },
    ]);
    // An older edit doesn't win.
    await sync("cat", pull.cursor, [{ ...event({ title: "Old" }), updatedAt: "2026-12-11T11:30:00.000Z" }]);
    expect((await sync("angel", 0)).body.shares.rows[0].data.title).toBe("Date night");
  });

  it("moves out of the private backup when shared", async () => {
    await call("cat", "POST", "/v1/sync", {
      since: 0, items: [{ id: "date-night", updatedAt: "2026-12-11T09:00:00.000Z", deletedAt: null, item: { id: "date-night", status: "open" } }],
      events: [], records: [],
    });
    await call("cat", "POST", "/v1/shares", { kind: "event", id: "date-night", rows: [event()], invite: [] });
    expect((await sync("cat", 0)).body.items).toEqual([]);
  });

  it("can't include strangers or someone else's thing", async () => {
    expect((await call("cat", "POST", "/v1/shares", { kind: "event", id: "date-night", rows: [event()], invite: ["stranger"] })).status).toBe(403);
    await call("cat", "POST", "/v1/shares", { kind: "event", id: "date-night", rows: [event()], invite: [] });
    // The stranger can't take over the id, invite themselves or nudge.
    await befriend("stranger", "angel");
    expect((await call("stranger", "POST", "/v1/shares", { kind: "event", id: "date-night", rows: [event()], invite: ["angel"] })).status).toBe(403);
    expect((await call("stranger", "POST", "/v1/shares/answer", { groupId: "date-night", going: true })).status).toBe(403);
    expect((await call("stranger", "POST", "/v1/shares/nudge", { groupId: "date-night", to: "cat" })).status).toBe(403);
    await sync("stranger", 0, [{ ...event({ title: "Mine now" }), updatedAt: "2026-12-11T12:00:00.000Z" }]);
    expect((await sync("cat", 0)).body.shares.rows[0].data.title).toBe("Date night");
  });

  it("after a no: stays on mine, gone from theirs, and I can ask again (up to 3 times)", async () => {
    await call("cat", "POST", "/v1/shares", { kind: "event", id: "date-night", rows: [event()], invite: ["angel"] });
    await call("angel", "POST", "/v1/shares/answer", { groupId: "date-night", going: false });
    expect(pushedTo("cat").at(-1)).toEqual({ title: "Angel can't make it", body: "Date night" });
    let pull = (await sync("angel", 0)).body;
    expect(pull.shares.groups[0].myStatus).toBe("declined");
    expect(pull.shares.rows).toEqual([]);
    expect((await sync("cat", 0)).body.shares.groups[0].members[1]).toMatchObject({ id: "angel", status: "declined" });

    expect((await call("cat", "POST", "/v1/shares/invite", { groupId: "date-night", friendId: "angel", summary: "Let's try again?" })).status).toBe(200);
    expect(pushedTo("angel").at(-1)).toEqual({ title: "Cat invited you", body: "Let's try again?" });
    pull = (await sync("angel", pull.cursor)).body;
    expect(pull.shares.groups[0].myStatus).toBe("invited");
    expect(pull.shares.rows).toHaveLength(1);

    await call("angel", "POST", "/v1/shares/answer", { groupId: "date-night", going: false });
    expect((await call("cat", "POST", "/v1/shares/invite", { groupId: "date-night", friendId: "angel" })).status).toBe(200);
    await call("angel", "POST", "/v1/shares/answer", { groupId: "date-night", going: false });
    expect((await call("cat", "POST", "/v1/shares/invite", { groupId: "date-night", friendId: "angel" })).status).toBe(429);
  });

  it("maybe: sees the event, can't edit it, and can change the answer anytime, even after a no (36.2)", async () => {
    await call("cat", "POST", "/v1/shares", { kind: "event", id: "date-night", rows: [event()], invite: ["angel"] });
    expect((await call("angel", "POST", "/v1/shares/answer", { groupId: "date-night", answer: "maybe" })).status).toBe(200);
    expect(pushedTo("cat").at(-1)).toEqual({ title: "Angel might come", body: "Date night" });
    let pull = (await sync("angel", 0)).body;
    expect(pull.shares.groups[0].myStatus).toBe("maybe");
    expect(pull.shares.rows.map((r: any) => r.data.title)).toEqual(["Date night"]);
    await sync("angel", pull.cursor, [{ ...event({ title: "Hacked" }), updatedAt: "2026-12-11T11:00:00.000Z" }]);
    expect((await sync("cat", 0)).body.shares.rows[0].data.title).toBe("Date night");

    await call("angel", "POST", "/v1/shares/answer", { groupId: "date-night", answer: "no" });
    expect((await call("angel", "POST", "/v1/shares/answer", { groupId: "date-night", answer: "yes" })).status).toBe(200);
    pull = (await sync("angel", 0)).body;
    expect(pull.shares.groups[0].myStatus).toBe("going");
    expect((await call("angel", "POST", "/v1/shares/answer", { groupId: "date-night", answer: "sure" })).status).toBe(400);
  });

  it("cancelled by either: gone for everyone", async () => {
    await call("cat", "POST", "/v1/shares", { kind: "event", id: "date-night", rows: [event()], invite: ["angel"] });
    await call("angel", "POST", "/v1/shares/answer", { groupId: "date-night", going: true });
    const before = (await sync("cat", 0)).body.cursor;
    await sync("angel", 0, [{ ...event(), updatedAt: "2026-12-11T13:00:00.000Z", deletedAt: "2026-12-11T13:00:00.000Z" }]);
    expect(pushedTo("cat").at(-1)).toEqual({ title: "Date night was cancelled", body: "Angel cancelled it." });
    const pull = (await sync("cat", before)).body;
    expect(pull.shares.groups[0].cancelled).toBe(true);
    expect(pull.shares.rows[0].deleted).toBe(true);
    // Nothing more can be done with it.
    expect((await call("cat", "POST", "/v1/shares/invite", { groupId: "date-night", friendId: "angel" })).status).toBe(403);
  });

  it("nudges: 3 right now, scheduled ones don't count, and only going people", async () => {
    await call("cat", "POST", "/v1/shares", { kind: "event", id: "date-night", rows: [event()], invite: ["angel"] });
    expect((await call("cat", "POST", "/v1/shares/nudge", { groupId: "date-night", to: "angel" })).status).toBe(403);
    await call("angel", "POST", "/v1/shares/answer", { groupId: "date-night", going: true });

    expect((await call("cat", "POST", "/v1/shares/nudges", { groupId: "date-night", to: "angel", minutesBefore: [1440, 10080] })).body)
      .toEqual({ ok: true, minutesBefore: [10080, 1440] });
    const lefts = [];
    for (let i = 0; i < NUDGES_NOW + 1; i++) {
      const r = await call("cat", "POST", "/v1/shares/nudge", { groupId: "date-night", to: "angel", text: "Don't forget: Date night tomorrow at 5" });
      lefts.push(r.body.left);
    }
    expect(lefts).toEqual([2, 1, 0, 0]);
    expect(pushedTo("angel").filter((p) => p.title === "👋 Cat nudged you")).toHaveLength(3);

    const angel = (await sync("angel", 0)).body.shares.groups[0];
    expect(angel.nudgesForMe).toEqual([{ from: "cat", fromName: "Cat", minutesBefore: [10080, 1440] }]);
    const cat = (await sync("cat", 0)).body.shares.groups[0];
    expect(cat.myNudges).toEqual([{ to: "angel", sent: 3, minutesBefore: [10080, 1440] }]);
  });

  it("deleting an account takes it off everything", async () => {
    await call("cat", "POST", "/v1/shares", { kind: "event", id: "date-night", rows: [event()], invite: ["angel"] });
    await call("cat", "DELETE", "/v1/account");
    const count = async (table: string) => env.DB.prepare(`SELECT COUNT(*) AS n FROM ${table}`).first<number>("n");
    expect(await count("share_group")).toBe(0);
    expect(await count("share_row")).toBe(0);
    expect(await count("share_member")).toBe(0);
    expect(await count("friend")).toBe(0);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM push_token WHERE account_id = 'cat'").first<number>("n")).toBe(0);
  });
});

describe("a shared list", () => {
  it("entries reach only people going", async () => {
    await befriend("cat", "angel");
    const list = { kind: "list", id: "groceries", groupId: "groceries", updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null, data: { id: "groceries", name: "Groceries" } };
    const eggs = { kind: "listEntry", id: "eggs", groupId: "groceries", updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null, data: { id: "eggs", listId: "groceries", text: "Eggs" } };
    await call("cat", "POST", "/v1/shares", { kind: "list", id: "groceries", rows: [list, eggs], invite: ["angel"] });
    expect((await sync("angel", 0)).body.shares.rows.map((r: any) => r.id)).toEqual(["groceries"]);
    await call("angel", "POST", "/v1/shares/answer", { groupId: "groceries", going: true });
    const pull = (await sync("angel", 0)).body;
    expect(pull.shares.rows.map((r: any) => r.id).sort()).toEqual(["eggs", "groceries"]);
    // Angel adds tortillas; Cat gets it.
    await sync("angel", pull.cursor, [{ ...eggs, id: "tortillas", data: { id: "tortillas", listId: "groceries", text: "Tortillas" } }]);
    expect((await sync("cat", 0)).body.shares.rows.map((r: any) => r.id).sort()).toEqual(["eggs", "groceries", "tortillas"]);
    // Nudges are only for events.
    expect((await call("cat", "POST", "/v1/shares/nudge", { groupId: "groceries", to: "angel" })).status).toBe(403);
  });

  it("only the owner changes its settings or who's on it; the others add to it (51.9)", async () => {
    await befriend("cat", "angel");
    await account("ale", "Ale");
    await befriend("angel", "ale");
    const list = { kind: "list", id: "books", groupId: "books", updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null, data: { id: "books", name: "Books" } };
    await call("cat", "POST", "/v1/shares", { kind: "list", id: "books", rows: [list], invite: ["angel"] });
    await call("angel", "POST", "/v1/shares/answer", { groupId: "books", going: true });

    // Angel renames it and deletes it: neither lands.
    await sync("angel", 0, [{ ...list, updatedAt: "2026-12-12T10:00:00.000Z", data: { id: "books", name: "Angel's books", addOns: { link: true } } }]);
    await sync("angel", 0, [{ ...list, updatedAt: "2026-12-13T10:00:00.000Z", deletedAt: "2026-12-13T10:00:00.000Z" }]);
    const row = (await sync("cat", 0)).body.shares.rows.find((r: any) => r.id === "books");
    expect(row.data.name).toBe("Books");
    expect(row.deleted).toBe(false);
    // Angel can't bring in someone else, either way.
    expect((await call("angel", "POST", "/v1/shares/invite", { groupId: "books", friendId: "ale" })).status).toBe(403);
    expect((await call("angel", "POST", "/v1/shares", { kind: "list", id: "books", rows: [list], invite: ["ale"] })).status).toBe(403);
    // But adds to it.
    await sync("angel", 0, [{ kind: "listEntry", id: "dune", groupId: "books", updatedAt: "2026-12-12T10:00:00.000Z", deletedAt: null, data: { id: "dune", listId: "books", text: "Dune" } }]);
    expect((await sync("cat", 0)).body.shares.rows.map((r: any) => r.id).sort()).toEqual(["books", "dune"]);
    // Cat renames it: everyone gets it.
    await sync("cat", 0, [{ ...list, updatedAt: "2026-12-14T10:00:00.000Z", data: { id: "books", name: "Book club" } }]);
    expect((await sync("angel", 0)).body.shares.rows.find((r: any) => r.id === "books").data.name).toBe("Book club");
  });
});

describe("leaving and losing a shared list (L1, L2)", () => {
  const list = { kind: "list", id: "groceries", groupId: "groceries", updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null, data: { id: "groceries", name: "Groceries" } };
  const eggs = { kind: "listEntry", id: "eggs", groupId: "groceries", updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null, data: { id: "eggs", listId: "groceries", text: "Eggs" } };
  beforeEach(async () => {
    await befriend("cat", "angel");
    await account("ale", "Ale");
    await befriend("cat", "ale");
    await call("cat", "POST", "/v1/shares", { kind: "list", id: "groceries", rows: [list, eggs], invite: ["angel", "ale"] });
    await call("angel", "POST", "/v1/shares/answer", { groupId: "groceries", going: true });
    await call("ale", "POST", "/v1/shares/answer", { groupId: "groceries", going: true });
    pushes = [];
  });

  it("anyone can leave, and nobody is told", async () => {
    await call("angel", "POST", "/v1/shares/answer", { groupId: "groceries", answer: "no" });
    expect(pushes).toEqual([]);
    expect((await sync("angel", 0)).body.shares.groups[0].myStatus).toBe("declined");
  });

  it("the owner can take someone off, quietly; they can't come back on their own; others don't see them", async () => {
    expect((await call("angel", "POST", "/v1/shares/remove", { groupId: "groceries", who: "ale" })).status).toBe(403);
    expect((await call("cat", "POST", "/v1/shares/remove", { groupId: "groceries", who: "ale" })).status).toBe(200);
    expect(pushes).toEqual([]);
    const ale = (await sync("ale", 0)).body.shares;
    expect(ale.groups[0].myStatus).toBe("removed");
    expect(ale.rows).toEqual([]);
    expect((await call("ale", "POST", "/v1/shares/answer", { groupId: "groceries", answer: "yes" })).status).toBe(403);
    const angel = (await sync("angel", 0)).body.shares.groups[0];
    expect(angel.members.map((m: any) => m.id)).toEqual(["cat", "angel"]);
    // The owner can invite them back.
    expect((await call("cat", "POST", "/v1/shares/invite", { groupId: "groceries", friendId: "ale" })).status).toBe(200);
  });

  it("the owner deleting their account deletes it for everyone", async () => {
    const before = (await sync("angel", 0)).body.cursor;
    await call("cat", "DELETE", "/v1/account");
    const pull = (await sync("angel", before)).body.shares;
    expect(pull.groups.map((g: any) => [g.id, g.cancelled])).toEqual([["groceries", true]]);
    expect(pull.rows.every((r: any) => r.deleted)).toBe(true);
  });

  it("someone else deleting their account only takes them off", async () => {
    await call("angel", "DELETE", "/v1/account");
    const cat = (await sync("cat", 0)).body.shares;
    expect(cat.groups[0].cancelled).toBe(false);
    expect(cat.groups[0].members.map((m: any) => m.id)).toEqual(["cat", "ale"]);
  });
});

describe("lists that do more (48)", () => {
  const list = (id = "wish") => ({ kind: "list", id, groupId: id, updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null, data: { id, name: id === "wish" ? "Cat's wish list" : "Holiday gifts" } });
  const entry = (id: string, groupId: string, extra: Record<string, unknown> = {}) => ({
    kind: "listEntry", id, groupId, updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null,
    data: { id, listId: groupId, text: id, ...extra },
  });
  const claim = (by: string, entryId: string, groupId: string, extra: Record<string, unknown> = {}) => ({
    kind: "claim", id: `c-${by}-${entryId}`, groupId, updatedAt: "2026-12-12T10:00:00.000Z", deletedAt: null,
    data: { entryId, by, ...extra },
  });
  const ids = async (who: string) => (await sync(who, 0)).body.shares.rows.map((r: any) => r.id).sort();

  beforeEach(async () => {
    await account("ale", "Ale");
    await account("maya", "Maya");
  });

  it("can see only: friends look and claim, and the owner never sees the claims", async () => {
    await befriend("cat", "angel");
    await befriend("cat", "ale");
    await call("cat", "POST", "/v1/shares", { kind: "list", id: "wish", rows: [list(), entry("camera", "wish")], invite: ["angel", "ale"] });
    expect((await call("angel", "POST", "/v1/shares/view-only", { groupId: "wish", on: true })).status).toBe(403);
    expect((await call("cat", "POST", "/v1/shares/view-only", { groupId: "wish", on: true })).body.viewOnly).toBe(true);
    await call("angel", "POST", "/v1/shares/answer", { groupId: "wish", answer: "yes" });
    await call("ale", "POST", "/v1/shares/answer", { groupId: "wish", answer: "yes" });
    expect((await sync("angel", 0)).body.shares.groups[0].viewOnly).toBe(true);

    // Angel can't change it, but can say "I'm getting this".
    await sync("angel", 0, [entry("camera", "wish", { text: "Cheap camera" }), entry("socks", "wish"), claim("angel", "camera", "wish")]);
    // A claim pretending to be Ale's doesn't land.
    await sync("angel", 0, [claim("ale", "camera", "wish")]);
    expect(await ids("ale")).toEqual(["c-angel-camera", "camera", "wish"]);
    expect(await ids("cat")).toEqual(["camera", "wish"]);
    const camera = (await sync("cat", 0)).body.shares.rows.find((r: any) => r.id === "camera");
    expect(camera.data.text).toBe("camera");
    expect(JSON.stringify((await sync("cat", 0)).body)).not.toContain("c-angel");

    // Turned off: it's an ordinary shared list again.
    await call("cat", "POST", "/v1/shares/view-only", { groupId: "wish", on: false });
    await sync("angel", 0, [entry("socks", "wish")]);
    expect(await ids("cat")).toEqual(["c-angel-camera", "camera", "socks", "wish"]);
  });

  it("ratings and comments are each person's own, and look-only friends just look (54)", async () => {
    await befriend("cat", "angel");
    await befriend("cat", "ale");
    await call("cat", "POST", "/v1/shares", { kind: "list", id: "wish", rows: [list(), entry("piranesi", "wish")], invite: ["angel", "ale"] });
    await call("angel", "POST", "/v1/shares/answer", { groupId: "wish", answer: "yes" });
    await call("ale", "POST", "/v1/shares/answer", { groupId: "wish", answer: "yes" });
    const rating = (by: string, value: number, id = `r-${by}-piranesi`) => ({
      kind: "rating", id, groupId: "wish", updatedAt: "2026-12-12T10:00:00.000Z", deletedAt: null,
      data: { entryId: "piranesi", by, values: { stars: value } },
    });
    const comment = (by: string, text: string, n = 1) => ({
      kind: "comment", id: `m-${by}-${n}`, groupId: "wish", updatedAt: "2026-12-12T10:00:00.000Z", deletedAt: null,
      data: { entryId: "piranesi", by, text },
    });
    // Both rate at once: neither overwrites the other.
    await sync("angel", 0, [rating("angel", 5), comment("angel", "The ending got me")]);
    await sync("ale", 0, [rating("ale", 3)]);
    // Pretending to be someone else, or a silly value, doesn't land.
    await sync("angel", 0, [rating("ale", 1), rating("angel", 99, "r-angel-other"), comment("angel", "x".repeat(501), 2)]);
    expect(await ids("cat")).toEqual(["m-angel-1", "piranesi", "r-ale-piranesi", "r-angel-piranesi", "wish"]);
    const ale = (await sync("cat", 0)).body.shares.rows.find((r: any) => r.id === "r-ale-piranesi");
    expect(ale.data.values.stars).toBe(3);

    // Look-only: friends can't rate or comment, only say they're getting it.
    await call("cat", "POST", "/v1/shares/view-only", { groupId: "wish", on: true });
    await sync("ale", 0, [rating("ale", 5), comment("ale", "Hi", 3)]);
    const after = (await sync("cat", 0)).body.shares.rows;
    expect(after.find((r: any) => r.id === "r-ale-piranesi").data.values.stars).toBe(3);
    expect(after.some((r: any) => r.id === "m-ale-3")).toBe(false);
  });

  it("a gift for someone on the list never reaches them", async () => {
    await befriend("cat", "angel");
    await befriend("cat", "maya");
    await call("cat", "POST", "/v1/shares", {
      kind: "list", id: "gifts", rows: [list("gifts"), entry("candle", "gifts", { forAccount: "maya" }), entry("tickets", "gifts")],
      invite: ["angel", "maya"],
    });
    await call("angel", "POST", "/v1/shares/answer", { groupId: "gifts", answer: "yes" });
    await call("maya", "POST", "/v1/shares/answer", { groupId: "gifts", answer: "yes" });
    await sync("angel", 0, [claim("angel", "candle", "gifts", { forAccount: "maya" }), claim("angel", "tickets", "gifts")]);
    expect(await ids("angel")).toEqual(["c-angel-candle", "c-angel-tickets", "candle", "gifts", "tickets"]);
    expect(await ids("maya")).toEqual(["c-angel-tickets", "gifts", "tickets"]);
    // Not a can-see-only list: Cat sees who's getting what.
    expect(await ids("cat")).toEqual(["c-angel-candle", "c-angel-tickets", "candle", "gifts", "tickets"]);
  });

  it("heading to the store tells the others, never where, and not too often", async () => {
    await befriend("cat", "angel");
    await call("cat", "POST", "/v1/shares", { kind: "list", id: "groceries", rows: [{ ...list("groceries"), data: { id: "groceries", name: "Groceries" } }], invite: ["angel"] });
    expect((await call("angel", "POST", "/v1/shares/heading", { groupId: "groceries" })).status).toBe(403);
    await call("angel", "POST", "/v1/shares/answer", { groupId: "groceries", answer: "yes" });
    pushes = [];
    const first = await call("angel", "POST", "/v1/shares/heading", { groupId: "groceries" });
    expect(first.body).toEqual({ ok: true, told: 1 });
    expect(pushedTo("cat")).toEqual([{ title: "🛒 Angel is heading to the store", body: "Need anything? Add it to Groceries now." }]);
    expect(pushedTo("angel")).toEqual([]);
    expect((await call("angel", "POST", "/v1/shares/heading", { groupId: "groceries" })).status).toBe(429);
    expect((await call("cat", "POST", "/v1/shares/heading", { groupId: "groceries" })).status).toBe(200);
  });
});

describe("helpers", () => {
  it("scheduled nudges: 5 minutes to 30 days, at most 4, longest first", () => {
    expect(cleanMinutes([60, 10080])).toEqual([10080, 60]);
    expect(cleanMinutes([1])).toBeNull();
    expect(cleanMinutes([60, 60])).toBeNull();
    expect(cleanMinutes([5, 10, 15, 20, 25])).toBeNull();
    expect(cleanMinutes("1440")).toBeNull();
  });

  it("a push syncs the phone in the background and stays short", () => {
    const payload = apnsPayload({ title: "Cat invited you", body: "x".repeat(300), groupId: "g" });
    expect(payload.aps["content-available"]).toBe(1);
    expect(payload.aps.alert.body.length).toBe(180);
    expect(payload).toMatchObject({ source: "friends", groupId: "g" });
    expect(payload.aps["mutable-content"]).toBeUndefined();
    expect(payload).not.toHaveProperty("from");
  });

  it("says who it's from, so the phone can show their face", async () => {
    await request("cat", "angel");
    const push = pushes.filter((p) => p.token === tokenOf("angel")).at(-1)!;
    expect(push.body.aps["mutable-content"]).toBe(1);
    expect(push.body.from).toEqual({ id: "cat", name: "Cat" });
  });
});

describe("circles", () => {
  it("go to my own backup only, and friends never see them", async () => {
    await befriend("cat", "angel");
    const circle = { kind: "circle", id: "girls", updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null, data: { id: "girls", name: "Girls", emoji: "💅", members: ["angel"] } };
    expect((await call("cat", "POST", "/v1/sync", { since: 0, items: [], events: [], records: [circle], shares: [] })).status).toBe(200);
    const mine = (await call("cat", "POST", "/v1/sync", { since: 0, items: [], events: [], records: [], shares: [] })).body;
    expect(mine.records.map((r: any) => [r.kind, r.data.name])).toEqual([["circle", "Girls"]]);
    const theirs = (await call("angel", "POST", "/v1/sync", { since: 0, items: [], events: [], records: [], shares: [] })).body;
    expect(theirs.records).toEqual([]);
    expect(JSON.stringify(theirs)).not.toContain("Girls");
  });
});

describe("links", () => {
  it("sync to my own backup, so Linked works on every phone", async () => {
    const link = {
      kind: "link", id: "item:todo>item:brunch", updatedAt: "2026-12-28T10:00:00.000Z", deletedAt: null,
      data: { id: "item:todo>item:brunch", fromKind: "item", fromId: "todo", toKind: "item", toId: "brunch" },
    };
    expect((await call("cat", "POST", "/v1/sync", { since: 0, items: [], events: [], records: [link], shares: [] })).status).toBe(200);
    const mine = (await call("cat", "POST", "/v1/sync", { since: 0, items: [], events: [], records: [], shares: [] })).body;
    expect(mine.records.map((r: any) => [r.kind, r.data.toId])).toEqual([["link", "brunch"]]);
  });
});

// "Share when I'm free" and profile pictures, end to end against real SQL.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { cleanBlocks, cleanPicture } from "../src/freetime";
import { makeD1 } from "./d1";

let env: Env;

async function account(id: string, name: string): Promise<void> {
  await env.DB.prepare("INSERT INTO account (id, apple_sub, created_at, name) VALUES (?1, ?2, ?3, ?4)")
    .bind(id, `sub-${id}`, new Date().toISOString(), name).run();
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

async function befriend(a: string, b: string) {
  const code = (await call(b, "GET", "/v1/friends")).body.me.code;
  await call(a, "POST", "/v1/friends/add", { code });
  await call(b, "POST", "/v1/friends/accept", { id: a });
}

const now = () => Math.floor(Date.now() / 1000);
const hours = (n: number) => n * 3600;
// A tiny real JPEG start, base64.
const JPEG = "/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2Q==";

beforeEach(async () => {
  env = { DB: makeD1() } as Env;
  vi.stubGlobal("fetch", async () => new Response(null, { status: 200 }));
  await account("cat", "Cat");
  await account("jenny", "Jenny");
  await account("stranger", "Stranger");
  await befriend("cat", "jenny");
});

afterEach(() => vi.unstubAllGlobals());

describe("share when I'm free", () => {
  it("is off until I turn it on, and then only the friend I picked sees it", async () => {
    const work: [number, number] = [now() + hours(2), now() + hours(10)];
    // Not sharing: my phone's busy times aren't kept.
    expect((await call("jenny", "POST", "/v1/free/blocks", { blocks: [work] })).body).toEqual({ ok: true, kept: false });
    expect((await call("cat", "POST", "/v1/free/of", { id: "jenny" })).body).toEqual({ shared: false, blocks: [] });
    expect((await call("cat", "GET", "/v1/friends")).body.friends[0]).toMatchObject({ sharesFree: false, iShareFree: false });

    expect((await call("jenny", "POST", "/v1/free/share", { id: "cat", on: true })).status).toBe(200);
    expect((await call("jenny", "POST", "/v1/free/blocks", { blocks: [work] })).body).toEqual({ ok: true, kept: true });
    expect((await call("cat", "POST", "/v1/free/of", { id: "jenny" })).body).toMatchObject({ shared: true, blocks: [work] });
    expect((await call("cat", "GET", "/v1/friends")).body.friends[0]).toMatchObject({ sharesFree: true, iShareFree: false });
    expect((await call("jenny", "GET", "/v1/friends")).body.friends[0]).toMatchObject({ sharesFree: false, iShareFree: true });

    // Cat didn't share back, so Jenny sees nothing of Cat's.
    expect((await call("jenny", "POST", "/v1/free/of", { id: "cat" })).body.shared).toBe(false);
    // Someone who isn't a friend can't turn it on or look.
    expect((await call("jenny", "POST", "/v1/free/share", { id: "stranger", on: true })).status).toBe(404);
    expect((await call("stranger", "POST", "/v1/free/of", { id: "jenny" })).body.shared).toBe(false);
  });

  it("deletes my busy times once nobody sees them", async () => {
    await call("jenny", "POST", "/v1/free/share", { id: "cat", on: true });
    await call("jenny", "POST", "/v1/free/blocks", { blocks: [[now() + hours(1), now() + hours(2)]] });
    await call("jenny", "POST", "/v1/free/share", { id: "cat", on: false });
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM busy_block").first("n")).toBe(0);
  });

  it("stops when we stop being friends, and goes with my account", async () => {
    await call("jenny", "POST", "/v1/free/share", { id: "cat", on: true });
    await call("jenny", "POST", "/v1/free/blocks", { blocks: [[now() + hours(1), now() + hours(2)]] });
    await call("cat", "POST", "/v1/friends/remove", { id: "jenny" });
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM free_share").first("n")).toBe(0);

    await befriend("cat", "jenny");
    await call("jenny", "POST", "/v1/free/share", { id: "cat", on: true });
    await call("jenny", "POST", "/v1/free/blocks", { blocks: [[now() + hours(1), now() + hours(2)]] });
    expect((await call("jenny", "DELETE", "/v1/account")).status).toBe(200);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM free_share").first("n")).toBe(0);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM busy_block").first("n")).toBe(0);
  });

  it("keeps only the coming week, sorted and merged", () => {
    const at = new Date("2026-12-15T12:00:00Z");
    const t = Math.floor(at.getTime() / 1000);
    expect(cleanBlocks([[t + 50, t + 100], [t + 10, t + 60], [t - hours(48), t - hours(47)], [t + hours(24 * 30), t + hours(24 * 30) + 5]], at))
      .toEqual([[t + 10, t + 100]]);
    expect(cleanBlocks([[t + 10, t]], at)).toBeNull();
    expect(cleanBlocks([["a", "b"]], at)).toBeNull();
    expect(cleanBlocks("nope", at)).toBeNull();
  });
});

describe("profile pictures", () => {
  it("friends see my picture, strangers don't, and I can take it off", async () => {
    expect((await call("cat", "POST", "/v1/picture", { data: JPEG })).body).toEqual({ ok: true, rev: 1 });
    expect((await call("jenny", "GET", "/v1/friends")).body.friends[0].pictureRev).toBe(1);
    expect((await call("jenny", "POST", "/v1/picture/of", { id: "cat" })).body).toEqual({ data: JPEG, rev: 1 });
    expect((await call("cat", "POST", "/v1/picture/of", { id: "cat" })).body.data).toBe(JPEG);
    expect((await call("cat", "POST", "/v1/picture/of", { id: "me" })).body.data).toBe(JPEG);
    expect((await call("stranger", "POST", "/v1/picture/of", { id: "cat" })).status).toBe(404);

    expect((await call("cat", "POST", "/v1/picture", { data: "" })).body).toEqual({ ok: true, rev: 2 });
    expect((await call("jenny", "POST", "/v1/picture/of", { id: "cat" })).body).toEqual({ data: null, rev: 2 });
  });

  it("only takes small JPEGs", async () => {
    expect(cleanPicture(JPEG)).toBe(JPEG);
    expect(cleanPicture("iVBORw0KGgo=")).toBeNull(); // a PNG
    expect(cleanPicture("/9j/" + "A".repeat(120_000))).toBeNull();
    expect(cleanPicture("not base64!")).toBeNull();
    expect((await call("cat", "POST", "/v1/picture", { data: "iVBORw0KGgo=" })).status).toBe(400);
  });
});

describe("friends can see my vibe", () => {
  it("is off until I turn it on, only takes known vibes, and clears when off", async () => {
    expect((await call("jenny", "GET", "/v1/friends")).body.friends[0].vibe).toBeUndefined();
    expect((await call("cat", "POST", "/v1/vibe", { vibe: "social", label: "December" })).body).toEqual({ ok: true });
    expect((await call("jenny", "GET", "/v1/friends")).body.friends[0]).toMatchObject({ vibe: "social", vibeLabel: "December" });
    expect((await call("cat", "POST", "/v1/vibe", { vibe: "<script>" })).status).toBe(400);
    expect((await call("cat", "POST", "/v1/vibe", {})).status).toBe(400);
    expect((await call("cat", "POST", "/v1/vibe", { vibe: "" })).body).toEqual({ ok: true });
    expect((await call("jenny", "GET", "/v1/friends")).body.friends[0].vibe).toBeUndefined();
  });
});

// Blocking someone, end to end against real SQL.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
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
  await account("angel", "Angel");
  await befriend("cat", "jenny");
  await befriend("cat", "angel");
  await befriend("angel", "jenny");
});

afterEach(() => vi.unstubAllGlobals());


const event = (id: string) => ({
  kind: "event", id, groupId: id, updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null,
  data: { id, title: "Plan", timePrecision: "exact", startAt: "2027-01-12T23:00:00.000Z" },
});
const myStatus = async (who: string, id: string) =>
  ((await call(who, "POST", "/v1/sync", { since: 0, items: [], events: [], records: [], shares: [] })).body.shares?.groups ?? [])
    .find((g: any) => g.id === id)?.myStatus;

describe("blocking", () => {
  it("ends the friendship, and to them my code looks like it doesn't exist", async () => {
    const myCode = (await call("cat", "GET", "/v1/friends")).body.me.code;
    const theirCode = (await call("jenny", "GET", "/v1/friends")).body.me.code;
    await call("jenny", "POST", "/v1/free/share", { id: "cat", on: true });
    expect((await call("jenny", "POST", "/v1/asks", { id: "ask-call-1", to: "cat", title: "Call me", startsAt: null, precision: "none" })).status).toBe(200);

    expect((await call("cat", "POST", "/v1/friends/block", { id: "jenny" })).status).toBe(200);
    const mine = (await call("cat", "GET", "/v1/friends")).body;
    expect(mine.friends.map((f: any) => f.id)).toEqual(["angel"]);
    expect(mine.blocked).toEqual([{ id: "jenny", name: "Jenny" }]);
    expect((await call("jenny", "GET", "/v1/friends")).body.friends.map((f: any) => f.id)).toEqual(["angel"]);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM free_share WHERE account_id IN ('cat', 'jenny') AND friend_id IN ('cat', 'jenny')").first("n")).toBe(0);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM friend_ask").first("n")).toBe(0);

    // Jenny can't ask again: same answer as a code that doesn't exist.
    expect((await call("jenny", "POST", "/v1/friends/add", { code: myCode })).status).toBe(404);
    expect((await call("jenny", "POST", "/v1/friends/add", { code: "ZZZ-ZZZ" })).status).toBe(404);
    // I'm told why.
    expect((await call("cat", "POST", "/v1/friends/add", { code: theirCode })).body.error).toBe("blocked");
    // Nothing else gets through either.
    expect((await call("jenny", "POST", "/v1/asks", { id: "ask-hi-2", to: "cat", title: "Hi", startsAt: null, precision: "none" })).status).toBe(403);
    expect((await call("jenny", "POST", "/v1/picture/of", { id: "cat" })).status).toBe(404);

    // Unblocking doesn't make us friends again.
    await call("cat", "POST", "/v1/friends/unblock", { id: "jenny" });
    const after = (await call("cat", "GET", "/v1/friends")).body;
    expect(after.blocked).toEqual([]);
    expect(after.friends.map((f: any) => f.id)).toEqual(["angel"]);
    expect((await call("jenny", "POST", "/v1/friends/add", { code: myCode })).body.requested.id).toBe("cat");
  });

  it("whatever they host leaves my app; on a third friend's plan we stay, without nudges between us", async () => {
    await call("jenny", "POST", "/v1/shares", { kind: "event", id: "just-us", rows: [event("just-us")], invite: ["cat"] });
    await call("cat", "POST", "/v1/shares/answer", { groupId: "just-us", going: true });
    await call("angel", "POST", "/v1/shares", { kind: "event", id: "group", rows: [event("group")], invite: ["cat", "jenny"] });
    await call("cat", "POST", "/v1/shares/answer", { groupId: "group", going: true });
    await call("jenny", "POST", "/v1/shares/answer", { groupId: "group", going: true });
    expect((await call("jenny", "POST", "/v1/shares/nudge", { groupId: "group", to: "cat", text: "Don't forget" })).status).toBe(200);

    expect((await call("cat", "POST", "/v1/friends/block", { id: "jenny" })).body.left).toEqual(["just-us"]);
    expect(await myStatus("cat", "just-us")).toBe("declined");
    expect(await myStatus("cat", "group")).toBe("going");
    expect((await call("jenny", "POST", "/v1/shares/nudge", { groupId: "group", to: "cat", text: "Don't forget" })).status).toBe(403);
    expect((await call("cat", "POST", "/v1/shares/nudge", { groupId: "group", to: "jenny", text: "Hi" })).status).toBe(403);
    // Angel isn't affected.
    expect((await call("jenny", "POST", "/v1/shares/nudge", { groupId: "group", to: "angel", text: "Don't forget" })).status).toBe(200);
  });

  it("works on someone who only sent a request, and goes with my account", async () => {
    await account("marco", "Marco");
    const myCode = (await call("cat", "GET", "/v1/friends")).body.me.code;
    await call("marco", "POST", "/v1/friends/add", { code: myCode });
    expect((await call("cat", "GET", "/v1/friends")).body.requests).toEqual([{ id: "marco", name: "Marco" }]);
    await call("cat", "POST", "/v1/friends/block", { id: "marco" });
    expect((await call("cat", "GET", "/v1/friends")).body.requests).toEqual([]);
    expect((await call("cat", "POST", "/v1/friends/block", { id: "cat" })).status).toBe(400);
    expect((await call("cat", "POST", "/v1/friends/block", { id: "nobody" })).status).toBe(404);
    expect((await call("cat", "DELETE", "/v1/account")).status).toBe(200);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM block").first("n")).toBe(0);
  });
});

describe("reporting someone", () => {
  it("keeps who, why and the name they had, takes only known reasons, and goes with the account", async () => {
    expect((await call("cat", "POST", "/v1/friends/report", { id: "jenny", reason: "harassment", note: "  mean messages  " })).body)
      .toEqual({ ok: true });
    const row = await env.DB.prepare("SELECT * FROM report").first<any>();
    expect(row).toMatchObject({ reporter_id: "cat", reported_id: "jenny", reason: "harassment", note: "mean messages", reported_name: "Jenny" });
    expect((await call("cat", "POST", "/v1/friends/report", { id: "jenny", reason: "nope" })).status).toBe(400);
    expect((await call("cat", "POST", "/v1/friends/report", { id: "cat", reason: "spam" })).status).toBe(400);
    expect((await call("cat", "POST", "/v1/friends/report", { id: "nobody", reason: "spam" })).status).toBe(404);
    expect((await call("jenny", "DELETE", "/v1/account")).status).toBe(200);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM report").first("n")).toBe(0);
  });

  it("tells the owner without names, and only the owner can see and handle reports", async () => {
    await account("zed", "Zed");
    // Cat signed up first, so Cat is the owner.
    await env.DB.prepare("UPDATE account SET created_at = '2020-01-01T00:00:00.000Z' WHERE id = 'cat'").run();
    await env.DB.prepare("UPDATE account SET picture = 'abc', picture_rev = 1 WHERE id = 'zed'").run();
    const sent: { to: string[]; title: string; body: string }[] = [];
    const { report } = await import("../src/block");
    const request = new Request("https://wait.test", { method: "POST", body: JSON.stringify({ id: "zed", reason: "inappropriate" }) });
    await report(request, env, "jenny", new Date(), async (_env, to, message) => { sent.push({ to, ...message }); });
    expect(sent).toEqual([{ to: ["cat"], title: "🚩 New report", body: "Inappropriate name or picture. Open Settings → Reports." }]);
    expect(sent[0].body).not.toContain("Zed");

    expect((await call("jenny", "GET", "/v1/reports")).status).toBe(404);
    const open = (await call("cat", "GET", "/v1/reports")).body.reports;
    expect(open).toHaveLength(1);
    expect(open[0]).toMatchObject({ reason: "inappropriate", reportedId: "zed", nameNow: "Zed", hasPicture: true, timesReported: 1 });

    expect((await call("jenny", "POST", "/v1/reports/handled", { id: open[0].id })).status).toBe(404);
    expect((await call("cat", "POST", "/v1/reports/handled", { id: open[0].id, action: "bogus" })).status).toBe(400);
    expect((await call("cat", "POST", "/v1/reports/handled", { id: open[0].id, action: "picture" })).status).toBe(200);
    expect(await env.DB.prepare("SELECT picture, picture_rev FROM account WHERE id = 'zed'").first()).toEqual({ picture: null, picture_rev: 2 });
    expect((await call("cat", "GET", "/v1/reports")).body.reports).toHaveLength(0);
  });
});

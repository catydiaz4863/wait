// The bell's activity history: every push about a friend's action is kept 30 days, with my
// own steps ("You joined Gym"), and each line says what it's about so it can be opened.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { keepsActivity, listActivity, recordActivity } from "../src/activity";
import { sendPush } from "../src/push";
import { eraseStatements } from "../src/sweep";
import { addDays, localDay } from "../src/challenges";
import { makeD1 } from "./d1";

let env: Env;
const TZ = "America/Chicago";

async function account(id: string, name: string, created: string) {
  await env.DB.prepare("INSERT INTO account (id, apple_sub, created_at, name) VALUES (?1, ?2, ?3, ?4)")
    .bind(id, `sub-${id}`, created, name).run();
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

const activity = async (who: string) => (await call(who, "GET", "/v1/activity")).body.items as any[];

beforeEach(async () => {
  env = { DB: makeD1(), CHALLENGES: "on" } as Env;
  vi.stubGlobal("fetch", async () => new Response(null, { status: 200 }));
  await account("cat", "Cat", "2026-01-01T00:00:00.000Z");
  await account("angel", "Angel", "2026-01-02T00:00:00.000Z");
});

afterEach(() => vi.unstubAllGlobals());

describe("what's kept", () => {
  it("keeps pushes about something or from a friend, not owner alerts or app updates", () => {
    expect(keepsActivity({ title: "🏆 Angel is in", body: "Gym", groupId: "challenge:c1" })).toBe(true);
    expect(keepsActivity({ title: "Angel can't make it", body: "Dinner", planId: "p1" })).toBe(true);
    expect(keepsActivity({ title: "👋 Angel nudged you", body: "x", from: { id: "angel", name: "Angel" } })).toBe(true);
    expect(keepsActivity({ title: "🚩 New report", body: "Spam" })).toBe(false);
    expect(keepsActivity({ title: "A new wait. is ready", body: "Build 15", groupId: "x", opens: "testflight" })).toBe(false);
    expect(keepsActivity({ title: "Quiet", body: "x", groupId: "g", activity: false })).toBe(false);
  });

  it("a push lands in the history even with no push key set up", async () => {
    await sendPush(env, ["cat"], { title: "🏆 Angel is in", body: "Gym starts Mon.", groupId: "challenge:c1",
      from: { id: "angel", name: "Angel" } });
    await sendPush(env, ["cat"], { title: "🚩 New report", body: "Spam. Open Settings → Reports." });
    expect(await activity("cat")).toEqual([expect.objectContaining({
      title: "🏆 Angel is in", body: "Gym starts Mon.", groupId: "challenge:c1",
      from: { id: "angel", name: "Angel" }, mine: false,
    })]);
    expect(await activity("angel")).toEqual([]);
  });
});

describe("the list", () => {
  it("newest first, 30 days, and nothing from someone I blocked", async () => {
    const now = Date.now();
    const ago = (days: number) => new Date(now - days * 86_400_000);
    await recordActivity(env, ["cat"], { title: "Old", body: "x", groupId: "g" }, { now: ago(31) });
    await recordActivity(env, ["cat"], { title: "Last week", body: "x", groupId: "g" }, { now: ago(6) });
    await recordActivity(env, ["cat"], { title: "Today", body: "x", planId: "p" }, { now: ago(0) });
    expect((await activity("cat")).map((a) => a.title)).toEqual(["Today", "Last week"]);
    const left = await env.DB.prepare("SELECT COUNT(*) AS n FROM activity").first<number>("n");
    expect(left).toBe(2);

    await recordActivity(env, ["cat"], { title: "From Angel", body: "x", from: { id: "angel", name: "Angel" } });
    await env.DB.prepare("INSERT INTO block (account_id, blocked_id, created_at) VALUES ('cat', 'angel', ?1)")
      .bind(new Date().toISOString()).run();
    expect((await activity("cat")).map((a) => a.title)).not.toContain("From Angel");
  });

  it("the hourly clean-up erases anything past 30 days", async () => {
    await recordActivity(env, ["angel"], { title: "Old", body: "x", groupId: "g" }, { now: new Date(Date.now() - 40 * 86_400_000) });
    await env.DB.batch(eraseStatements(env, new Date()));
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM activity").first<number>("n")).toBe(0);
  });

  it("a to-do a friend sent keeps its id, so the line opens it", async () => {
    await sendPush(env, ["cat"], { title: "Angel asked you something 👋", body: "Grab dog food", askId: "ask-1",
      from: { id: "angel", name: "Angel" } });
    expect((await activity("cat"))[0]).toEqual(expect.objectContaining({ askId: "ask-1", title: "Angel asked you something 👋" }));
    expect(keepsActivity({ title: "x", body: "y", askId: "ask-1" })).toBe(true);
  });

  it("is only my own", async () => {
    const response = await listActivity(env, "nobody");
    expect(((await response.json()) as any).items).toEqual([]);
  });
});

describe("challenges", () => {
  it("my own steps are in my history: who I challenged, and that I joined", async () => {
    const code = (await call("angel", "GET", "/v1/friends")).body.me.code;
    await call("cat", "POST", "/v1/friends/add", { code });
    await call("angel", "POST", "/v1/friends/accept", { id: "cat" });
    const d = localDay(new Date(), TZ);
    const monday = addDays(addDays(d, -((new Date(`${d}T00:00:00Z`).getUTCDay() + 6) % 7)), 7);
    const made = await call("cat", "POST", "/v1/challenges", {
      id: "ch-gym-1", title: "Gym", emoji: "🏋️", mode: "goal", weeks: 6, startsOn: monday, tz: TZ,
      weeklyStake: "", finalStake: "", goal: 3, invite: ["angel"],
    });
    expect(made.status).toBe(200);
    expect((await call("angel", "POST", "/v1/challenges/answer", { id: "ch-gym-1", join: true, goal: 2, habit: "" })).status).toBe(200);

    // The friend request is in there too; these are the challenge's.
    const about = (items: any[]) => items.filter((a) => a.groupId === "challenge:ch-gym-1")
      .map((a) => [a.title, a.mine]).sort();
    const angel = await activity("angel");
    expect(about(angel)).toEqual([["🏆 Cat challenged you", false], ["🏆 You joined Gym", true]]);
    expect(angel.find((a) => a.mine).body).toMatch(/^Goal 2 days a week · starts /);
    expect(about(await activity("cat"))).toEqual([["🏆 Angel is in", false], ["🏆 You challenged Angel", true]]);
  });

  it("deleting my account takes my history and what I sent others", async () => {
    await recordActivity(env, ["cat"], { title: "To me", body: "x", groupId: "g" });
    await recordActivity(env, ["angel"], { title: "From Cat", body: "x", from: { id: "cat", name: "Cat" } });
    expect((await call("cat", "DELETE", "/v1/account", {})).status).toBe(200);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM activity").first<number>("n")).toBe(0);
  });
});

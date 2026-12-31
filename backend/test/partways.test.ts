// Blocking and unfriending (B1, B2, F2, F3): whatever the other person hosts leaves my
// app, they come off whatever I host, and a third friend's things stay. End to end
// against real SQL.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { nameTag } from "../src/plans";
import { makeD1 } from "./d1";

let env: Env;

async function account(id: string, name: string, created: string): Promise<void> {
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

async function befriend(a: string, b: string) {
  const code = (await call(b, "GET", "/v1/friends")).body.me.code;
  await call(a, "POST", "/v1/friends/add", { code });
  await call(b, "POST", "/v1/friends/accept", { id: a });
}

const event = (id: string) => ({
  kind: "event", id, groupId: id, updatedAt: "2026-12-11T10:00:00.000Z", deletedAt: null,
  data: { id, title: "Plan", timePrecision: "exact", startAt: "2027-01-12T23:00:00.000Z" },
});
const sync = async (who: string) =>
  (await call(who, "POST", "/v1/sync", { since: 0, items: [], events: [], records: [], shares: [] })).body.shares;
const group = async (who: string, id: string) => (await sync(who)).groups.find((g: any) => g.id === id);
const memberIds = async (who: string, id: string) => (await group(who, id)).members.map((m: any) => m.id).sort();

/** An event `host` shares, with everyone else saying yes. */
async function share(host: string, id: string, others: string[]) {
  await call(host, "POST", "/v1/shares", { kind: "event", id, rows: [event(id)], invite: others });
  for (const who of others) await call(who, "POST", "/v1/shares/answer", { groupId: id, answer: "yes" });
}

const days = [{ label: "Sat 19", value: "2027-01-16" }, { label: "Sun 20", value: "2027-01-17" }];
async function occasion(host: string, id: string, invite: string[]) {
  const made = await call(host, "POST", "/v1/plans", {
    id, title: "Posada", emoji: "🎄", mode: "once", advance: "manual",
    endsAt: new Date(Date.now() + 7 * 86_400_000).toISOString(), expected: 4, tz: "America/Chicago",
    questions: [{ kind: "day", text: "Which day?", options: days }], invite,
  });
  expect(made.status).toBe(200);
}
const plans = async (who: string) => (await call(who, "GET", "/v1/plans")).body;

async function challenge(host: string, id: string, others: string[]) {
  const at = new Date().toISOString();
  await env.DB.prepare(
    `INSERT INTO challenge (id, host_id, title, mode, weeks, starts_on, tz, state, created_at, updated_at)
     VALUES (?1, ?2, 'Gym', 'goal', 4, '2026-12-28', 'America/Chicago', 'on', ?3, ?3)`,
  ).bind(id, host, at).run();
  for (const who of [host, ...others]) {
    await env.DB.prepare("INSERT INTO challenge_member (challenge_id, account_id, status, updated_at) VALUES (?1, ?2, 'in', ?3)")
      .bind(id, who, at).run();
  }
}
const challenges = async (who: string) =>
  (await call(who, "GET", "/v1/challenges")).body.challenges.map((c: any) => c.id).sort();

beforeEach(async () => {
  env = { DB: makeD1(), CHALLENGES: "on" } as Env;
  vi.stubGlobal("fetch", async () => new Response(null, { status: 200 }));
  await account("cat", "Cat", "2026-01-01T00:00:00.000Z");
  await account("jenny", "Jenny", "2026-01-02T00:00:00.000Z");
  await account("angel", "Angel", "2026-01-03T00:00:00.000Z");
  await befriend("cat", "jenny");
  await befriend("cat", "angel");
  await befriend("angel", "jenny");
});

afterEach(() => vi.unstubAllGlobals());

for (const how of ["block", "remove"] as const) {
  describe(how === "block" ? "blocking" : "unfriending", () => {
    const part = () => call("cat", "POST", `/v1/friends/${how}`, { id: "jenny" });

    it("shared plans and lists: theirs leave my app, they come off mine, everyone else stays", async () => {
      await share("jenny", "hers", ["cat", "angel"]);
      await share("cat", "mine", ["jenny", "angel"]);
      await share("angel", "angels", ["cat", "jenny"]);

      const parted = (await part()).body;
      expect(parted.left).toEqual(["hers"]);
      expect(parted.removed).toEqual(["mine"]);

      // Hers is gone from my phone, as if it was cancelled.
      expect(await group("cat", "hers")).toMatchObject({ cancelled: true, members: [] });
      expect(await memberIds("jenny", "hers")).toEqual(["angel", "jenny"]);
      // Mine: Jenny is off it (gone from her phone), Angel stays.
      expect(await group("jenny", "mine")).toMatchObject({ cancelled: true });
      expect(await memberIds("cat", "mine")).toEqual(["angel", "cat"]);
      expect(await memberIds("angel", "mine")).toEqual(["angel", "cat"]);
      expect((await sync("jenny")).rows.some((r: any) => r.groupId === "mine")).toBe(false);
      // Jenny can't change mine anymore.
      expect((await call("jenny", "POST", "/v1/shares/answer", { groupId: "mine", answer: "yes" })).status).toBe(403);

      // Angel's: we both stay. After a block we don't see each other there.
      expect((await group("cat", "angels")).cancelled).toBe(false);
      expect(await memberIds("cat", "angels")).toEqual(how === "block" ? ["angel", "cat"] : ["angel", "cat", "jenny"]);
      expect(await memberIds("jenny", "angels")).toEqual(how === "block" ? ["angel", "jenny"] : ["angel", "cat", "jenny"]);
      expect(await memberIds("angel", "angels")).toEqual(["angel", "cat", "jenny"]);
    });

    it("occasions: hers leaves my app and calendar, she comes off mine", async () => {
      await occasion("jenny", "plan-hers", ["cat", "angel"]);
      await occasion("cat", "plan-mine", ["jenny", "angel"]);
      await call("jenny", "POST", "/v1/plans/vote", { id: "plan-mine", votes: { 0: [1] } });

      await part();
      const mine = await plans("cat");
      expect(mine.plans.map((p: any) => p.id)).toEqual(["plan-mine"]);
      expect(mine.gone).toEqual(["plan-hers"]);
      expect(mine.plans[0].people.map((p: any) => p.accountId).sort()).toEqual(["angel", "cat"]);
      expect(mine.plans[0].questions[0].options[1].voters).toEqual([]);
      const hers = await plans("jenny");
      expect(hers.plans.map((p: any) => p.id)).toEqual(["plan-hers"]);
      expect(hers.gone).toEqual(["plan-mine"]);
      expect((await plans("angel")).plans.map((p: any) => p.id).sort()).toEqual(["plan-hers", "plan-mine"]);
    });

    it("challenges: hers leaves my app, she comes off mine, and her reactions go", async () => {
      await challenge("jenny", "ch-hers", ["cat", "angel"]);
      await challenge("cat", "ch-mine", ["jenny", "angel"]);
      await env.DB.prepare(
        "INSERT INTO challenge_reaction (challenge_id, owner_id, day, from_id, emoji, created_at) VALUES ('ch-mine', 'cat', '2026-12-28', 'jenny', '🔥', ?1)",
      ).bind(new Date().toISOString()).run();

      await part();
      expect(await challenges("cat")).toEqual(["ch-mine"]);
      expect(await challenges("jenny")).toEqual(["ch-hers"]);
      expect(await challenges("angel")).toEqual(["ch-hers", "ch-mine"]);
      const view = (await call("cat", "GET", "/v1/challenges")).body.challenges[0];
      expect(view.people.map((p: any) => p.id).sort()).toEqual(["angel", "cat"]);
      expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM challenge_reaction").first("n")).toBe(0);
    });

    it("to-dos, nudges and the activity history between us go", async () => {
      expect((await call("jenny", "POST", "/v1/asks", { id: "ask-call-1", to: "cat", title: "Call me", startsAt: null, precision: "none" })).status).toBe(200);
      await env.DB.prepare("INSERT INTO activity (id, account_id, at, title, body, from_id) VALUES ('a1', 'cat', ?1, 'Jenny', 'hi', 'jenny')")
        .bind(new Date().toISOString()).run();
      await env.DB.prepare("INSERT INTO activity (id, account_id, at, title, body, from_id) VALUES ('a2', 'cat', ?1, 'Angel', 'hi', 'angel')")
        .bind(new Date().toISOString()).run();
      await part();
      expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM friend_ask").first("n")).toBe(0);
      expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM activity WHERE (account_id = 'cat' AND from_id = 'jenny') OR (account_id = 'jenny' AND from_id = 'cat')").first("n")).toBe(0);
      expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM activity WHERE id = 'a2'").first("n")).toBe(1);
    });
  });
}

describe("after parting ways", () => {
  it("unfriending lets us be friends again; blocking doesn't", async () => {
    await call("cat", "POST", "/v1/friends/remove", { id: "jenny" });
    expect((await call("cat", "GET", "/v1/friends")).body.friends.map((f: any) => f.id)).toEqual(["angel"]);
    await befriend("cat", "jenny");
    expect((await call("cat", "GET", "/v1/friends")).body.friends.map((f: any) => f.id).sort()).toEqual(["angel", "jenny"]);
    await call("cat", "POST", "/v1/friends/block", { id: "jenny" });
    const myCode = (await call("cat", "GET", "/v1/friends")).body.me.code;
    expect((await call("jenny", "POST", "/v1/friends/add", { code: myCode })).status).toBe(404);
  });

  it("someone else on my plan can't bring back a person I blocked", async () => {
    await share("cat", "mine", ["jenny", "angel"]);
    await call("cat", "POST", "/v1/friends/block", { id: "jenny" });
    await call("angel", "POST", "/v1/shares/invite", { groupId: "mine", friendId: "jenny" });
    expect((await group("jenny", "mine")).cancelled).toBe(true);
    expect(await memberIds("cat", "mine")).toEqual(["angel", "cat"]);
  });

  it("I can invite a friend back after we made up", async () => {
    await occasion("cat", "plan-mine", ["jenny"]);
    await call("cat", "POST", "/v1/friends/remove", { id: "jenny" });
    expect((await plans("jenny")).gone).toEqual(["plan-mine"]);
    await befriend("cat", "jenny");
    await call("cat", "POST", "/v1/plans/invite", { id: "plan-mine", friends: ["jenny"] });
    const back = await plans("jenny");
    expect(back.plans.map((p: any) => p.id)).toEqual(["plan-mine"]);
    expect(back.gone).toEqual([]);
  });
});

describe("same names on one occasion (O9)", () => {
  it("gets a faded tag only when two people share a first name", async () => {
    await account("cat2", "Cat Lopez", "2026-01-04T00:00:00.000Z");
    await befriend("cat", "cat2");
    await occasion("cat", "plan-mine", ["cat2", "angel"]);
    const people = (await plans("cat")).plans[0].people;
    expect(people.find((p: any) => p.accountId === "cat").tag).toBe(nameTag("cat"));
    expect(people.find((p: any) => p.accountId === "cat2").tag).toBe(nameTag("cat2"));
    expect(people.find((p: any) => p.accountId === "angel").tag).toBeUndefined();
    expect(nameTag("cat")).toMatch(/^#\d{4}$/);
    expect(nameTag("cat")).not.toBe(nameTag("cat2"));
  });
});

describe("see everything for 24 hours (F5)", () => {
  it("shares everything for a day, then goes back to what I picked", async () => {
    await call("cat", "POST", "/v1/free/share", { id: "jenny", level: "busy" });
    const now = Date.now();
    const result = await call("cat", "POST", "/v1/free/share", { id: "jenny", level: "all", hours: 24 });
    expect(result.status).toBe(200);
    expect(Date.parse(result.body.until) - now).toBeGreaterThan(23.9 * 3600_000);
    const friend = (await call("cat", "GET", "/v1/friends")).body.friends.find((f: any) => f.id === "jenny");
    expect(friend).toMatchObject({ myFreeLevel: "all", myFreeAlways: "busy" });
    expect(friend.myFreeUntil).toBe(result.body.until);
    expect((await call("cat", "POST", "/v1/free/share", { id: "jenny", level: "all", hours: 5 })).status).toBe(400);
    expect((await call("cat", "POST", "/v1/free/share", { id: "jenny", level: "none", hours: 24 })).status).toBe(400);
  });
});

// Habit challenges (docs/CHALLENGES.md): starting, joining, logging, photos, reactions,
// the Monday result and the end, against real SQL.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import {
  addDays, localDay, MAX_NUDGES, scoreFinal, scoreWeek, tickChallenges, weekOf, weeksDue, type Entry,
} from "../src/challenges";
import { makeD1 } from "./d1";

let env: Env;
let pushes: { to: string[]; title: string; body: string }[];
const TZ = "America/Chicago";

const push = async (_env: unknown, to: string[], message: { title: string; body: string }) => {
  pushes.push({ to, title: message.title, body: message.body });
};

async function account(id: string, name: string, created = new Date(Date.now() - 1000 * Number(id.length)).toISOString()) {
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

const today = () => localDay(new Date(), TZ);
const thisMonday = () => {
  const d = today();
  return addDays(d, -((new Date(`${d}T00:00:00Z`).getUTCDay() + 6) % 7));
};

const gym = (overrides: Record<string, unknown> = {}) => ({
  id: "ch-gym-1", title: "Gym", emoji: "🏋️", mode: "goal", weeks: 6, startsOn: thisMonday(), tz: TZ,
  weeklyStake: "Loser buys coffee", finalStake: "Dinner at Marlowe's", goal: 3, invite: ["angel"], ...overrides,
});

const mine = async (who: string, id = "ch-gym-1") =>
  (await call(who, "GET", "/v1/challenges")).body.challenges.find((c: any) => c.id === id);

beforeEach(async () => {
  env = { DB: makeD1(), CHALLENGES: "on" } as Env;
  pushes = [];
  // Pushes go nowhere in tests unless APNs is set; the cron tests pass their own sender.
  vi.stubGlobal("fetch", async () => new Response(null, { status: 200 }));
  await account("cat", "Cat", "2026-01-01T00:00:00.000Z");
  await account("angel", "Angel", "2026-01-02T00:00:00.000Z");
  await account("maya", "Maya", "2026-01-03T00:00:00.000Z");
  await account("leo", "Leo", "2026-01-04T00:00:00.000Z");
  await befriend("cat", "angel");
  await befriend("cat", "maya");
});

afterEach(() => vi.unstubAllGlobals());

describe("scoring a week", () => {
  const e = (id: string, done: number, goal = 3, paused = false): Entry => ({ id, goal, done, paused });

  it("own goal: closest to their goal wins, and everyone who hits it wins", () => {
    expect(scoreWeek("goal", [e("cat", 2), e("angel", 3)])).toEqual({ winners: ["angel"], losers: ["cat"], team: false });
    expect(scoreWeek("goal", [e("cat", 3), e("angel", 5, 5)])).toEqual({ winners: ["cat", "angel"], losers: [], team: false });
    // Different goals: 2 of 2 beats 3 of 5.
    expect(scoreWeek("goal", [e("cat", 2, 2), e("angel", 3, 5)]).winners).toEqual(["cat"]);
    // Going over doesn't beat hitting it.
    expect(scoreWeek("goal", [e("cat", 6), e("angel", 3)]).losers).toEqual([]);
  });

  it("most days: raw count, ties are ties", () => {
    expect(scoreWeek("most", [e("cat", 4, 2), e("angel", 3, 5)]).winners).toEqual(["cat"]);
    expect(scoreWeek("most", [e("cat", 2), e("angel", 2)])).toEqual({ winners: ["cat", "angel"], losers: [], team: false });
  });

  it("hit it or owe: everyone who missed owes", () => {
    expect(scoreWeek("owe", [e("cat", 1), e("angel", 1), e("maya", 3)]))
      .toEqual({ winners: ["maya"], losers: ["cat", "angel"], team: false });
  });

  it("team: counts only when everyone hits it, and nobody loses", () => {
    expect(scoreWeek("team", [e("cat", 3), e("angel", 3)])).toEqual({ winners: ["cat", "angel"], losers: [], team: true });
    expect(scoreWeek("team", [e("cat", 3), e("angel", 1)])).toEqual({ winners: [], losers: [], team: false });
  });

  it("a paused week doesn't count for or against", () => {
    expect(scoreWeek("goal", [e("cat", 0, 3, true), e("angel", 1)])).toEqual({ winners: ["angel"], losers: [], team: false });
    expect(scoreWeek("team", [e("cat", 0, 3, true), e("angel", 3)]).team).toBe(true);
  });

  it("the end: most outright weeks; a tie owes nothing", () => {
    const weeks = [
      { winners: ["cat", "angel"], losers: [], team: false },
      { winners: ["cat"], losers: ["angel"], team: false },
      { winners: ["angel"], losers: ["cat"], team: false },
      { winners: ["cat"], losers: ["angel"], team: false },
    ];
    expect(scoreFinal("goal", ["cat", "angel"], weeks, 0)).toEqual({ winners: ["cat"], losers: ["angel"], team: false });
    expect(scoreFinal("goal", ["cat", "angel"], weeks.slice(0, 3), 0).losers).toEqual([]);
    expect(scoreFinal("owe", ["cat", "angel"], weeks, 0).losers).toEqual(["angel"]);
    expect(scoreFinal("team", ["cat", "angel"], [{ winners: [], losers: [], team: true }], 1).team).toBe(true);
    expect(scoreFinal("team", ["cat", "angel"], [{ winners: [], losers: [], team: true }], 2).team).toBe(false);
  });

  it("weeks run Monday to Sunday, with the result Monday 9 AM", () => {
    const c = { starts_on: "2026-12-28", weeks: 2, tz: TZ };
    expect(weekOf(c, "2026-12-28")).toBe(0);
    expect(weekOf(c, "2027-01-03")).toBe(0);
    expect(weekOf(c, "2027-01-04")).toBe(1);
    expect(weekOf(c, "2027-01-11")).toBeNull();
    expect(weeksDue(c, new Date("2027-01-04T14:59:00Z"))).toBe(0); // 8:59 AM in Chicago
    expect(weeksDue(c, new Date("2027-01-04T15:00:00Z"))).toBe(1);
    expect(weeksDue(c, new Date("2027-01-11T15:00:00Z"))).toBe(2);
  });
});

describe("starting and joining", () => {
  it("is hidden unless it's switched on, except for the owner", async () => {
    env.CHALLENGES = undefined;
    expect((await call("angel", "GET", "/v1/challenges")).body).toEqual({ on: false, challenges: [] });
    expect((await call("angel", "POST", "/v1/challenges", gym({ invite: ["cat"] }))).status).toBe(404);
    expect((await call("cat", "GET", "/v1/challenges")).body.on).toBe(true); // the owner can try it
    expect((await call("cat", "POST", "/v1/challenges", gym())).status).toBe(200);
    // A friend the owner invited sees it too, so they can join; others still see nothing.
    expect((await call("angel", "GET", "/v1/challenges")).body.on).toBe(true);
    expect((await call("angel", "POST", "/v1/challenges/answer", { id: "ch-gym-1", join: true, goal: 3 })).status).toBe(200);
    expect((await call("maya", "GET", "/v1/challenges")).body).toEqual({ on: false, challenges: [] });
    // Cancelled: hidden again.
    await call("cat", "POST", "/v1/challenges/cancel", { id: "ch-gym-1" });
    expect((await call("angel", "GET", "/v1/challenges")).body.on).toBe(false);
  });

  it("needs Plus to host, and joining is free", async () => {
    env.LAUNCH_DATE = "2026-01-01"; // after launch, with no subscription: Free
    expect((await call("angel", "POST", "/v1/challenges", gym({ id: "ch-2", invite: ["cat"] }))).status).toBe(402);
    expect((await call("cat", "POST", "/v1/challenges", gym())).status).toBe(200); // the owner has everything
    expect((await call("angel", "POST", "/v1/challenges/answer", { id: "ch-gym-1", join: true, goal: 4 })).status).toBe(200);
  });

  it("invites only friends, and tells them", async () => {
    const made = await call("cat", "POST", "/v1/challenges", gym({ invite: ["angel", "leo"] }));
    expect(made.status).toBe(200);
    expect(made.body.challenge.people.map((p: any) => [p.name, p.status])).toEqual([["Cat", "in"], ["Angel", "invited"]]);
    expect(await mine("leo")).toBeUndefined();
    expect((await mine("angel")).people.length).toBe(2);
  });

  it("checks what it's given", async () => {
    expect((await call("cat", "POST", "/v1/challenges", gym({ mode: "bet" }))).status).toBe(400);
    expect((await call("cat", "POST", "/v1/challenges", gym({ weeks: 13 }))).status).toBe(400);
    expect((await call("cat", "POST", "/v1/challenges", gym({ startsOn: addDays(thisMonday(), 1) }))).status).toBe(400);
    expect((await call("cat", "POST", "/v1/challenges", gym({ startsOn: addDays(thisMonday(), -7) }))).status).toBe(400);
    // Up to 26 weeks ahead, not more.
    expect((await call("cat", "POST", "/v1/challenges", gym({ startsOn: addDays(thisMonday(), 7 * 27) }))).status).toBe(400);
    expect((await call("cat", "POST", "/v1/challenges", gym({ id: "ch-later", startsOn: addDays(thisMonday(), 7 * 26) }))).status).toBe(200);
    expect((await call("cat", "POST", "/v1/challenges", gym({ goal: 8 }))).status).toBe(400);
  });

  it("lets someone join with their own goal and habit, or decline quietly", async () => {
    await call("cat", "POST", "/v1/challenges", gym({ invite: ["angel", "maya"] }));
    const joined = await call("angel", "POST", "/v1/challenges/answer", { id: "ch-gym-1", join: true, goal: 2, habit: "Run" });
    expect(joined.body.challenge.people.find((p: any) => p.id === "angel")).toMatchObject({ status: "in", goal: 2, habit: "Run" });
    await call("maya", "POST", "/v1/challenges/answer", { id: "ch-gym-1", join: false });
    expect(await mine("maya")).toBeUndefined();
    expect((await mine("cat")).people.map((p: any) => p.name)).toEqual(["Cat", "Angel"]);
  });

  it("caps running challenges per host", async () => {
    for (const n of [1, 2, 3]) expect((await call("cat", "POST", "/v1/challenges", gym({ id: `ch-${n}` }))).status).toBe(200);
    expect((await call("cat", "POST", "/v1/challenges", gym({ id: "ch-4" }))).status).toBe(429);
  });
});

describe("logging, photos and reactions", () => {
  beforeEach(async () => {
    await call("cat", "POST", "/v1/challenges", gym());
    await call("angel", "POST", "/v1/challenges/answer", { id: "ch-gym-1", join: true });
  });

  it("logs today and takes it back, never the future", async () => {
    const logged = await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: true, tags: ["Leg day"] });
    expect(logged.body.challenge.checks).toEqual([{ who: "cat", day: today(), tags: ["Leg day"], photoId: null, reactions: [] }]);
    expect((await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: addDays(today(), 2), done: true })).status).toBe(409);
    await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: false });
    expect((await mine("cat")).checks).toEqual([]);
  });

  it("keeps tags when the day is logged again without them, and changes them when sent", async () => {
    await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: true, tags: ["Leg day"] });
    await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: true });
    expect((await mine("cat")).checks[0].tags).toEqual(["Leg day"]);
    await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: true, tags: ["PR!", "With Angel"] });
    expect((await mine("cat")).checks[0].tags).toEqual(["PR!", "With Angel"]);
    await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: true, tags: [] });
    expect((await mine("cat")).checks[0].tags).toEqual([]);
  });

  it("only people in it can log", async () => {
    expect((await call("maya", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: true })).status).toBe(404);
  });

  it("stores proof for a logged day, shows it to people in it, and takes reactions", async () => {
    await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: true });
    expect((await call("cat", "POST", "/v1/challenges/photo", { id: "ch-gym-1", day: today(), jpeg: "notajpeg" })).status).toBe(400);
    const up = await call("cat", "POST", "/v1/challenges/photo", { id: "ch-gym-1", day: today(), jpeg: "/9j/AAAA" });
    expect(up.status).toBe(200);
    const check = (await mine("angel")).checks[0];
    expect(check.photoId).toBe(up.body.photoId);
    expect((await call("angel", "POST", "/v1/challenges/photos", { id: "ch-gym-1", photoId: check.photoId })).body.jpeg).toBe("/9j/AAAA");
    expect((await call("maya", "POST", "/v1/challenges/photos", { id: "ch-gym-1", photoId: check.photoId })).status).toBe(404);

    expect((await call("angel", "POST", "/v1/challenges/react", { id: "ch-gym-1", owner: "cat", day: today(), emoji: "🤑" })).status).toBe(400);
    const reacted = await call("angel", "POST", "/v1/challenges/react", { id: "ch-gym-1", owner: "cat", day: today(), emoji: "🔥" });
    expect(reacted.body.challenge.checks[0].reactions).toEqual([{ from: "angel", emoji: "🔥" }]);
    expect((await call("cat", "POST", "/v1/challenges/react", { id: "ch-gym-1", owner: "cat", day: today(), emoji: "🔥" })).status).toBe(404);
  });

  it("never loses a photo to an undo: logging the day again brings it back", async () => {
    await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: true });
    const up = await call("cat", "POST", "/v1/challenges/photo", { id: "ch-gym-1", day: today(), jpeg: "/9j/AAAA" });
    await call("angel", "POST", "/v1/challenges/react", { id: "ch-gym-1", owner: "cat", day: today(), emoji: "🔥" });
    await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: false });
    expect((await mine("angel")).checks).toEqual([]);
    expect((await call("angel", "POST", "/v1/challenges/photos", { id: "ch-gym-1", photoId: up.body.photoId })).status).toBe(200);
    await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: true });
    const back = (await mine("angel")).checks[0];
    expect(back.photoId).toBe(up.body.photoId);
    expect(back.reactions).toEqual([{ from: "angel", emoji: "🔥" }]);
    // A new photo replaces it for good.
    const next = await call("cat", "POST", "/v1/challenges/photo", { id: "ch-gym-1", day: today(), jpeg: "/9j/BBBB" });
    expect((await call("angel", "POST", "/v1/challenges/photos", { id: "ch-gym-1", photoId: up.body.photoId })).status).toBe(404);
    expect((await mine("cat")).checks[0].photoId).toBe(next.body.photoId);
  });

  it("nudges up to 3 times a week", async () => {
    for (let n = 0; n < MAX_NUDGES; n++) {
      expect((await call("cat", "POST", "/v1/challenges/nudge", { id: "ch-gym-1", to: "angel" })).status).toBe(200);
    }
    expect((await call("cat", "POST", "/v1/challenges/nudge", { id: "ch-gym-1", to: "angel" })).status).toBe(429);
    expect((await call("cat", "POST", "/v1/challenges/nudge", { id: "ch-gym-1", to: "maya" })).status).toBe(404);
  });

  it("lets each person pause one week", async () => {
    const paused = await call("angel", "POST", "/v1/challenges/pause", { id: "ch-gym-1", week: 2, on: true });
    expect(paused.body.challenge.people.find((p: any) => p.id === "angel").pausedWeek).toBe(2);
    // Moving it to another week that hasn't happened is fine.
    expect((await call("angel", "POST", "/v1/challenges/pause", { id: "ch-gym-1", week: 3, on: true })).status).toBe(200);
  });

  it("deleting an account takes its check-ins and what it hosted", async () => {
    await call("cat", "POST", "/v1/challenges/log", { id: "ch-gym-1", day: today(), done: true });
    await call("cat", "DELETE", "/v1/account");
    expect(await mine("angel")).toBeUndefined();
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM challenge_check").first("n")).toBe(0);
  });
});

describe("the Monday result and the end", () => {
  // A 2-week challenge starting Mon Dec 28 2026, made straight in the database.
  async function seed(mode = "goal", members: [string, number][] = [["cat", 3], ["angel", 3]]) {
    const at = "2026-12-27T00:00:00.000Z";
    await env.DB.prepare(
      `INSERT INTO challenge (id, host_id, title, emoji, mode, weeks, starts_on, tz, weekly_stake, final_stake, team_weeks, photos, state, created_at, updated_at)
       VALUES ('ch', 'cat', 'Gym', '🏋️', ?1, 2, '2026-12-28', ?2, 'Loser buys coffee', 'Dinner', 1, 1, 'on', ?3, ?3)`,
    ).bind(mode, TZ, at).run();
    for (const [id, goal] of members) {
      await env.DB.prepare("INSERT INTO challenge_member (challenge_id, account_id, status, goal, updated_at) VALUES ('ch', ?1, 'in', ?2, ?3)")
        .bind(id, goal, at).run();
    }
  }
  const check = (who: string, day: string) =>
    env.DB.prepare("INSERT INTO challenge_check (challenge_id, account_id, day, created_at) VALUES ('ch', ?1, ?2, 'x')").bind(who, day).run();
  const mondayAt9 = new Date("2027-01-04T15:00:00Z");

  it("tells everyone how the week went on Monday at 9, kindly", async () => {
    await seed();
    for (const d of ["2026-12-28", "2026-12-30", "2027-01-03"]) await check("angel", d);
    await check("cat", "2026-12-29");
    await tickChallenges(env, new Date("2027-01-04T14:00:00Z"), push);
    expect(pushes).toEqual([]);
    await tickChallenges(env, mondayAt9, push);
    expect(pushes).toEqual([
      { to: ["cat"], title: "Angel took week 1", body: "You went 1 time. Loser buys coffee, that's you. New week's on." },
      { to: ["angel"], title: "You took week 1 🏆", body: "Cat: loser buys coffee." },
    ]);
    // Only once.
    await tickChallenges(env, new Date("2027-01-04T15:01:00Z"), push);
    expect(pushes.length).toBe(2);
    const result = await env.DB.prepare("SELECT winners, losers FROM challenge_result WHERE challenge_id = 'ch' AND week = 0").first();
    expect(result).toEqual({ winners: '["angel"]', losers: '["cat"]' });
  });

  it("lets a Sunday night check-in count until Monday 9 AM, then closes the week", async () => {
    await seed();
    // The phone logs Sunday at 11 PM, and again Monday at 8 AM for Sunday.
    vi.useFakeTimers({ toFake: ["Date"] });
    try {
      vi.setSystemTime(new Date("2027-01-04T14:00:00Z"));
      expect((await call("cat", "POST", "/v1/challenges/log", { id: "ch", day: "2027-01-03", done: true })).status).toBe(200);
      vi.setSystemTime(new Date("2027-01-04T15:30:00Z"));
      expect((await call("cat", "POST", "/v1/challenges/log", { id: "ch", day: "2027-01-02", done: true })).status).toBe(409);
    } finally {
      vi.useRealTimers();
    }
  });

  it("settles a stake I owed", async () => {
    await seed();
    await check("angel", "2026-12-28");
    await tickChallenges(env, mondayAt9, push);
    expect((await call("angel", "POST", "/v1/challenges/settle", { id: "ch", week: 0 })).status).toBe(409);
    const settled = await call("cat", "POST", "/v1/challenges/settle", { id: "ch", week: 0 });
    expect(settled.body.challenge.results[0].settled).toEqual(["cat"]);
  });

  it("ends after the last week with the big one, and the host keeps up to 6 photos", async () => {
    await seed();
    for (const d of ["2026-12-28", "2026-12-29", "2026-12-30", "2027-01-04", "2027-01-05", "2027-01-06"]) await check("cat", d);
    await check("angel", "2027-01-04");
    await env.DB.prepare("INSERT INTO challenge_photo (id, challenge_id, account_id, day, data, created_at) VALUES ('p1', 'ch', 'angel', '2027-01-04', '/9j/A', 'x'), ('p2', 'ch', 'cat', '2027-01-04', '/9j/B', 'x')").run();
    await env.DB.prepare("UPDATE challenge_check SET photo_id = 'p1' WHERE account_id = 'angel' AND day = '2027-01-04'").run();
    await env.DB.prepare("UPDATE challenge_check SET photo_id = 'p2' WHERE account_id = 'cat' AND day = '2027-01-04'").run();
    const end = new Date("2027-01-11T15:00:00Z");
    await tickChallenges(env, end, push);
    expect(pushes.slice(-2)).toEqual([
      { to: ["cat"], title: "You won Gym 🏆", body: "Angel owes you: dinner." },
      { to: ["angel"], title: "Gym is done", body: "Dinner, that's on you. Look how far you came. Rematch?" },
    ]);
    const row = await env.DB.prepare("SELECT state, ended_at FROM challenge WHERE id = 'ch'").first<{ state: string; ended_at: string }>();
    expect(row!.state).toBe("done");
    await env.DB.prepare("UPDATE challenge SET ended_at = ?1 WHERE id = 'ch'").bind(new Date().toISOString()).run();

    expect((await call("angel", "POST", "/v1/challenges/keep", { id: "ch", photos: ["p1"] })).status).toBe(404);
    expect((await call("cat", "POST", "/v1/challenges/keep", { id: "ch", photos: ["1", "2", "3", "4", "5", "6", "7"] })).status).toBe(400);
    const kept = await call("cat", "POST", "/v1/challenges/keep", { id: "ch", photos: ["p1"] });
    expect(kept.body.challenge.keptPhotos).toEqual(["p1"]);

    // 14 days later the rest are gone, the kept one stays.
    await env.DB.prepare("UPDATE challenge SET ended_at = '2027-01-11T15:00:00.000Z' WHERE id = 'ch'").run();
    await tickChallenges(env, new Date("2027-01-26T00:00:00Z"), push);
    const left = await env.DB.prepare("SELECT id FROM challenge_photo").all<{ id: string }>();
    expect(left.results.map((r) => r.id)).toEqual(["p1"]);
  });

  it("goes away quietly if nobody joined by the end of week 1", async () => {
    await seed("goal", [["cat", 3]]);
    await tickChallenges(env, mondayAt9, push);
    expect(pushes).toEqual([{ to: ["cat"], title: "Gym: nobody joined", body: "The challenge is off. Try again any time." }]);
    expect(await env.DB.prepare("SELECT state FROM challenge WHERE id = 'ch'").first("state")).toBe("cancelled");
  });

  it("B3: the host can hand it over instead of ending it; B4: one left after week 1 ends it early", async () => {
    await seed("goal", [["cat", 3], ["angel", 3], ["maya", 3]]);
    await check("angel", "2026-12-28");
    await tickChallenges(env, mondayAt9, push);
    // Only to someone still in it.
    expect((await call("cat", "POST", "/v1/challenges/leave", { id: "ch", handTo: "leo" })).status).toBe(400);
    expect((await call("cat", "POST", "/v1/challenges/leave", { id: "ch", handTo: "angel" })).status).toBe(200);
    let row = await env.DB.prepare("SELECT host_id, state FROM challenge WHERE id = 'ch'").first<{ host_id: string; state: string }>();
    expect(row).toEqual({ host_id: "angel", state: "on" });
    expect((await mine("angel", "ch")).people.map((p: any) => p.id)).toEqual(["angel", "maya"]);
    // Maya leaves too: Angel is alone, so it ends now with a final result, nothing deleted.
    expect((await call("maya", "POST", "/v1/challenges/leave", { id: "ch" })).status).toBe(200);
    row = await env.DB.prepare("SELECT host_id, state FROM challenge WHERE id = 'ch'").first<{ host_id: string; state: string }>();
    expect(row!.state).toBe("done");
    const view = await mine("angel", "ch");
    expect(view.endedEarly).toBe(true);
    expect(view.results.find((r: any) => r.final).winners).toEqual(["angel"]);
    expect(view.checks.length).toBe(1);
  });

  it("B4: someone taken off mid-way ends it early at the next Monday", async () => {
    await seed();
    await tickChallenges(env, mondayAt9, push);
    await env.DB.prepare("UPDATE challenge_member SET status = 'left' WHERE account_id = 'angel'").run();
    pushes = [];
    await tickChallenges(env, new Date("2027-01-11T15:00:00Z"), push);
    expect(pushes).toEqual([{ to: ["cat"], title: "Gym ended early",
      body: "Everyone else left, so it's over after week 1 of 2. You showed up 0 times. Look how far you came." }]);
    expect(await env.DB.prepare("SELECT state FROM challenge WHERE id = 'ch'").first("state")).toBe("done");
  });

  it("the host leaving without handing it over still ends it for everyone", async () => {
    await seed();
    expect((await call("cat", "POST", "/v1/challenges/leave", { id: "ch" })).status).toBe(200);
    expect(await env.DB.prepare("SELECT state FROM challenge WHERE id = 'ch'").first("state")).toBe("cancelled");
  });

  it("team mode celebrates together", async () => {
    await seed("team");
    for (const d of ["2026-12-28", "2026-12-29", "2026-12-30"]) { await check("cat", d); await check("angel", d); }
    await tickChallenges(env, mondayAt9, push);
    expect(pushes.map((p) => p.title)).toEqual(["Gym: the team made week 1 🙌", "Gym: the team made week 1 🙌"]);
  });
});

describe("badges friends see", () => {
  it("are off until I pick some, take at most 2 known ones, and clear with none", async () => {
    expect((await call("angel", "GET", "/v1/friends")).body.friends[0].badges).toBeUndefined();
    expect((await call("cat", "POST", "/v1/badges", { badges: ["gymRat", "challenger"] })).body).toEqual({ ok: true });
    expect((await call("angel", "GET", "/v1/friends")).body.friends[0].badges).toEqual(["gymRat", "challenger"]);
    expect((await call("cat", "POST", "/v1/badges", { badges: ["gymRat", "challenger", "comeback"] })).status).toBe(400);
    expect((await call("cat", "POST", "/v1/badges", { badges: ["<b>"] })).status).toBe(400);
    expect((await call("cat", "POST", "/v1/badges", {})).status).toBe(400);
    expect((await call("cat", "POST", "/v1/badges", { badges: [] })).body).toEqual({ ok: true });
    expect((await call("angel", "GET", "/v1/friends")).body.friends[0].badges).toBeUndefined();
  });
});

// Shared plans (section 34): rounds, votes, guests by the link, RSVP and the notifications, against real SQL.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { CODE_TRIES_PER_HOUR, leader, MAX_NUDGES, parsePlan, tickPlans } from "../src/plans";
import { makeD1 } from "./d1";

let env: Env;
let pushes: { token: string; body: any }[];

const HOUR = 3_600_000;
const DAY = 24 * HOUR;

async function pem(): Promise<string> {
  const pair = (await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign"])) as CryptoKeyPair;
  const der = new Uint8Array((await crypto.subtle.exportKey("pkcs8", pair.privateKey)) as ArrayBuffer);
  let binary = "";
  for (const byte of der) binary += String.fromCharCode(byte);
  return `-----BEGIN PRIVATE KEY-----\n${btoa(binary)}\n-----END PRIVATE KEY-----`;
}

const tokenOf = (id: string) => id.padEnd(64, "0").replace(/[^0-9a-f]/g, "a");
const pushedTo = (id: string) => pushes.filter((p) => p.token === tokenOf(id)).map((p) => p.body.aps.alert);
const lastTo = (id: string) => pushes.filter((p) => p.token === tokenOf(id)).at(-1)?.body;

async function account(id: string, name: string) {
  await env.DB.prepare("INSERT INTO account (id, apple_sub, created_at, name) VALUES (?1, ?2, ?3, ?4)")
    .bind(id, `sub-${id}`, new Date().toISOString(), name).run();
  await env.DB.prepare("INSERT INTO account_session (token_hash, account_id, created_at) VALUES (?1, ?2, ?3)")
    .bind(await sha256Hex(`token-${id}`), id, new Date().toISOString()).run();
  await call(id, "POST", "/v1/push/token", { token: tokenOf(id), sandbox: false });
}

async function call(who: string | null, method: string, path: string, body?: unknown, headers: Record<string, string> = {}) {
  const response = await worker.fetch(new Request(`https://wait.test${path}`, {
    method,
    headers: { ...(who ? { Authorization: `Bearer token-${who}` } : {}), "content-type": "application/json", ...headers },
    body: body === undefined ? undefined : JSON.stringify(body),
  }), env);
  return { status: response.status, body: (await response.json()) as any };
}

async function befriend(a: string, b: string) {
  const code = (await call(b, "GET", "/v1/friends")).body.me.code;
  await call(a, "POST", "/v1/friends/add", { code });
  await call(b, "POST", "/v1/friends/accept", { id: a });
}

const days = ["Sat 19", "Sun 20", "Mon 21", "Tue 22"].map((label, i) => ({ label, value: `2026-12-${19 + i}` }));
const times = ["10 AM", "11 AM", "12 PM"].map((label, i) => ({ label, value: `${10 + i}:00` }));

const posada = (overrides: Record<string, unknown> = {}) => ({
  id: "plan-posada-1", title: "Posada", emoji: "🎄", mode: "rounds", advance: "auto",
  endsAt: new Date(Date.now() + 8 * DAY).toISOString(), expected: 4, tz: "America/Chicago",
  questions: [{ kind: "day", text: "Which day?", options: days }, { kind: "time", text: "What time?", options: times }],
  area: "East Austin", address: "123 Main St", invite: ["angel", "maya"], ...overrides,
});

const plan = async (who: string, id = "plan-posada-1") =>
  (await call(who, "GET", "/v1/plans")).body.plans.find((p: any) => p.id === id);

beforeEach(async () => {
  env = { DB: makeD1(), APNS_KEY: await pem(), APNS_KEY_ID: "KEY1234567", APNS_TEAM_ID: "TEAM123456" } as Env;
  pushes = [];
  vi.stubGlobal("fetch", async (url: string, init: RequestInit) => {
    pushes.push({ token: new URL(url).pathname.split("/").pop()!, body: JSON.parse(String(init.body)) });
    return new Response(null, { status: 200 });
  });
  for (const [id, name] of [["cat", "Cat"], ["angel", "Angel"], ["maya", "Maya"], ["leo", "Leo"]]) await account(id, name);
  await befriend("cat", "angel");
  await befriend("cat", "maya");
  pushes = [];
});

afterEach(() => vi.unstubAllGlobals());

describe("making a plan", () => {
  it("checks what it's given", () => {
    expect(parsePlan(posada())).not.toBeNull();
    expect(parsePlan(posada({ title: " " }))).toBeNull();
    expect(parsePlan(posada({ questions: [{ kind: "day", text: "Which day?", options: [days[0]] }] }))).toBeNull();
    expect(parsePlan(posada({ endsAt: new Date(Date.now() + 70 * DAY).toISOString() }))).toBeNull();
    expect(parsePlan(posada({ mode: "rsvp", questions: [] }))).toBeNull(); // RSVP-only needs its day
    expect(parsePlan(posada({ mode: "rsvp", questions: [], fixed: { day: days[1] } }))?.questions).toEqual([]);
  });

  it("invites only my friends, and tells them it started", async () => {
    const made = await call("cat", "POST", "/v1/plans", posada({ invite: ["angel", "maya", "leo"] }));
    expect(made.status).toBe(200);
    expect(made.body.plan.people.map((p: any) => p.name)).toEqual(["Cat", "Angel", "Maya"]);
    expect(made.body.plan.link).toBeNull(); // off unless turned on
    expect(pushedTo("angel")).toEqual([{ title: "🗳 Cat started a poll: Posada 🎄", body: expect.stringMatching(/^📅 Which day\? Vote by \w{3}\.$/) }]);
    expect(lastTo("angel")).toMatchObject({ planId: "plan-posada-1", from: { id: "cat", name: "Cat" } });
    expect(pushedTo("leo")).toEqual([]);
    expect(await plan("leo")).toBeUndefined();
    // A retry is the same plan; someone else can't take the id.
    expect((await call("cat", "POST", "/v1/plans", posada())).status).toBe(200);
    expect((await call("angel", "POST", "/v1/plans", posada())).status).toBe(400);
  });

  it("splits the poll's time between the rounds (automatic)", async () => {
    const made = (await call("cat", "POST", "/v1/plans", posada())).body.plan;
    const length = Date.parse(made.roundEndsAt) - Date.parse(made.roundStartedAt);
    expect(Math.round(length / DAY)).toBe(4);
    const manual = (await call("cat", "POST", "/v1/plans", posada({ id: "plan-manual-1", advance: "manual" }))).body.plan;
    expect(manual.roundEndsAt).toBeNull();
  });
});

describe("voting in rounds", () => {
  beforeEach(async () => {
    await call("cat", "POST", "/v1/plans", posada());
    pushes = [];
  });

  it("everyone sees who voted for what; only open questions take votes", async () => {
    expect((await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 1: [0] } })).status).toBe(400);
    expect((await call("leo", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [0] } })).status).toBe(404);
    const voted = await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1, 2] } });
    expect(voted.body.plan.questions[0].options[1].voters).toEqual(["a:angel"]);
    expect(voted.body.plan.me.votes).toEqual({ 0: [1, 2] });
    expect((await plan("maya")).questions[0].options[2].voters).toEqual(["a:angel"]);
    expect((await plan("maya")).address).toBe("123 Main St"); // friends of the host see it
  });

  it("a clear win moves on by itself once everyone on wait. voted", async () => {
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    await call("maya", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1, 2] } });
    const p = await plan("cat");
    expect(p.questions[0].winner).toBe(1);
    expect(p.round).toBe(1);
    expect(pushedTo("angel").at(-1)).toEqual({ title: "🗳 Posada · round 2 is in!", body: expect.stringMatching(/^⏰ What time\? Vote by \w{3}\.$/) });
    expect(pushedTo("cat").at(-1)).toEqual({ title: "✅ Posada · Sun 20 won", body: expect.stringContaining("Round 2 started: ⏰ What time?") });
  });

  it("a tie, or too few votes, waits for the host", async () => {
    expect(leader([2, 2, 0], 4)).toEqual({ top: 0, clear: false });
    expect(leader([1, 0], 4)).toEqual({ top: 0, clear: false });
    expect(leader([2, 1], 4)).toEqual({ top: 0, clear: true });
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [0] } });
    await call("maya", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    expect((await plan("cat")).state).toBe("stuck");
    expect(pushedTo("cat").at(-1)).toEqual({ title: "🤔 Posada · no clear winner", body: "Sat 19 has 1 of ~4. Pick what's next." });
    // Poll the top 3: a re-vote, the old votes cleared.
    const again = await call("cat", "POST", "/v1/plans/decide", { id: "plan-posada-1", how: "top3" });
    expect(again.body.plan.state).toBe("voting");
    expect(again.body.plan.questions[0].options.map((o: any) => o.label)).toEqual(["Sat 19", "Sun 20", "Mon 21"]);
    expect(again.body.plan.questions[0].options[0].voters).toEqual([]);
    expect(pushedTo("angel").at(-1)).toEqual({ title: "🔁 Posada · quick re-vote", body: "📅 Pick from the top 3." });
    // Only the host decides.
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [0] } });
    await call("maya", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    expect((await call("angel", "POST", "/v1/plans/decide", { id: "plan-posada-1", how: "pick", option: 2 })).status).toBe(404);
    const picked = await call("cat", "POST", "/v1/plans/decide", { id: "plan-posada-1", how: "pick", option: 2 });
    expect(picked.body.plan.questions[0].winner).toBe(2);
    expect(picked.body.plan.round).toBe(1);
  });

  it("decided: RSVPs start from the votes, and only the host hears answers", async () => {
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    await call("maya", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 1: [1] } });
    await call("maya", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 1: [0, 1] } });
    let p = await plan("angel");
    expect(p.state).toBe("decided");
    expect(p.final).toMatchObject({ day: { label: "Sun 20" }, time: { label: "11 AM" } });
    expect(pushedTo("angel").at(-1)).toEqual({ title: "🎉 Posada is happening!", body: "Sun 20 · 11 AM · RSVP now" });
    expect(p.people.map((x: any) => [x.name, x.rsvp])).toEqual([["Cat", null], ["Angel", "yes"], ["Maya", "yes"]]);
    pushes = [];
    await call("maya", "POST", "/v1/plans/rsvp", { id: "plan-posada-1", rsvp: "no" });
    expect(pushedTo("cat")).toEqual([{ title: "❌ Maya can't make Posada", body: "1 going · 0 maybe" }]);
    expect(pushedTo("angel")).toEqual([]);
    // The host changes the time: everyone who might come hears.
    pushes = [];
    await call("cat", "POST", "/v1/plans/edit", { id: "plan-posada-1", winners: { 1: 2 } });
    expect(pushedTo("angel")).toEqual([{ title: "Cat", body: "changed Posada: Sun 20 11 AM → Sun 20 12 PM. Still going?" }]);
    expect(pushedTo("maya")).toEqual([{ title: "Cat", body: "changed Posada: Sun 20 11 AM → Sun 20 12 PM. Can you make it?" }]);
    p = await plan("angel");
    expect(p.final.time.label).toBe("12 PM");
    // 58.3, O8: asked again, but the Yes stays until they say otherwise.
    expect(p.me).toMatchObject({ rsvp: "yes", oldRsvp: "yes" });
    expect(p.change).toMatchObject({ by: "Cat", what: "time", from: "Sun 20 11 AM", to: "Sun 20 12 PM" });
    await call("angel", "POST", "/v1/plans/rsvp", { id: "plan-posada-1", rsvp: "yes" });
    expect((await plan("angel")).me).toMatchObject({ rsvp: "yes", oldRsvp: null });
  });
});

describe("editing after it's made (58)", () => {
  const decided = async () => {
    await call("cat", "POST", "/v1/plans", posada());
    for (const who of ["angel", "maya"]) {
      await call(who, "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    }
    for (const who of ["angel", "maya"]) {
      await call(who, "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 1: [1] } });
    }
    pushes = [];
  };

  it("a new day from the host: same plan, everyone asked again", async () => {
    await decided();
    const res = await call("cat", "POST", "/v1/plans/edit", { id: "plan-posada-1", fixed: { day: { label: "Sat 26", value: "2026-12-26" } } });
    expect(res.status).toBe(200);
    expect(res.body.plan.final.day.label).toBe("Sat 26");
    expect(res.body.plan.state).toBe("decided");
    expect(pushedTo("angel")).toEqual([{ title: "Cat", body: "changed Posada: Sun 20 11 AM → Sat 26 11 AM. Still going?" }]);
    expect((await plan("maya")).change.what).toBe("day");
    // Only the host edits.
    expect((await call("angel", "POST", "/v1/plans/edit", { id: "plan-posada-1", title: "Mine" })).status).toBe(404);
  });

  it("a new name or place is just news", async () => {
    await decided();
    await call("cat", "POST", "/v1/plans/edit", { id: "plan-posada-1", title: "Tamalada" });
    expect(pushedTo("angel")).toEqual([{ title: "Cat", body: "renamed Posada to Tamalada" }]);
    const p = await plan("angel");
    expect(p.me.rsvp).toBe("yes");
    expect(p.change).toBeNull();
  });

  it("can't set what people are voting on right now", async () => {
    await call("cat", "POST", "/v1/plans", posada());
    const res = await call("cat", "POST", "/v1/plans/edit", { id: "plan-posada-1", fixed: { day: { label: "Sat 26" } } });
    expect(res.status).toBe(409);
  });

  it("options while voting: votes kept, only people who lost every pick are asked again", async () => {
    await befriend("cat", "leo");
    await call("cat", "POST", "/v1/plans", posada({ invite: ["angel", "maya", "leo"] })); // Leo hasn't voted: still open
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [0] } });
    await call("maya", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1, 2] } });
    pushes = [];
    const res = await call("cat", "POST", "/v1/plans/options", { id: "plan-posada-1", idx: 0, add: [{ label: "Wed 23" }], remove: [0] });
    expect(res.status).toBe(200);
    const q = res.body.plan.questions[0];
    expect(q.options.map((o: any) => o.label)).toEqual(["Sun 20", "Mon 21", "Tue 22", "Wed 23"]);
    expect(q.options[0].voters).toEqual(["a:maya"]); // Sun 20 moved from 1 to 0
    expect(q.options[1].voters).toEqual(["a:maya"]);
    expect(res.body.plan.round).toBe(0);
    expect(pushedTo("angel")).toEqual([{ title: "Cat", body: "changed the days for Posada. Vote again?" }]);
    expect(pushedTo("maya")).toEqual([]);
  });

  it("start over: same plan, a fresh vote", async () => {
    await decided();
    const res = await call("cat", "POST", "/v1/plans/restart", { id: "plan-posada-1" });
    expect(res.body.plan).toMatchObject({ state: "voting", round: 0 });
    expect(res.body.plan.questions.every((q: any) => q.winner === null && q.options.every((o: any) => o.voters.length === 0))).toBe(true);
    expect(res.body.plan.people.every((x: any) => x.rsvp === null)).toBe(true);
    expect(pushedTo("angel")).toEqual([{ title: "Cat", body: "started a new vote for Posada. Pick what works." }]);
  });
});

describe("the clock", () => {
  it("automatic: a 👋 halfway through a round, then the deadline closes it", async () => {
    await call("cat", "POST", "/v1/plans", posada());
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    pushes = [];
    const half = new Date(Date.now() + 2.1 * DAY);
    await tickPlans(env, half);
    expect(pushedTo("maya")).toEqual([{ title: "👋 Posada · we still need you", body: "Pick the days that work. 2 days left." }]);
    expect(pushedTo("angel")).toEqual([]);
    await tickPlans(env, half); // once
    expect(pushedTo("maya")).toHaveLength(1);
    await tickPlans(env, new Date(Date.now() + 4.1 * DAY));
    const p = await plan("cat");
    expect(p.state).toBe("stuck"); // 1 of ~4 isn't a clear win
  });

  it("manual: no deadlines, the host's 3 nudges, and a tip when time runs low", async () => {
    await call("cat", "POST", "/v1/plans", posada({ advance: "manual" }));
    pushes = [];
    for (let i = 0; i < MAX_NUDGES; i++) {
      expect((await call("cat", "POST", "/v1/plans/nudge", { id: "plan-posada-1" })).body.sent).toBe(2);
    }
    expect((await call("cat", "POST", "/v1/plans/nudge", { id: "plan-posada-1" })).status).toBe(429);
    pushes = [];
    await tickPlans(env, new Date(Date.now() + 2.9 * DAY));
    expect(pushedTo("cat")).toEqual([]);
    // O4: open for days, waiting on the host: one 👋 for this round.
    await tickPlans(env, new Date(Date.now() + 3.1 * DAY));
    await tickPlans(env, new Date(Date.now() + 3.2 * DAY));
    expect(pushedTo("cat")).toEqual([{ title: "🗳 Posada is waiting on you", body: "This round's been open 3 days. Move it along, or nudge people to vote." }]);
    pushes = [];
    await tickPlans(env, new Date(Date.now() + 6.5 * DAY));
    expect(pushedTo("cat")).toEqual([{ title: "🗳 Posada · 2 days left", body: "You're still on round 1. Switch to automatic so I split the rest?" }]);
    expect(lastTo("cat").aps.category).toBe("PLAN_TIP");
    // Everyone voted: the host hears, once; nothing moves by itself.
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    await call("maya", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    await call("maya", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1, 2] } });
    expect(pushedTo("cat").filter((a) => a.title.startsWith("🙌"))).toEqual([
      { title: "🙌 Posada · everyone voted", body: "Sun 20 is winning. Move on to ⏰ What time?" },
    ]);
    expect((await plan("cat")).round).toBe(0);
    expect((await call("cat", "POST", "/v1/plans/next", { id: "plan-posada-1" })).body.plan.round).toBe(1);
    // Switching to automatic gives the round a deadline.
    expect((await call("cat", "POST", "/v1/plans/advance", { id: "plan-posada-1", advance: "auto" })).body.plan.roundEndsAt).not.toBeNull();
  });
});

describe("the link and guests", () => {
  let token: string;
  beforeEach(async () => {
    await call("cat", "POST", "/v1/plans", posada({ link: true, invite: ["angel"] }));
    token = (await plan("cat")).link;
    pushes = [];
  });

  it("guests vote with a first name, get a code, and see only the poll", async () => {
    const seen = await call(null, "GET", `/v1/link/${token}`);
    expect(seen.body).toMatchObject({ title: "Posada", host: "Cat", questions: [{ text: "Which day?", options: ["Sat 19", "Sun 20", "Mon 21", "Tue 22"] }] });
    expect(JSON.stringify(seen.body)).not.toContain("Angel");
    expect(JSON.stringify(seen.body)).not.toContain("123 Main");
    const voted = await call(null, "POST", `/v1/link/${token}/vote`, { name: "Jen", votes: { 0: [1, 3] } });
    expect(voted.body.code).toMatch(/^JEN-\d{4}$/);
    expect(voted.body.secret.length).toBeGreaterThan(20);
    // Same browser: changes the vote, no second guest.
    await call(null, "POST", `/v1/link/${token}/vote`, { secret: voted.body.secret, votes: { 0: [1] } });
    const p = await plan("angel");
    expect(p.people.filter((x: any) => x.guest)).toEqual([expect.objectContaining({ name: "Jen", guest: true })]);
    expect(p.questions[0].options[1].voters).toEqual([expect.stringMatching(/^g:/)]);
    expect(p.questions[0].options[3].voters).toEqual([]);
    // Another browser, with the code.
    const back = await call(null, "POST", `/v1/link/${token}/me`, { code: voted.body.code.toLowerCase() });
    expect(back.body.plan.me.votes).toEqual({ 0: [1] });
    expect((await call(null, "GET", `/v1/link/${token}`, undefined, { "x-guest-secret": voted.body.secret })).body.me).toBeNull();
  });

  it("codes can't be guessed", async () => {
    for (let i = 0; i < CODE_TRIES_PER_HOUR; i++) {
      expect((await call(null, "POST", `/v1/link/${token}/me`, { code: `ZZZ-${String(i).padStart(4, "0")}` })).status).toBe(404);
    }
    expect((await call(null, "POST", `/v1/link/${token}/me`, { code: "ZZZ-9999" })).status).toBe(429);
  });

  it("people on wait. join by the link; a guest's code moves their votes to the app", async () => {
    const jen = await call(null, "POST", `/v1/link/${token}/vote`, { name: "Leo", votes: { 0: [2] } });
    const joined = await call("leo", "POST", "/v1/plans/claim", { token, code: jen.body.code });
    expect(joined.body.plan.me.votes).toEqual({ 0: [2] });
    expect(joined.body.plan.people.filter((x: any) => x.guest)).toEqual([]);
    expect(joined.body.plan.address).toBeNull(); // not Cat's friend: the area only, until Cat says yes
    expect(joined.body.plan.area).toBe("East Austin");
    pushes = [];
    await call("leo", "POST", "/v1/plans/address", { id: "plan-posada-1" });
    expect(pushedTo("cat")).toEqual([{ title: "📍 Leo wants the address", body: "Leo isn't your friend yet." }]);
    expect(lastTo("cat")).toMatchObject({ aps: { category: "PLAN_ADDRESS" }, who: "a:leo" });
    await call("cat", "POST", "/v1/plans/approve", { id: "plan-posada-1", who: "a:leo" });
    expect((await plan("leo")).address).toBe("123 Main St");
    // The host can take anyone off; they can't come back by the link.
    await call("cat", "POST", "/v1/plans/remove", { id: "plan-posada-1", who: "a:leo" });
    expect(await plan("leo")).toBeUndefined();
    expect((await call("leo", "POST", "/v1/plans/join", { token })).status).toBe(404);
  });

  it("link off: guests lose it, the plan stays; a new link is a new address", async () => {
    await call(null, "POST", `/v1/link/${token}/vote`, { name: "Jen", votes: { 0: [1] } });
    await call("cat", "POST", "/v1/plans/link", { id: "plan-posada-1", on: false });
    expect((await call(null, "GET", `/v1/link/${token}`)).status).toBe(404);
    expect((await plan("angel")).people.some((x: any) => x.name === "Jen")).toBe(true);
    const renewed = await call("cat", "POST", "/v1/plans/link", { id: "plan-posada-1", on: true });
    expect(renewed.body.link).not.toBe(token);
    expect((await call(null, "GET", `/v1/link/${renewed.body.link}`)).status).toBe(200);
  });

  it("once decided, guests see the outcome and a count, and can RSVP (quietly for them)", async () => {
    await call(null, "POST", `/v1/link/${token}/vote`, { name: "Jen", votes: { 0: [1] } });
    await call("cat", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } }); // 3 of ~4: clear
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 1: [0] } });
    // 1 of ~4 for the time: stuck, and Cat goes with it.
    await call("cat", "POST", "/v1/plans/decide", { id: "plan-posada-1", how: "top" });
    const seen = (await call(null, "GET", `/v1/link/${token}`)).body;
    expect(seen.state).toBe("decided");
    expect(seen.final).toMatchObject({ day: { label: "Sun 20" }, time: { label: "10 AM" } });
    expect(seen.address).toBeNull();
    expect(seen.area).toBe("East Austin");
    expect(seen.going).toBe(3); // Cat and Jen voted only on the day, and it won; Angel for both winners
    pushes = [];
    await call(null, "POST", `/v1/link/${token}/rsvp`, { name: "Ana", rsvp: "yes" });
    // Going, and the address is Cat's to share: Cat is asked for it.
    expect(pushedTo("cat")).toEqual([
      { title: "✅ Ana is going to Posada", body: "4 going · 0 maybe" },
      { title: "📍 Ana wants the address", body: "Ana is a guest." },
    ]);
  });
});

describe("going away", () => {
  it("deleting my account deletes the plans I host and takes me off the rest", async () => {
    await call("cat", "POST", "/v1/plans", posada({ link: true }));
    await call("angel", "POST", "/v1/plans", posada({ id: "plan-angel-1", invite: ["cat"] }));
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    await call("angel", "DELETE", "/v1/account");
    expect((await plan("cat")).people.map((p: any) => p.name)).toEqual(["Cat", "Maya"]);
    expect((await plan("cat")).questions[0].options[1].voters).toEqual([]);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM plan WHERE id = 'plan-angel-1'").first("n")).toBe(0);
  });

  it("cancelling tells everyone, and old plans are deleted", async () => {
    await call("cat", "POST", "/v1/plans", posada());
    pushes = [];
    await call("cat", "POST", "/v1/plans/cancel", { id: "plan-posada-1" });
    expect(pushedTo("angel")).toEqual([{ title: "🚫 Posada is off", body: "Cat cancelled it." }]);
    const later = new Date(Date.now() + 15 * DAY);
    later.setUTCMinutes(0);
    await tickPlans(env, later);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM plan_member").first("n")).toBe(0);
  });

  it("O1: a plan far ahead is kept until 90 days after its day, even if nobody touches it", async () => {
    const far = [{ label: "Sat Jun 5", value: "2027-06-05" }];
    await call("cat", "POST", "/v1/plans", posada({ mode: "rsvp", questions: [], fixed: { day: far[0] } }));
    const at = (iso: string) => { const d = new Date(iso); d.setUTCMinutes(0); return d; };
    const count = () => env.DB.prepare("SELECT COUNT(*) AS n FROM plan").first("n");
    // 100 days without a change, but the day is still ahead: kept.
    await tickPlans(env, new Date(Date.now() + 100 * DAY - (Date.now() % HOUR)));
    expect(await count()).toBe(1);
    await tickPlans(env, at("2027-08-01T00:00:00Z"));
    expect(await count()).toBe(1);
    // 90 days after the day: the server lets it go (phones keep it on their calendars).
    await tickPlans(env, at("2027-09-10T00:00:00Z"));
    expect(await count()).toBe(0);
  });
});

describe("waiting on the host (O4)", () => {
  it("a stuck vote: people on it and guests can 👋 the host once, and the host hears after 3 days", async () => {
    await call("cat", "POST", "/v1/plans", posada({ link: true }));
    const token = (await plan("cat")).link;
    expect((await plan("angel")).me.canNudgeHost).toBe(false); // automatic: not waiting on the host
    const rosa = (await call(null, "POST", `/v1/link/${token}/vote`, { name: "Rosa", votes: { 0: [2] } })).body;
    expect(rosa.plan.me.canNudgeHost).toBe(false);
    await call("angel", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [0] } });
    await call("maya", "POST", "/v1/plans/vote", { id: "plan-posada-1", votes: { 0: [1] } });
    expect((await plan("cat")).state).toBe("stuck");
    expect((await plan("angel")).me.canNudgeHost).toBe(true);
    pushes = [];
    const sent = await call("angel", "POST", "/v1/plans/nudgehost", { id: "plan-posada-1" });
    expect(sent.body.plan.me.canNudgeHost).toBe(false);
    expect(pushedTo("cat")).toEqual([{ title: "👋 Angel is waiting on Posada", body: "No clear winner yet. Pick one so everyone can plan." }]);
    expect((await call("angel", "POST", "/v1/plans/nudgehost", { id: "plan-posada-1" })).status).toBe(429);
    expect((await call("cat", "POST", "/v1/plans/nudgehost", { id: "plan-posada-1" })).status).toBe(400);
    // A guest by the link, once too.
    pushes = [];
    const nudged = await call(null, "POST", `/v1/link/${token}/nudge`, { secret: rosa.secret });
    expect(nudged.body.plan.me.canNudgeHost).toBe(false);
    expect(pushedTo("cat")).toEqual([{ title: "👋 Rosa is waiting on Posada", body: "No clear winner yet. Pick one so everyone can plan." }]);
    expect((await call(null, "POST", `/v1/link/${token}/nudge`, { secret: rosa.secret })).status).toBe(429);
    pushes = [];
    await tickPlans(env, new Date(Date.now() + 3.1 * DAY));
    expect(pushedTo("cat")).toEqual([{ title: "🗳 Posada is waiting on you", body: "No clear winner. Go with the top one, or pick one yourself." }]);
  });
});

describe("the guest page", () => {
  it("is served for a good link only, not searchable, and runs nothing from anywhere else", async () => {
    const page = await worker.fetch(new Request("https://wait.test/p/abcdefghijklmnop1234"), env);
    expect(page.status).toBe(200);
    const html = await page.text();
    expect(html).toContain('"abcdefghijklmnop1234"');
    expect(page.headers.get("x-robots-tag")).toContain("noindex");
    expect(page.headers.get("cache-control")).toBe("no-store");
    const csp = page.headers.get("content-security-policy")!;
    const nonce = csp.match(/'nonce-([^']+)'/)![1];
    expect(html).toContain(`<script nonce="${nonce}">`);
    expect(csp).toContain("connect-src 'self'");
    expect((await worker.fetch(new Request("https://wait.test/p/short"), env)).status).toBe(404);
    expect((await worker.fetch(new Request("https://wait.test/p/%3Cscript%3Ealert(1)%3C%2Fscript%3E"), env)).status).toBe(404);
  });
});

describe("going too, not friends yet", () => {
  it("asks someone on the same plan to be friends, and no one else", async () => {
    await call("cat", "POST", "/v1/plans", posada());
    expect((await call("leo", "POST", "/v1/plans/befriend", { id: "plan-posada-1", who: "a:angel" })).status).toBe(404);
    expect((await call("angel", "POST", "/v1/plans/befriend", { id: "plan-posada-1", who: "a:leo" })).status).toBe(404);
    expect((await call("angel", "POST", "/v1/plans/befriend", { id: "plan-posada-1", who: "g:x" })).status).toBe(400);
    pushes = [];
    const asked = await call("angel", "POST", "/v1/plans/befriend", { id: "plan-posada-1", who: "a:maya" });
    expect(asked.body.requested.id).toBe("maya");
    expect(pushedTo("maya")).toEqual([{ title: "Angel", body: "wants to be friends with you" }]);
    // Maya asking back is a yes.
    const back = await call("maya", "POST", "/v1/plans/befriend", { id: "plan-posada-1", who: "a:angel" });
    expect(back.body.friend.id).toBe("angel");
  });
});

describe("an occasion with the day set (37.6)", () => {
  it("is decided right away: the host is going and friends just answer", async () => {
    const made = await call("cat", "POST", "/v1/plans", {
      id: "plan-posada-set", title: "Posada", emoji: "🎄", mode: "rsvp", advance: "auto",
      endsAt: new Date(Date.now() + 7 * DAY).toISOString(), expected: 10, tz: "America/Chicago", questions: [],
      fixed: { day: { label: "Sat, Dec 19", value: "2026-12-19" }, time: { label: "7 PM", value: "19:00" }, place: { label: "Marlowe’s" } },
      invite: [], link: false, addressMode: "approve",
    });
    expect(made.status).toBe(200);
    await call("cat", "POST", "/v1/plans/invite", { id: "plan-posada-set", friends: ["angel"] });
    const mine = await plan("cat", "plan-posada-set");
    expect(mine.state).toBe("decided");
    expect(mine.me.rsvp).toBe("yes");
    expect(mine.final.time.value).toBe("19:00");
    expect(mine.final.place.label).toBe("Marlowe’s");
    const theirs = await plan("angel", "plan-posada-set");
    expect(theirs.questions).toEqual([]);
    expect(theirs.me.rsvp).toBeNull();
    expect((await call("angel", "POST", "/v1/plans/rsvp", { id: "plan-posada-set", rsvp: "maybe" })).status).toBe(200);
  });
});

describe("on my way (45)", () => {
  const made = async () => {
    await call("cat", "POST", "/v1/plans", {
      id: "plan-dinner-omw", title: "Dinner", emoji: "🍝", mode: "rsvp", advance: "auto",
      endsAt: new Date(Date.now() + 7 * DAY).toISOString(), expected: 4, tz: "America/Chicago", questions: [],
      fixed: { day: { label: "Sun, Dec 20", value: "2026-12-20" }, time: { label: "6 PM", value: "18:00" }, place: { label: "Luigi’s" } },
      invite: ["angel", "maya"], link: false, addressMode: "approve",
    });
    await call("angel", "POST", "/v1/plans/rsvp", { id: "plan-dinner-omw", rsvp: "yes" });
    await call("maya", "POST", "/v1/plans/rsvp", { id: "plan-dinner-omw", rsvp: "maybe" });
    pushes = [];
  };

  it("tells only the others going, once, and never where I am", async () => {
    await made();
    const sent = await call("cat", "POST", "/v1/plans/onmyway", { id: "plan-dinner-omw" });
    expect(sent.status).toBe(200);
    expect(pushedTo("angel")).toEqual([{ title: "🚗 Cat is on the way", body: "Dinner · 6 PM" }]);
    expect(pushedTo("maya")).toEqual([]);
    expect(pushedTo("cat")).toEqual([]);
    expect(JSON.stringify(lastTo("angel"))).not.toMatch(/Luigi|lat|lon/);
    // Twice doesn't send twice.
    await call("cat", "POST", "/v1/plans/onmyway", { id: "plan-dinner-omw" });
    expect(pushedTo("angel")).toHaveLength(1);
  });

  it("shows next to my answer while I'm still going", async () => {
    await made();
    await call("cat", "POST", "/v1/plans/onmyway", { id: "plan-dinner-omw" });
    const seen = await plan("angel", "plan-dinner-omw");
    expect(seen.people.find((p: any) => p.accountId === "cat").onTheWay).toBe(true);
    expect(seen.people.find((p: any) => p.accountId === "angel").onTheWay).toBe(false);
    await call("cat", "POST", "/v1/plans/rsvp", { id: "plan-dinner-omw", rsvp: "no" });
    expect((await plan("angel", "plan-dinner-omw")).people.find((p: any) => p.accountId === "cat").onTheWay).toBe(false);
  });

  it("only when I said yes, and only on my plans", async () => {
    await made();
    expect((await call("maya", "POST", "/v1/plans/onmyway", { id: "plan-dinner-omw" })).status).toBe(400);
    expect((await call("leo", "POST", "/v1/plans/onmyway", { id: "plan-dinner-omw" })).status).toBe(404);
    expect(pushes).toEqual([]);
  });
});

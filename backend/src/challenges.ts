// Habit challenges: friends keep a habit for a few weeks, with friendly stakes ("loser
// buys coffee", "dinner at the end"). The plan: docs/CHALLENGES.md.
//
//   GET  /v1/challenges           → {on, challenges: [view]}: every one I host or I'm on (auth)
//   POST /v1/challenges           {id, title, emoji?, mode, weeks, startsOn, tz, weeklyStake?, finalStake?,
//                                  teamWeeks?, goal, habit?, invite: [friend id]} (auth, Plus)
//   POST /v1/challenges/invite    {id, friends: [id]} → more friends, until week 1 ends (auth, host)
//   POST /v1/challenges/answer    {id, join, goal?, habit?}                                   (auth)
//   POST /v1/challenges/goal      {id, goal, habit?} → my own goal, until week 1 ends           (auth)
//   POST /v1/challenges/leave     {id, handTo?} → the host can hand it to someone in it (B3)  (auth)
//   POST /v1/challenges/cancel    {id}                                                        (auth, host)
//   POST /v1/challenges/log       {id, day, done, tags?} → I did it that day (or not)          (auth)
//   POST /v1/challenges/pause     {id, week, on} → the one week I can pause                    (auth)
//   POST /v1/challenges/nudge     {id, to} → 👋 a friend in it (3 a week)                      (auth)
//   POST /v1/challenges/settle    {id, week} → "Already paid up" for a stake I owed            (auth)
//   POST /v1/challenges/photo     {id, day, jpeg} → proof for a day I logged: {photoId}        (auth)
//   POST /v1/challenges/photos    {id, photoId} → {jpeg}                                       (auth)
//   POST /v1/challenges/react     {id, owner, day, emoji | null} → on someone's check-in        (auth)
//   POST /v1/challenges/keep      {id, photos: [photoId]} → the (up to 6) the host keeps         (auth, host)
//
// Rules (agreed with the user):
// - Hidden until it's all built: the routes only answer when CHALLENGES = "on", for the owner,
//   and for friends who are in (or invited to) a challenge, so it can be tried with real people.
// - Hosting needs Plus. Joining is free. Proof photos are covered by the host's plan for
//   everyone in it while it runs. After the end only the host keeps photos (6), and others
//   see them with Plus + Photos. Everything else is deleted 14 days after the end.
// - Weeks run Monday to Sunday in the host's time zone. A week's result is worked out on
//   the next Monday at 9 AM, so a Sunday-night check-in still counts. Days can be logged
//   until then; never in the future.
// - Ways to win a week: "goal" (closest to your own goal; everyone who hits it wins),
//   "most" (most days), "owe" (miss your goal and you owe), "team" (a week counts when
//   everyone hits their goal). A paused week doesn't count for or against that person.
// - Never shames: results always say something kind, and nothing goes down.
// - B3: the host leaving ends it for everyone (the phone warns first), unless they hand it
//   to someone still in it, who becomes the host.
// - B4: once week 1's result is out, if only one person is left, it ends early with a final
//   result ("not completed") instead of going on alone.

import { hiddenFor, isBlocked } from "./block";
import { areFriends, nameOf, readJson, type FriendsEnv } from "./friends";
import { sendPush, type PushSender } from "./push";
import { recordMine } from "./activity";
import { tierFor, type TierEnv } from "./tiers";

export interface ChallengesEnv extends FriendsEnv, TierEnv {
  /** "on": everyone sees challenges. Otherwise only the owner, to try them. */
  CHALLENGES?: string;
}

type Mode = "goal" | "most" | "owe" | "team";
const MODES: Mode[] = ["goal", "most", "owe", "team"];
/** removed: taken off when the host and they parted ways (block.ts). */
type Status = "invited" | "in" | "declined" | "left" | "removed";

export const MAX_WEEKS = 12;
/** How far ahead a challenge can start, in weeks. */
export const MAX_START_WEEKS = 26;
export const MAX_PEOPLE = 8;
export const MAX_RUNNING = 3;
export const MAX_NUDGES = 3;
export const MAX_KEEP = 6;
/** About 300 KB of JPEG. The phone makes them ~200 KB. */
export const MAX_PHOTO = 400_000;
export const REACTIONS = ["💪", "🔥", "😤", "👀", "👑", "😭"];
/** When last week's result comes out, local time on Monday. */
export const RESULT_HOUR = 9;
/** How long photos stay after the end (except the kept ones). */
export const PHOTO_DAYS = 14;

type ChallengeRow = {
  id: string; host_id: string; title: string; emoji: string; mode: Mode; weeks: number; starts_on: string;
  tz: string; weekly_stake: string; final_stake: string; team_weeks: number; photos: number;
  state: "on" | "done" | "cancelled"; weeks_told: number; ended_at: string | null; created_at: string; updated_at: string;
};
type MemberRow = {
  challenge_id: string; account_id: string; status: Status; goal: number; habit: string;
  paused_week: number | null; nudges_week: number; nudges: number; name: string | null;
};
type CheckRow = { account_id: string; day: string; tags: string; photo_id: string | null };

// MARK: - Days and weeks

/** "2026-12-28" in that time zone. */
export function localDay(now: Date, tz: string): string {
  const parts = new Intl.DateTimeFormat("en-CA", { timeZone: tz, year: "numeric", month: "2-digit", day: "2-digit" })
    .formatToParts(now);
  const get = (type: string) => parts.find((p) => p.type === type)?.value ?? "00";
  return `${get("year")}-${get("month")}-${get("day")}`;
}

export function localHour(now: Date, tz: string): number {
  const hour = new Intl.DateTimeFormat("en-US", { timeZone: tz, hour: "numeric", hourCycle: "h23" }).format(now);
  return Number(hour) % 24;
}

export function addDays(day: string, days: number): string {
  const date = new Date(`${day}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}

function isDay(value: unknown): value is string {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

function isMonday(day: string): boolean {
  return new Date(`${day}T00:00:00Z`).getUTCDay() === 1;
}

/** Which week (0-based) a day is in, or null if outside the challenge. */
export function weekOf(c: { starts_on: string; weeks: number }, day: string): number | null {
  const diff = Math.round((Date.parse(`${day}T00:00:00Z`) - Date.parse(`${c.starts_on}T00:00:00Z`)) / 86_400_000);
  if (diff < 0) return null;
  const week = Math.floor(diff / 7);
  return week < c.weeks ? week : null;
}

/** How many weeks have a result due by now: each one ends Sunday, its result Monday 9 AM. */
export function weeksDue(c: { starts_on: string; weeks: number; tz: string }, now: Date): number {
  const today = localDay(now, c.tz);
  let due = 0;
  for (let w = 0; w < c.weeks; w++) {
    const resultDay = addDays(c.starts_on, 7 * (w + 1));
    if (today > resultDay || (today === resultDay && localHour(now, c.tz) >= RESULT_HOUR)) due = w + 1;
    else break;
  }
  return due;
}

// MARK: - Scoring (pure)

export type Entry = { id: string; goal: number; done: number; paused: boolean };
export type WeekResult = { winners: string[]; losers: string[]; team: boolean };

/** One week. Paused people are left out. Nobody (or one person) left: no result. */
export function scoreWeek(mode: Mode, entries: Entry[]): WeekResult {
  const active = entries.filter((e) => !e.paused);
  const hit = (e: Entry) => e.done >= e.goal;
  if (mode === "team") {
    const made = active.length > 0 && active.every(hit);
    return { winners: made ? active.map((e) => e.id) : [], losers: [], team: made };
  }
  if (mode === "owe") {
    return { winners: active.filter(hit).map((e) => e.id), losers: active.filter((e) => !hit(e)).map((e) => e.id), team: false };
  }
  if (active.length < 2) return { winners: active.map((e) => e.id), losers: [], team: false };
  const score = (e: Entry) => (mode === "goal" ? Math.min(e.done / Math.max(e.goal, 1), 1) : e.done);
  const best = Math.max(...active.map(score));
  const won = (e: Entry) => score(e) === best || (mode === "goal" && hit(e));
  return { winners: active.filter(won).map((e) => e.id), losers: active.filter((e) => !won(e)).map((e) => e.id), team: false };
}

/** The end, from every week's result: who won (or owes) the big one. */
export function scoreFinal(mode: Mode, people: string[], weeks: WeekResult[], teamWeeks: number): WeekResult {
  if (mode === "team") {
    const made = weeks.filter((w) => w.team).length >= Math.max(1, teamWeeks);
    return { winners: made ? people : [], losers: [], team: made };
  }
  const count = (pick: (w: WeekResult) => string[]) => {
    const n = new Map(people.map((p) => [p, 0]));
    for (const w of weeks) for (const id of pick(w)) if (n.has(id)) n.set(id, n.get(id)! + 1);
    return n;
  };
  if (mode === "owe") {
    // Whoever missed the most weeks owes the final one. All the same: nobody owes.
    const missed = count((w) => w.losers);
    const most = Math.max(0, ...missed.values());
    const owe = most === 0 ? [] : people.filter((p) => missed.get(p) === most);
    return owe.length === people.length ? { winners: people, losers: [], team: false }
      : { winners: people.filter((p) => !owe.includes(p)), losers: owe, team: false };
  }
  // Outright wins only: a week everyone won counts for nobody.
  const wins = count((w) => (w.losers.length ? w.winners : []));
  const most = Math.max(0, ...wins.values());
  const top = people.filter((p) => wins.get(p) === most);
  return top.length === people.length ? { winners: people, losers: [], team: false }
    : { winners: top, losers: people.filter((p) => !top.includes(p)), team: false };
}

// MARK: - Loading and the view

/** On for everyone with CHALLENGES = "on". Before that: the owner, and friends the owner
 *  (or someone already in one) invited, so they can be tried with real people. */
export async function challengesOn(env: ChallengesEnv, accountId: string): Promise<boolean> {
  if (env.CHALLENGES === "on") return true;
  if ((await tierFor(env, accountId)).why === "owner") return true;
  return !!(await env.DB.prepare(
    "SELECT 1 FROM challenge_member m JOIN challenge c ON c.id = m.challenge_id WHERE m.account_id = ?1 AND m.status IN ('in', 'invited') AND c.state != 'cancelled' LIMIT 1",
  ).bind(accountId).first());
}

async function load(env: ChallengesEnv, id: unknown) {
  if (typeof id !== "string" || id.length > 80) return null;
  const c = await env.DB.prepare("SELECT * FROM challenge WHERE id = ?1").bind(id).first<ChallengeRow>();
  if (!c) return null;
  const members = (await env.DB.prepare(
    `SELECT m.*, a.name FROM challenge_member m LEFT JOIN account a ON a.id = m.account_id
     WHERE m.challenge_id = ?1 ORDER BY m.rowid`,
  ).bind(c.id).all<MemberRow>()).results;
  return { c, members };
}

function memberOf(members: MemberRow[], accountId: string): MemberRow | undefined {
  return members.find((m) => m.account_id === accountId);
}

function inIds(members: MemberRow[]): string[] {
  return members.filter((m) => m.status === "in").map((m) => m.account_id);
}

async function checksOf(env: ChallengesEnv, id: string): Promise<CheckRow[]> {
  return (await env.DB.prepare("SELECT account_id, day, tags, photo_id FROM challenge_check WHERE challenge_id = ?1 ORDER BY day")
    .bind(id).all<CheckRow>()).results;
}

/** Days done per person in one week. */
function doneIn(checks: CheckRow[], c: ChallengeRow, week: number, who: string): number {
  return checks.filter((k) => k.account_id === who && weekOf(c, k.day) === week).length;
}

function entriesFor(c: ChallengeRow, members: MemberRow[], checks: CheckRow[], week: number): Entry[] {
  return members.filter((m) => m.status === "in").map((m) => ({
    id: m.account_id, goal: m.goal, done: doneIn(checks, c, week, m.account_id), paused: m.paused_week === week,
  }));
}

async function view(env: ChallengesEnv, c: ChallengeRow, all: MemberRow[], me: string, now: Date) {
  // Someone I blocked (or who blocked me) isn't shown on a third friend's challenge (B1).
  const hidden = await hiddenFor(env, me);
  const members = all.filter((m) => m.account_id === c.host_id || !hidden.has(m.account_id));
  const checks = await checksOf(env, c.id);
  const results = (await env.DB.prepare("SELECT * FROM challenge_result WHERE challenge_id = ?1 ORDER BY week")
    .bind(c.id).all<{ week: number; winners: string; losers: string; team: number }>()).results;
  const settled = (await env.DB.prepare("SELECT week, account_id FROM challenge_settle WHERE challenge_id = ?1")
    .bind(c.id).all<{ week: number; account_id: string }>()).results;
  const reactions = (await env.DB.prepare(
    "SELECT owner_id, day, from_id, emoji FROM challenge_reaction WHERE challenge_id = ?1",
  ).bind(c.id).all<{ owner_id: string; day: string; from_id: string; emoji: string }>()).results;
  const kept = new Set((await env.DB.prepare("SELECT id FROM challenge_photo WHERE challenge_id = ?1 AND kept = 1")
    .bind(c.id).all<{ id: string }>()).results.map((r) => r.id));
  const seePhotos = await canSeePhotos(env, c, me);
  const today = localDay(now, c.tz);
  const week = c.state === "on" ? weekOf(c, today) : null;
  const myself = memberOf(members, me);
  return {
    id: c.id, host: c.host_id, title: c.title, emoji: c.emoji, mode: c.mode, weeks: c.weeks, startsOn: c.starts_on,
    tz: c.tz, weeklyStake: c.weekly_stake, finalStake: c.final_stake, teamWeeks: c.team_weeks, photos: c.photos === 1,
    state: c.state, endedAt: c.ended_at, week, today,
    // B4: done before its last week, because everyone else left.
    endedEarly: c.state === "done" && c.weeks_told < c.weeks,
    people: members.filter((m) => m.status === "in" || m.status === "invited").map((m) => ({
      id: m.account_id, name: m.name ?? "Someone", status: m.status, goal: m.goal, habit: m.habit,
      pausedWeek: m.paused_week,
    })),
    checks: checks.filter((k) => memberOf(members, k.account_id)?.status === "in").map((k) => ({
      who: k.account_id, day: k.day, tags: safeTags(k.tags),
      photoId: k.photo_id && (seePhotos === "all" || (seePhotos === "kept" && kept.has(k.photo_id))) ? k.photo_id : null,
      reactions: reactions.filter((r) => r.owner_id === k.account_id && r.day === k.day)
        .filter((r) => !hidden.has(r.from_id)).map((r) => ({ from: r.from_id, emoji: r.emoji })),
    })),
    results: results.map((r) => ({
      week: r.week, final: r.week === c.weeks, winners: (JSON.parse(r.winners) as string[]).filter((id) => !hidden.has(id)),
      losers: (JSON.parse(r.losers) as string[]).filter((id) => !hidden.has(id)), team: r.team === 1,
      settled: settled.filter((s) => s.week === r.week).map((s) => s.account_id),
    })),
    keptPhotos: [...kept],
    canSeePhotos: seePhotos,
    nudgesLeft: myself && week !== null ? (myself.nudges_week === week ? Math.max(0, MAX_NUDGES - myself.nudges) : MAX_NUDGES) : 0,
  };
}

function safeTags(raw: string): string[] {
  try {
    const tags = JSON.parse(raw);
    return Array.isArray(tags) ? tags.filter((t) => typeof t === "string") : [];
  } catch {
    return [];
  }
}

/** "all" while it runs (if the host's plan covers photos); after: the host sees the kept ones, others with Plus + Photos. */
async function canSeePhotos(env: ChallengesEnv, c: ChallengeRow, me: string): Promise<"all" | "kept" | "none"> {
  if (c.photos !== 1) return "none";
  if (c.state === "on") return "all";
  if (c.state === "cancelled") return "none";
  if (me === c.host_id) return c.ended_at && Date.now() - Date.parse(c.ended_at) < PHOTO_DAYS * 86_400_000 ? "all" : "kept";
  return (await tierFor(env, me)).limits.pictures ? "kept" : "none";
}

// MARK: - Routes

type Handler = (request: Request, env: ChallengesEnv, accountId: string, now?: Date, push?: PushSender) => Promise<Response>;

const bad = (error: string, status = 400) => Response.json({ error }, { status });

function clean(text: unknown, max: number, allowEmpty = false): string | null {
  if (text === undefined || text === null) return allowEmpty ? "" : null;
  if (typeof text !== "string") return null;
  const value = text.replace(/[\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim();
  if (!value.length) return allowEmpty ? "" : null;
  return value.length <= max ? value : null;
}

function validTz(tz: unknown): string | null {
  if (typeof tz !== "string" || tz.length > 64) return null;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: tz });
    return tz;
  } catch {
    return null;
  }
}

function goalOf(value: unknown): number | null {
  return typeof value === "number" && Number.isInteger(value) && value >= 1 && value <= 7 ? value : null;
}

export async function listChallenges(env: ChallengesEnv, accountId: string, now = new Date()): Promise<Response> {
  if (!(await challengesOn(env, accountId))) return Response.json({ on: false, challenges: [] });
  const ids = (await env.DB.prepare(
    `SELECT c.id FROM challenge c JOIN challenge_member m ON m.challenge_id = c.id
     WHERE m.account_id = ?1 AND m.status IN ('in', 'invited') AND c.state != 'cancelled'
     ORDER BY c.starts_on DESC LIMIT 100`,
  ).bind(accountId).all<{ id: string }>()).results;
  const out = [];
  for (const { id } of ids) {
    const loaded = await load(env, id);
    if (loaded) out.push(await view(env, loaded.c, loaded.members, accountId, now));
  }
  return Response.json({ on: true, challenges: out });
}

const createChallenge: Handler = async (request, env, me, now = new Date(), push = sendPush) => {
  const body = (await readJson(request)) as Record<string, unknown> | null;
  if (!body) return bad("bad_request");
  const id = clean(body.id, 80);
  const title = clean(body.title, 40);
  const emoji = clean(body.emoji, 8, true);
  const mode = MODES.includes(body.mode as Mode) ? (body.mode as Mode) : null;
  const weeks = typeof body.weeks === "number" && Number.isInteger(body.weeks) && body.weeks >= 1 && body.weeks <= MAX_WEEKS ? body.weeks : null;
  const tz = validTz(body.tz);
  const startsOn = isDay(body.startsOn) && isMonday(body.startsOn) ? body.startsOn : null;
  const weeklyStake = clean(body.weeklyStake, 80, true);
  const finalStake = clean(body.finalStake, 80, true);
  const goal = goalOf(body.goal);
  const habit = clean(body.habit, 40, true);
  const invite = Array.isArray(body.invite) ? body.invite.filter((f): f is string => typeof f === "string") : null;
  if (!id || !title || emoji === null || !mode || !weeks || !tz || !startsOn || weeklyStake === null
    || finalStake === null || !goal || habit === null || !invite) return bad("bad_request");
  // Starts this week (its Monday) or a later Monday, at most about 6 months out.
  const thisMonday = addDays(localDay(now, tz), -((new Date(`${localDay(now, tz)}T00:00:00Z`).getUTCDay() + 6) % 7));
  if (startsOn < thisMonday || startsOn > addDays(thisMonday, 7 * MAX_START_WEEKS)) return bad("bad_start");
  const teamWeeks = mode === "team"
    ? (typeof body.teamWeeks === "number" && Number.isInteger(body.teamWeeks) && body.teamWeeks >= 1 && body.teamWeeks <= weeks ? body.teamWeeks : weeks)
    : 0;

  const tier = await tierFor(env, me, now);
  if (!tier.limits.plus) return bad("needs_plus", 402);
  if (await env.DB.prepare("SELECT 1 FROM challenge WHERE id = ?1").bind(id).first()) return bad("exists", 409);
  const running = await env.DB.prepare("SELECT COUNT(*) AS n FROM challenge WHERE host_id = ?1 AND state = 'on'")
    .bind(me).first<number>("n");
  if ((running ?? 0) >= MAX_RUNNING) return bad("too_many", 429);

  const at = now.toISOString();
  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO challenge (id, host_id, title, emoji, mode, weeks, starts_on, tz, weekly_stake, final_stake,
         team_weeks, photos, state, created_at, updated_at)
       VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, 'on', ?13, ?13)`,
    ).bind(id, me, title, emoji, mode, weeks, startsOn, tz, weeklyStake, finalStake, teamWeeks, 1, at),
    env.DB.prepare(
      `INSERT INTO challenge_member (challenge_id, account_id, status, goal, habit, updated_at)
       VALUES (?1, ?2, 'in', ?3, ?4, ?5)`,
    ).bind(id, me, goal, habit, at),
  ]);
  await inviteFriends(env, id, me, invite, now, push);
  const loaded = await load(env, id);
  return Response.json({ challenge: await view(env, loaded!.c, loaded!.members, me, now) });
};

/** Only my friends, nobody blocked, up to 8 people in all. */
async function inviteFriends(env: ChallengesEnv, id: string, me: string, friends: string[], now: Date, push: PushSender) {
  const loaded = await load(env, id);
  if (!loaded) return;
  const { c, members } = loaded;
  let count = members.filter((m) => m.status === "in" || m.status === "invited").length;
  const added: string[] = [];
  for (const friend of [...new Set(friends)].slice(0, MAX_PEOPLE)) {
    if (count >= MAX_PEOPLE || friend === me) continue;
    const existing = memberOf(members, friend);
    if (existing && existing.status !== "declined" && existing.status !== "removed") continue;
    if (!(await areFriends(env, me, friend)) || (await isBlocked(env, me, friend))) continue;
    await env.DB.prepare(
      `INSERT INTO challenge_member (challenge_id, account_id, status, goal, updated_at) VALUES (?1, ?2, 'invited', ?3, ?4)
       ON CONFLICT (challenge_id, account_id) DO UPDATE SET status = 'invited', updated_at = ?4`,
    ).bind(id, friend, memberOf(members, me)?.goal ?? 3, now.toISOString()).run();
    added.push(friend);
    count++;
  }
  if (added.length) {
    const name = await nameOf(env, me);
    const stake = c.weekly_stake ? ` ${c.weekly_stake}.` : "";
    await push(env, added, {
      title: `🏆 ${name} challenged you`,
      body: `${c.title}, ${c.weeks} ${c.weeks === 1 ? "week" : "weeks"}.${stake} Tap to see.`,
      groupId: `challenge:${id}`, from: { id: me, name },
    });
    // In my own history: where it went, and who's been asked.
    const names = await Promise.all(added.map((friend) => nameOf(env, friend)));
    await recordMine(env, me, {
      title: `🏆 You challenged ${listText(names)}`,
      body: `${c.title}, ${c.weeks} ${c.weeks === 1 ? "week" : "weeks"}.`,
      groupId: `challenge:${id}`,
    }, now);
  }
}

/** "Angel", "Angel and Sam", "Angel, Sam and Priya". */
function listText(names: string[]): string {
  if (names.length <= 1) return names[0] ?? "a friend";
  return `${names.slice(0, -1).join(", ")} and ${names[names.length - 1]}`;
}

/** Joining, changing your goal and inviting more are open until week 1 ends. */
function stillOpen(c: ChallengeRow, now: Date): boolean {
  return c.state === "on" && localDay(now, c.tz) < addDays(c.starts_on, 7);
}

const inviteMore: Handler = async (request, env, me, now = new Date(), push = sendPush) => {
  const body = (await readJson(request)) as { id?: unknown; friends?: unknown } | null;
  const loaded = await load(env, body?.id);
  if (!loaded || loaded.c.host_id !== me) return bad("not_found", 404);
  if (!stillOpen(loaded.c, now)) return bad("started", 409);
  const friends = Array.isArray(body?.friends) ? body!.friends.filter((f): f is string => typeof f === "string") : [];
  await inviteFriends(env, loaded.c.id, me, friends, now, push);
  return respond(env, loaded.c.id, me, now);
};

async function respond(env: ChallengesEnv, id: string, me: string, now: Date): Promise<Response> {
  const loaded = await load(env, id);
  if (!loaded) return bad("not_found", 404);
  return Response.json({ challenge: await view(env, loaded.c, loaded.members, me, now) });
}

const answer: Handler = async (request, env, me, now = new Date(), push = sendPush) => {
  const body = (await readJson(request)) as { id?: unknown; join?: unknown; goal?: unknown; habit?: unknown } | null;
  const loaded = await load(env, body?.id);
  const mine = loaded && memberOf(loaded.members, me);
  if (!loaded || !mine || mine.status !== "invited") return bad("not_found", 404);
  if (body!.join === true) {
    if (!stillOpen(loaded.c, now)) return bad("started", 409);
    const goal = body!.goal === undefined ? mine.goal : goalOf(body!.goal);
    const habit = clean(body!.habit, 40, true);
    if (!goal || habit === null) return bad("bad_request");
    await env.DB.prepare(
      "UPDATE challenge_member SET status = 'in', goal = ?3, habit = ?4, updated_at = ?5 WHERE challenge_id = ?1 AND account_id = ?2",
    ).bind(loaded.c.id, me, goal, habit, now.toISOString()).run();
    const name = await nameOf(env, me);
    await push(env, [loaded.c.host_id], {
      title: `🏆 ${name} is in`, body: `${loaded.c.title} starts ${startText(loaded.c, now)}. Game on.`,
      groupId: `challenge:${loaded.c.id}`, from: { id: me, name },
    });
    await recordMine(env, me, {
      title: `🏆 You joined ${loaded.c.title}`,
      body: `Goal ${goal} ${goal === 1 ? "day" : "days"} a week · starts ${startText(loaded.c, now)}.`,
      groupId: `challenge:${loaded.c.id}`,
    }, now);
  } else {
    // Declining is quiet: the host just sees them gone.
    await env.DB.prepare(
      "UPDATE challenge_member SET status = 'declined', updated_at = ?3 WHERE challenge_id = ?1 AND account_id = ?2",
    ).bind(loaded.c.id, me, now.toISOString()).run();
  }
  return respond(env, loaded.c.id, me, now);
};

function startText(c: ChallengeRow, now: Date): string {
  const today = localDay(now, c.tz);
  if (c.starts_on <= today) return "this week";
  const date = new Date(`${c.starts_on}T12:00:00Z`);
  return `${date.toLocaleDateString("en-US", { weekday: "short", timeZone: "UTC" })}, ${date.toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" })}`;
}

const setGoal: Handler = async (request, env, me, now = new Date()) => {
  const body = (await readJson(request)) as { id?: unknown; goal?: unknown; habit?: unknown } | null;
  const loaded = await load(env, body?.id);
  const mine = loaded && memberOf(loaded.members, me);
  if (!loaded || !mine || mine.status !== "in") return bad("not_found", 404);
  if (!stillOpen(loaded.c, now)) return bad("started", 409);
  const goal = goalOf(body!.goal);
  const habit = body!.habit === undefined ? mine.habit : clean(body!.habit, 40, true);
  if (!goal || habit === null) return bad("bad_request");
  await env.DB.prepare(
    "UPDATE challenge_member SET goal = ?3, habit = ?4, updated_at = ?5 WHERE challenge_id = ?1 AND account_id = ?2",
  ).bind(loaded.c.id, me, goal, habit, now.toISOString()).run();
  return respond(env, loaded.c.id, me, now);
};

const leave: Handler = async (request, env, me, now = new Date(), push = sendPush) => {
  const body = (await readJson(request)) as { id?: unknown; handTo?: unknown } | null;
  const loaded = await load(env, body?.id);
  const mine = loaded && memberOf(loaded.members, me);
  if (!loaded || !mine || mine.status !== "in") return bad("not_found", 404);
  const { c } = loaded;
  if (c.host_id === me) {
    if (body?.handTo === undefined || body.handTo === null) return cancelIt(env, c, now);
    // B3: hand it over to someone still in it.
    const next = typeof body.handTo === "string" ? memberOf(loaded.members, body.handTo) : undefined;
    if (!next || next.status !== "in" || next.account_id === me || c.state !== "on") return bad("bad_host", 400);
    await env.DB.batch([
      env.DB.prepare("UPDATE challenge SET host_id = ?2, updated_at = ?3 WHERE id = ?1").bind(c.id, next.account_id, now.toISOString()),
      env.DB.prepare("UPDATE challenge_member SET status = 'left', updated_at = ?3 WHERE challenge_id = ?1 AND account_id = ?2")
        .bind(c.id, me, now.toISOString()),
    ]);
    c.host_id = next.account_id;
    await push(env, [next.account_id], {
      title: `${c.title}: you're the host now`,
      body: `${await nameOf(env, me)} handed it to you and left. Everything else stays the same.`,
      groupId: `challenge:${c.id}`,
    });
  } else {
    await env.DB.prepare(
      "UPDATE challenge_member SET status = 'left', updated_at = ?3 WHERE challenge_id = ?1 AND account_id = ?2",
    ).bind(c.id, me, now.toISOString()).run();
  }
  mine.status = "left";
  if (inIds(loaded.members).length < 2 && c.weeks_told >= 1) await endEarly(env, c, loaded.members, now, push);
  return Response.json({ ok: true });
};

/**
 * B4: only one person left after week 1: it ends now, "not completed", with a final result
 * from the weeks so far. The person still in hears how it went. Nothing is deleted.
 */
async function endEarly(env: ChallengesEnv, c: ChallengeRow, members: MemberRow[], now: Date, push: PushSender) {
  if (c.state !== "on") return;
  const left = inIds(members);
  const checks = await checksOf(env, c.id);
  const weeks: WeekResult[] = [];
  for (let w = 0; w < c.weeks_told; w++) weeks.push(scoreWeek(c.mode, entriesFor(c, members, checks, w)));
  const final = c.mode === "team" ? scoreFinal(c.mode, left, weeks, c.team_weeks)
    : { winners: left, losers: [], team: false };
  const done = await env.DB.prepare("UPDATE challenge SET state = 'done', ended_at = ?2, updated_at = ?2 WHERE id = ?1 AND state = 'on'")
    .bind(c.id, now.toISOString()).run();
  if ((done.meta?.changes ?? 0) === 0) return;
  await env.DB.prepare("INSERT OR IGNORE INTO challenge_result (challenge_id, week, winners, losers, team) VALUES (?1, ?2, ?3, ?4, ?5)")
    .bind(c.id, c.weeks, JSON.stringify(final.winners), JSON.stringify(final.losers), final.team ? 1 : 0).run();
  c.state = "done";
  for (const id of left) {
    const times = checks.filter((k) => k.account_id === id).length;
    await push(env, [id], {
      title: `${c.title} ended early`,
      body: `Everyone else left, so it's over after week ${c.weeks_told} of ${c.weeks}. You showed up ${times} ${times === 1 ? "time" : "times"}. Look how far you came.`,
      groupId: `challenge:${c.id}`,
    });
  }
}

const cancel: Handler = async (request, env, me, now = new Date()) => {
  const body = (await readJson(request)) as { id?: unknown } | null;
  const loaded = await load(env, body?.id);
  if (!loaded || loaded.c.host_id !== me) return bad("not_found", 404);
  return cancelIt(env, loaded.c, now);
};

/** Gone for everyone, photos too. Nobody is told: it just goes away. */
async function cancelIt(env: ChallengesEnv, c: ChallengeRow, now: Date): Promise<Response> {
  await env.DB.batch([
    env.DB.prepare("UPDATE challenge SET state = 'cancelled', ended_at = ?2, updated_at = ?2 WHERE id = ?1").bind(c.id, now.toISOString()),
    env.DB.prepare("DELETE FROM challenge_photo WHERE challenge_id = ?1").bind(c.id),
    env.DB.prepare("UPDATE challenge_check SET photo_id = NULL WHERE challenge_id = ?1").bind(c.id),
  ]);
  return Response.json({ ok: true });
}

/** A day I can still log: in the challenge, not in the future, and its week's result not out yet. */
function canLog(c: ChallengeRow, day: string, now: Date): boolean {
  if (c.state !== "on" || !isDay(day)) return false;
  const week = weekOf(c, day);
  if (week === null) return false;
  if (day > localDay(now, c.tz) && day > localDay(now, "Pacific/Kiritimati")) return false;
  return week >= weeksDue(c, now);
}

const logDay: Handler = async (request, env, me, now = new Date(), push = sendPush) => {
  const body = (await readJson(request)) as { id?: unknown; day?: unknown; done?: unknown; tags?: unknown } | null;
  const loaded = await load(env, body?.id);
  const mine = loaded && memberOf(loaded.members, me);
  if (!loaded || !mine || mine.status !== "in") return bad("not_found", 404);
  const day = body!.day as string;
  if (!canLog(loaded.c, day, now)) return bad("closed", 409);
  if (body!.done === false) {
    // The photo and reactions stay (hidden while the day isn't logged): an undo by mistake,
    // or a habit sync, must never lose a photo. Logging the day again brings them back.
    // They go with the rest when the challenge's photos are cleared.
    await env.DB.prepare("DELETE FROM challenge_check WHERE challenge_id = ?1 AND account_id = ?2 AND day = ?3").bind(loaded.c.id, me, day).run();
    return respond(env, loaded.c.id, me, now);
  }
  // Tags change only when sent: logging the day again (a habit sync) keeps them.
  const sentTags = Array.isArray(body!.tags);
  const tags = sentTags
    ? (body!.tags as unknown[]).map((t) => clean(t, 24)).filter((t): t is string => !!t).slice(0, 4) : [];
  const existed = await env.DB.prepare("SELECT 1 FROM challenge_check WHERE challenge_id = ?1 AND account_id = ?2 AND day = ?3")
    .bind(loaded.c.id, me, day).first();
  await env.DB.prepare(
    `INSERT INTO challenge_check (challenge_id, account_id, day, tags, created_at) VALUES (?1, ?2, ?3, ?4, ?5)
     ON CONFLICT (challenge_id, account_id, day) DO UPDATE SET tags = CASE WHEN ?6 = 1 THEN ?4 ELSE tags END`,
  ).bind(loaded.c.id, me, day, JSON.stringify(tags), now.toISOString(), sentTags ? 1 : 0).run();
  if (!existed) {
    // Logged again after an undo: the day's photo comes back.
    await env.DB.prepare(
      `UPDATE challenge_check SET photo_id = (SELECT id FROM challenge_photo WHERE challenge_id = ?1 AND account_id = ?2 AND day = ?3
         ORDER BY created_at DESC LIMIT 1) WHERE challenge_id = ?1 AND account_id = ?2 AND day = ?3`,
    ).bind(loaded.c.id, me, day).run();
  }
  // Tell the others once per new check-in, only for today (logging last Tuesday stays quiet).
  if (!existed && day === localDay(now, loaded.c.tz)) {
    const others = inIds(loaded.members).filter((id) => id !== me);
    if (others.length) {
      const week = weekOf(loaded.c, day)!;
      const done = doneIn(await checksOf(env, loaded.c.id), loaded.c, week, me);
      const name = await nameOf(env, me);
      const where = mine.goal <= done ? "done for the week" : `${done} of ${mine.goal} this week`;
      await push(env, others, {
        title: `${name} checked in ${loaded.c.emoji || "🏆"}`, body: `${loaded.c.title} · ${where}.`,
        groupId: `challenge:${loaded.c.id}`, from: { id: me, name },
      });
    }
  }
  return respond(env, loaded.c.id, me, now);
};

const pause: Handler = async (request, env, me, now = new Date()) => {
  const body = (await readJson(request)) as { id?: unknown; week?: unknown; on?: unknown } | null;
  const loaded = await load(env, body?.id);
  const mine = loaded && memberOf(loaded.members, me);
  if (!loaded || !mine || mine.status !== "in") return bad("not_found", 404);
  const week = body!.week;
  if (typeof week !== "number" || !Number.isInteger(week) || week < weeksDue(loaded.c, now) || week >= loaded.c.weeks
    || loaded.c.state !== "on") return bad("closed", 409);
  if (body!.on === true) {
    if (mine.paused_week !== null && mine.paused_week !== week && mine.paused_week < weeksDue(loaded.c, now)) return bad("used", 409);
    await env.DB.prepare("UPDATE challenge_member SET paused_week = ?3 WHERE challenge_id = ?1 AND account_id = ?2")
      .bind(loaded.c.id, me, week).run();
  } else if (mine.paused_week === week) {
    await env.DB.prepare("UPDATE challenge_member SET paused_week = NULL WHERE challenge_id = ?1 AND account_id = ?2")
      .bind(loaded.c.id, me).run();
  }
  return respond(env, loaded.c.id, me, now);
};

const nudge: Handler = async (request, env, me, now = new Date(), push = sendPush) => {
  const body = (await readJson(request)) as { id?: unknown; to?: unknown } | null;
  const loaded = await load(env, body?.id);
  const mine = loaded && memberOf(loaded.members, me);
  const them = loaded && typeof body?.to === "string" ? memberOf(loaded.members, body.to) : undefined;
  if (!loaded || !mine || mine.status !== "in" || !them || them.status !== "in" || them.account_id === me) return bad("not_found", 404);
  if (await isBlocked(env, me, them.account_id)) return bad("not_found", 404);
  const week = weekOf(loaded.c, localDay(now, loaded.c.tz));
  if (loaded.c.state !== "on" || week === null) return bad("closed", 409);
  const used = mine.nudges_week === week ? mine.nudges : 0;
  if (used >= MAX_NUDGES) return bad("too_many", 429);
  await env.DB.prepare("UPDATE challenge_member SET nudges_week = ?3, nudges = ?4 WHERE challenge_id = ?1 AND account_id = ?2")
    .bind(loaded.c.id, me, week, used + 1).run();
  const name = await nameOf(env, me);
  await push(env, [them.account_id], {
    title: `👋 ${name}: ${loaded.c.title.toLowerCase()} today?`, body: `${loaded.c.title} · week ${week + 1} of ${loaded.c.weeks}.`,
    groupId: `challenge:${loaded.c.id}`, from: { id: me, name },
  });
  return respond(env, loaded.c.id, me, now);
};

const settle: Handler = async (request, env, me, now = new Date()) => {
  const body = (await readJson(request)) as { id?: unknown; week?: unknown } | null;
  const loaded = await load(env, body?.id);
  if (!loaded || !memberOf(loaded.members, me)) return bad("not_found", 404);
  const result = await env.DB.prepare("SELECT losers FROM challenge_result WHERE challenge_id = ?1 AND week = ?2")
    .bind(loaded.c.id, body!.week).first<string>("losers");
  if (!result || !(JSON.parse(result) as string[]).includes(me)) return bad("nothing_owed", 409);
  await env.DB.prepare("INSERT OR IGNORE INTO challenge_settle (challenge_id, week, account_id, at) VALUES (?1, ?2, ?3, ?4)")
    .bind(loaded.c.id, body!.week, me, now.toISOString()).run();
  return respond(env, loaded.c.id, me, now);
};

// MARK: - Photos and reactions

const uploadPhoto: Handler = async (request, env, me, now = new Date()) => {
  const body = (await readJson(request)) as { id?: unknown; day?: unknown; jpeg?: unknown } | null;
  const loaded = await load(env, body?.id);
  const mine = loaded && memberOf(loaded.members, me);
  if (!loaded || !mine || mine.status !== "in") return bad("not_found", 404);
  if (loaded.c.photos !== 1) return bad("no_photos", 402);
  const day = body!.day as string;
  if (!canLog(loaded.c, day, now)) return bad("closed", 409);
  const jpeg = body!.jpeg;
  if (typeof jpeg !== "string" || jpeg.length > MAX_PHOTO || !/^[A-Za-z0-9+/=]+$/.test(jpeg) || !jpeg.startsWith("/9j/")) {
    return bad("bad_photo");
  }
  const check = await env.DB.prepare("SELECT photo_id FROM challenge_check WHERE challenge_id = ?1 AND account_id = ?2 AND day = ?3")
    .bind(loaded.c.id, me, day).first<{ photo_id: string | null }>();
  if (!check) return bad("not_logged", 409);
  const photoId = crypto.randomUUID();
  await env.DB.batch([
    // A new photo replaces the day's (and any from before an undo).
    env.DB.prepare("DELETE FROM challenge_photo WHERE challenge_id = ?1 AND account_id = ?2 AND day = ?3").bind(loaded.c.id, me, day),
    env.DB.prepare("INSERT INTO challenge_photo (id, challenge_id, account_id, day, data, created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)")
      .bind(photoId, loaded.c.id, me, day, jpeg, now.toISOString()),
    env.DB.prepare("UPDATE challenge_check SET photo_id = ?4 WHERE challenge_id = ?1 AND account_id = ?2 AND day = ?3")
      .bind(loaded.c.id, me, day, photoId),
  ]);
  return Response.json({ photoId });
};

const getPhoto: Handler = async (request, env, me) => {
  const body = (await readJson(request)) as { id?: unknown; photoId?: unknown } | null;
  const loaded = await load(env, body?.id);
  const mine = loaded && memberOf(loaded.members, me);
  if (!loaded || !mine || (mine.status !== "in" && mine.status !== "left") || typeof body?.photoId !== "string") return bad("not_found", 404);
  const photo = await env.DB.prepare("SELECT data, kept FROM challenge_photo WHERE id = ?1 AND challenge_id = ?2")
    .bind(body.photoId, loaded.c.id).first<{ data: string; kept: number }>();
  if (!photo) return bad("not_found", 404);
  const see = await canSeePhotos(env, loaded.c, me);
  if (see === "none" || (see === "kept" && photo.kept !== 1)) return bad("not_found", 404);
  return Response.json({ jpeg: photo.data });
};

const react: Handler = async (request, env, me, now = new Date(), push = sendPush) => {
  const body = (await readJson(request)) as { id?: unknown; owner?: unknown; day?: unknown; emoji?: unknown } | null;
  const loaded = await load(env, body?.id);
  const mine = loaded && memberOf(loaded.members, me);
  if (!loaded || !mine || mine.status !== "in" || typeof body?.owner !== "string" || body.owner === me) return bad("not_found", 404);
  if (await isBlocked(env, me, body.owner)) return bad("not_found", 404);
  const check = await env.DB.prepare("SELECT 1 FROM challenge_check WHERE challenge_id = ?1 AND account_id = ?2 AND day = ?3")
    .bind(loaded.c.id, body.owner, body.day).first();
  if (!check) return bad("not_found", 404);
  if (body.emoji === null) {
    await env.DB.prepare("DELETE FROM challenge_reaction WHERE challenge_id = ?1 AND owner_id = ?2 AND day = ?3 AND from_id = ?4")
      .bind(loaded.c.id, body.owner, body.day, me).run();
    return respond(env, loaded.c.id, me, now);
  }
  if (typeof body.emoji !== "string" || !REACTIONS.includes(body.emoji)) return bad("bad_request");
  const before = await env.DB.prepare(
    "SELECT 1 FROM challenge_reaction WHERE challenge_id = ?1 AND owner_id = ?2 AND day = ?3 AND from_id = ?4",
  ).bind(loaded.c.id, body.owner, body.day, me).first();
  await env.DB.prepare(
    `INSERT INTO challenge_reaction (challenge_id, owner_id, day, from_id, emoji, created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
     ON CONFLICT (challenge_id, owner_id, day, from_id) DO UPDATE SET emoji = ?5`,
  ).bind(loaded.c.id, body.owner, body.day, me, body.emoji, now.toISOString()).run();
  if (!before) {
    const name = await nameOf(env, me);
    await push(env, [body.owner], {
      title: `${name} ${body.emoji}`, body: `On your ${loaded.c.title.toLowerCase()} check-in.`,
      groupId: `challenge:${loaded.c.id}`, from: { id: me, name },
    });
  }
  return respond(env, loaded.c.id, me, now);
};

const keep: Handler = async (request, env, me, now = new Date()) => {
  const body = (await readJson(request)) as { id?: unknown; photos?: unknown } | null;
  const loaded = await load(env, body?.id);
  if (!loaded || loaded.c.host_id !== me) return bad("not_found", 404);
  if (loaded.c.state !== "done") return bad("not_done", 409);
  if (!loaded.c.ended_at || now.getTime() - Date.parse(loaded.c.ended_at) >= PHOTO_DAYS * 86_400_000) return bad("too_late", 409);
  const photos = Array.isArray(body!.photos) ? [...new Set(body!.photos.filter((p): p is string => typeof p === "string"))] : null;
  if (!photos || photos.length > MAX_KEEP) return bad("bad_request");
  await env.DB.prepare("UPDATE challenge_photo SET kept = 0 WHERE challenge_id = ?1").bind(loaded.c.id).run();
  for (const id of photos) {
    await env.DB.prepare("UPDATE challenge_photo SET kept = 1 WHERE id = ?1 AND challenge_id = ?2").bind(id, loaded.c.id).run();
  }
  return respond(env, loaded.c.id, me, now);
};

// MARK: - Every minute: Monday's results, the end, old photos

export async function tickChallenges(env: ChallengesEnv, now = new Date(), push: PushSender = sendPush): Promise<void> {
  const running = (await env.DB.prepare("SELECT id FROM challenge WHERE state = 'on' LIMIT 500").all<{ id: string }>()).results;
  for (const { id } of running) {
    const loaded = await load(env, id);
    if (!loaded) continue;
    const { c, members } = loaded;
    const due = weeksDue(c, now);
    if (due <= c.weeks_told) continue;
    // B4: after week 1, people left (or were taken off) until one is left: it ends early.
    if (inIds(members).length < 2 && c.weeks_told >= 1) {
      await endEarly(env, c, members, now, push);
      continue;
    }
    // Nobody joined by the end of week 1: it quietly goes away.
    if (inIds(members).length < 2) {
      await cancelIt(env, c, now);
      await push(env, [c.host_id], {
        title: `${c.title}: nobody joined`, body: "The challenge is off. Try again any time.", groupId: `challenge:${c.id}`,
      });
      continue;
    }
    const checks = await checksOf(env, c.id);
    const weeks: WeekResult[] = [];
    for (let w = 0; w < due; w++) weeks.push(scoreWeek(c.mode, entriesFor(c, members, checks, w)));
    for (let w = c.weeks_told; w < due; w++) {
      const r = weeks[w];
      await env.DB.prepare(
        "INSERT OR IGNORE INTO challenge_result (challenge_id, week, winners, losers, team) VALUES (?1, ?2, ?3, ?4, ?5)",
      ).bind(c.id, w, JSON.stringify(r.winners), JSON.stringify(r.losers), r.team ? 1 : 0).run();
    }
    await env.DB.prepare("UPDATE challenge SET weeks_told = ?2, updated_at = ?3 WHERE id = ?1").bind(c.id, due, now.toISOString()).run();
    const last = due - 1;
    if (due >= c.weeks) {
      const final = scoreFinal(c.mode, inIds(members), weeks, c.team_weeks);
      await env.DB.batch([
        env.DB.prepare("INSERT OR IGNORE INTO challenge_result (challenge_id, week, winners, losers, team) VALUES (?1, ?2, ?3, ?4, ?5)")
          .bind(c.id, c.weeks, JSON.stringify(final.winners), JSON.stringify(final.losers), final.team ? 1 : 0),
        env.DB.prepare("UPDATE challenge SET state = 'done', ended_at = ?2, updated_at = ?2 WHERE id = ?1").bind(c.id, now.toISOString()),
      ]);
      await tellFinal(env, c, members, final, push);
    } else {
      await tellWeek(env, c, members, checks, last, weeks[last], push);
    }
  }
  // Photos nobody kept, 14 days after the end. Cancelled ones went right away.
  const cutoff = new Date(now.getTime() - PHOTO_DAYS * 86_400_000).toISOString();
  await env.DB.prepare(
    `DELETE FROM challenge_photo WHERE kept = 0 AND challenge_id IN
       (SELECT id FROM challenge WHERE state = 'done' AND ended_at <= ?1)`,
  ).bind(cutoff).run();
}

async function names(env: ChallengesEnv, ids: string[]): Promise<string> {
  const list = [];
  for (const id of ids) list.push(await nameOf(env, id));
  return list.length <= 2 ? list.join(" and ") : `${list.slice(0, -1).join(", ")} and ${list.at(-1)}`;
}

/** Monday 9 AM: each person hears how last week went, always with something kind. */
async function tellWeek(
  env: ChallengesEnv, c: ChallengeRow, members: MemberRow[], checks: CheckRow[], week: number, r: WeekResult, push: PushSender,
) {
  const groupId = `challenge:${c.id}`;
  const label = `Week ${week + 1} of ${c.weeks}`;
  for (const m of members.filter((x) => x.status === "in")) {
    const done = doneIn(checks, c, week, m.account_id);
    const kind = done === 0 ? "New week, fresh start." : `You went ${done} ${done === 1 ? "time" : "times"}.`;
    let title: string;
    let body: string;
    if (m.paused_week === week) {
      title = `${c.title}: ${label} done`;
      body = "You paused that one. New week's on.";
    } else if (c.mode === "team") {
      title = r.team ? `${c.title}: the team made week ${week + 1} 🙌` : `${c.title}: ${label} done`;
      body = r.team ? `${kind} Everyone hit their goal.` : `${kind} New week's on, together.`;
    } else if (r.losers.includes(m.account_id)) {
      const by = r.winners.filter((id) => id !== m.account_id);
      title = c.mode === "owe" || !by.length ? `${c.title}: ${label} done` : `${await names(env, by)} took week ${week + 1}`;
      body = `${kind}${c.weekly_stake ? ` ${c.weekly_stake}, that's you.` : ""} New week's on.`;
    } else if (r.losers.length) {
      title = c.mode === "owe" ? `${c.title}: you hit your goal ✓` : `You took week ${week + 1} 🏆`;
      body = c.weekly_stake ? `${await names(env, r.losers)}: ${c.weekly_stake.toLowerCase()}.` : `${kind} Nice.`;
    } else {
      title = `${c.title}: everyone won week ${week + 1}`;
      body = `${kind} Nobody owes anything.`;
    }
    await push(env, [m.account_id], { title, body, groupId });
  }
}

async function tellFinal(env: ChallengesEnv, c: ChallengeRow, members: MemberRow[], r: WeekResult, push: PushSender) {
  const groupId = `challenge:${c.id}`;
  for (const m of members.filter((x) => x.status === "in")) {
    let title: string;
    let body: string;
    if (c.mode === "team") {
      title = r.team ? `${c.title}: you did it together 🎉` : `${c.title} is done`;
      body = r.team ? (c.final_stake ? `${c.final_stake}, earned.` : "Every one of you showed up.") : "Look how far you all came. Rematch?";
    } else if (r.losers.includes(m.account_id)) {
      title = `${c.title} is done`;
      body = `${c.final_stake ? `${c.final_stake}, that's on you.` : "Good game."} Look how far you came. Rematch?`;
    } else if (r.losers.length) {
      title = `You won ${c.title} 🏆`;
      body = c.final_stake ? `${await names(env, r.losers)} owes you: ${c.final_stake.toLowerCase()}.` : "Look how far you came.";
    } else {
      title = `${c.title}: it's a tie 🤝`;
      body = "Nobody owes the big one. Rematch?";
    }
    await push(env, [m.account_id], { title, body, groupId });
  }
}

// MARK: - Routing

export const CHALLENGE_ROUTES: Record<string, Handler> = {
  "POST /v1/challenges": createChallenge,
  "POST /v1/challenges/invite": inviteMore,
  "POST /v1/challenges/answer": answer,
  "POST /v1/challenges/goal": setGoal,
  "POST /v1/challenges/leave": leave,
  "POST /v1/challenges/cancel": cancel,
  "POST /v1/challenges/log": logDay,
  "POST /v1/challenges/pause": pause,
  "POST /v1/challenges/nudge": nudge,
  "POST /v1/challenges/settle": settle,
  "POST /v1/challenges/photo": uploadPhoto,
  "POST /v1/challenges/photos": getPhoto,
  "POST /v1/challenges/react": react,
  "POST /v1/challenges/keep": keep,
};

/** Every route checks the switch first, so nothing answers while challenges are hidden. */
export async function challengeRoute(request: Request, env: ChallengesEnv, accountId: string, path: string): Promise<Response | null> {
  if (request.method === "GET" && path === "/v1/challenges") return listChallenges(env, accountId);
  const handler = CHALLENGE_ROUTES[`${request.method} ${path}`];
  if (!handler) return null;
  if (!(await challengesOn(env, accountId))) return bad("off", 404);
  return handler(request, env, accountId);
}

/** Deleting an account: what they host goes, their check-ins and photos go everywhere. */
export function challengeDeletes(env: { DB: D1Database }, id: string): D1PreparedStatement[] {
  return [
    env.DB.prepare("DELETE FROM challenge_photo WHERE account_id = ?1 OR challenge_id IN (SELECT id FROM challenge WHERE host_id = ?1)").bind(id),
    env.DB.prepare("DELETE FROM challenge_reaction WHERE owner_id = ?1 OR from_id = ?1 OR challenge_id IN (SELECT id FROM challenge WHERE host_id = ?1)").bind(id),
    env.DB.prepare("DELETE FROM challenge_check WHERE account_id = ?1 OR challenge_id IN (SELECT id FROM challenge WHERE host_id = ?1)").bind(id),
    env.DB.prepare("DELETE FROM challenge_settle WHERE account_id = ?1 OR challenge_id IN (SELECT id FROM challenge WHERE host_id = ?1)").bind(id),
    env.DB.prepare("DELETE FROM challenge_result WHERE challenge_id IN (SELECT id FROM challenge WHERE host_id = ?1)").bind(id),
    env.DB.prepare("DELETE FROM challenge_member WHERE account_id = ?1 OR challenge_id IN (SELECT id FROM challenge WHERE host_id = ?1)").bind(id),
    env.DB.prepare("DELETE FROM challenge WHERE host_id = ?1").bind(id),
  ];
}

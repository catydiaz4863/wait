// Shared plans: "Posada 🎄". The host asks a few questions (which day, what time,
// where), everyone votes, then everyone RSVPs. Mocks: section 34.
//
//   GET  /v1/plans                → {plans: [view]}: the ones I host or I'm on   (auth)
//   POST /v1/plans                {id, title, emoji, mode, advance, endsAt, expected, tz,
//                                  questions, fixed?, address?, area?, addressMode?, invite?, link?} (auth)
//   POST /v1/plans/invite         {id, friends: [id]} → only my friends           (auth, host)
//   POST /v1/plans/join           {token} → on the plan by its link               (auth)
//   POST /v1/plans/claim          {token, code} → a guest's votes move to my account (auth)
//   POST /v1/plans/vote           {id, votes: {questionIdx: [optionIdx]}}         (auth)
//   POST /v1/plans/rsvp           {id, rsvp: yes|maybe|no}                        (auth)
//   POST /v1/plans/address        {id} → ask the host for the address              (auth)
//   POST /v1/plans/befriend       {id, who: "a:…"} → a friend request to someone on the plan (auth)
//   POST /v1/plans/leave          {id}                                             (auth)
//   POST /v1/plans/next           {id} → close this round now                      (auth, host)
//   POST /v1/plans/decide         {id, idx?, how: top|top3|pick|options, option?, options?} (auth, host)
//   POST /v1/plans/advance        {id, advance: auto|manual}                       (auth, host)
//   POST /v1/plans/nudge          {id} → 👋 everyone who hasn't voted (manual: 3 in all) (auth, host)
//   POST /v1/plans/nudgehost      {id} → 👋 the host, when it's waiting on them (once a round) (auth, not host)
//   POST /v1/plans/link           {id, on, renew?} → {link}                         (auth, host)
//   POST /v1/plans/remove         {id, who: "a:…"|"g:…"}                            (auth, host)
//   POST /v1/plans/approve        {id, who} → they can see the address              (auth, host)
//   POST /v1/plans/edit           {id, title?, emoji?, address?, area?, addressMode?, winners?, fixed?} (auth, host)
//                                  fixed: {day?, time?, place?: Option | null}: a new day, time or place (58.2)
//   POST /v1/plans/options        {id, idx, add?: [Option], remove?: [optionIdx]} → an open question, votes kept (58.4)
//   POST /v1/plans/restart        {id} → everyone votes again on the same questions (58.1)
//   POST /v1/plans/cancel         {id}                                              (auth, host)
//
// Guests, by the link only (no account, no notifications):
//   GET  /v1/link/<token>          → the poll, or once decided the outcome
//   POST /v1/link/<token>/vote     {name, votes, secret?} → {secret, code}
//   POST /v1/link/<token>/rsvp     {secret, rsvp}
//   POST /v1/link/<token>/address  {secret} → ask for the address
//   POST /v1/link/<token>/me       {code} → {secret}: come back on another browser
//   POST /v1/link/<token>/nudge    {secret} → 👋 the host, when it's waiting on them (once a round)
//
// Rules (agreed with the user):
// - Only the host's friends are invited from the app; anyone else comes by the link,
//   which is off unless the host turns it on, and can't be guessed.
// - Everyone on wait. on the plan sees who voted for what, guests included.
//   Guests see only the poll, or once it's decided, the details: who's going is a count.
// - A round ends when everyone on wait. voted, at its deadline (automatic), or when the
//   host says. A clear win is at least half of "about how many people", with no tie.
//   No clear win: the host decides (go with it, poll the top 3, pick one, new options).
// - Automatic splits the poll's time between the rounds and nudges people who haven't
//   voted halfway through each round (rounds of a day or more, 3 nudges a person).
//   Manual: no round deadlines, the host has 3 nudges.
// - Once decided, RSVP starts from the vote: voted for it → yes, voted for something
//   else → maybe, didn't vote → no answer yet.
// - Only the host hears who RSVPed what and who wants the address.

import { hiddenFor, isBlocked } from "./block";
import { areFriends, cleanName, nameOf, readJson, requestFriend, type FriendsEnv } from "./friends";
import { sendPush, type PushMessage, type PushSender } from "./push";
import { sha256Hex } from "./auth";

export type PlansEnv = FriendsEnv;

type Mode = "once" | "rounds" | "rsvp";
type Advance = "auto" | "manual";
type State = "voting" | "stuck" | "decided" | "cancelled";
type Rsvp = "yes" | "maybe" | "no";
type Kind = "day" | "time" | "place" | "other";
type Option = { label: string; value?: string };

const KINDS: Kind[] = ["day", "time", "place", "other"];
const KIND_EMOJI: Record<Kind, string> = { day: "📅", time: "⏰", place: "📍", other: "🗳" };
const KIND_PLURAL: Record<Kind, string> = { day: "days", time: "times", place: "places", other: "options" };
const RSVPS: Rsvp[] = ["yes", "maybe", "no"];

export const MAX_QUESTIONS = 4;
export const MAX_OPTIONS = 12;
/** 👋 the host can send in manual, and each person can get in automatic. */
export const MAX_NUDGES = 3;
/** Very high, never shown: so a link can't be flooded. */
export const MAX_GUESTS = 300;
const MAX_MEMBERS = 300;
const MAX_OPEN_HOSTED = 20;
/** Wrong guest codes tried on one plan in an hour, so codes can't be guessed. */
export const CODE_TRIES_PER_HOUR = 20;
const HOUR = 3_600_000;
const DAY = 24 * HOUR;
/** O1: the server keeps a plan's votes and guests until this long after its day. People's
 *  calendars keep it for good: the phone never removes a plan just because it's gone here. */
const KEEP_DAYS = 90;
/** O4: a vote waiting on the host this long nudges the host (once a round). */
export const STALE_DAYS = 3;

type PlanRow = {
  id: string; host_id: string; title: string; emoji: string; mode: Mode; advance: Advance; state: State;
  round: number; round_started_at: string | null; round_ends_at: string | null; starts_at: string; ends_at: string | null;
  expected: number; tz: string; fixed: string; address: string | null; area: string | null;
  address_mode: "everyone" | "approve"; link_token: string | null; host_nudges: number; told: string;
  code_tries: number; code_tries_hour: string | null; version: number; created_at: string; updated_at: string;
  last_change?: string | null;
};
/** 58.3: the last change to the day or time, shown in the plan until it's old news. */
type Change = { by: string; what: "day" | "time" | "when"; from: string; to: string; at: string };
type QuestionRow = { plan_id: string; idx: number; kind: Kind; text: string; options: string; winner: number | null };
type MemberRow = {
  plan_id: string; account_id: string; via: string; rsvp: Rsvp | null; address_ok: number;
  wants_address: number; nudged: number; removed: number; added_at: string; name: string | null;
  old_rsvp?: Rsvp | null;
};
type GuestRow = {
  id: string; plan_id: string; name: string; code: string; rsvp: Rsvp | null; address_ok: number;
  wants_address: number; created_at: string;
};
type VoteRow = { idx: number; voter: string; picks: string };

type Loaded = {
  plan: PlanRow; questions: (QuestionRow & { opts: Option[] })[]; members: MemberRow[]; guests: GuestRow[];
  votes: Map<number, Map<string, number[]>>;
};

// MARK: - Parsing

function clean(text: unknown, max: number): string | null {
  if (typeof text !== "string") return null;
  const value = text.replace(/[\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim();
  return value.length >= 1 && value.length <= max ? value : null;
}

function validTz(tz: unknown): string {
  if (typeof tz !== "string" || tz.length > 64) return "UTC";
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: tz });
    return tz;
  } catch {
    return "UTC";
  }
}

function parseOptions(raw: unknown): Option[] | null {
  if (!Array.isArray(raw) || raw.length < 2 || raw.length > MAX_OPTIONS) return null;
  const out: Option[] = [];
  for (const o of raw) {
    const label = clean((o as Option)?.label, 60);
    if (!label) return null;
    const value = (o as Option)?.value === undefined ? undefined : clean((o as Option).value, 100);
    if (value === null) return null;
    out.push(value ? { label, value } : { label });
  }
  return out;
}

function parseOption(raw: unknown): Option | null {
  const label = clean((raw as Option)?.label, 60);
  if (!label) return null;
  const value = (raw as Option)?.value === undefined ? undefined : clean((raw as Option).value, 100);
  if (value === null) return null;
  return value ? { label, value } : { label };
}

export type NewPlan = {
  id: string; title: string; emoji: string; mode: Mode; advance: Advance; endsAt: string | null; expected: number;
  tz: string; questions: { kind: Kind; text: string; options: Option[] }[]; fixed: Partial<Record<Kind, Option>>;
  address: string | null; area: string | null; addressMode: "everyone" | "approve"; invite: string[]; link: boolean;
};

export function parsePlan(body: unknown, now = new Date()): NewPlan | null {
  if (!body || typeof body !== "object") return null;
  const b = body as Record<string, unknown>;
  if (typeof b.id !== "string" || !/^[A-Za-z0-9-]{8,64}$/.test(b.id)) return null;
  const title = clean(b.title, 80);
  if (!title) return null;
  const emoji = typeof b.emoji === "string" ? [...b.emoji.trim()].slice(0, 4).join("") : "";
  const mode = (["once", "rounds", "rsvp"] as Mode[]).includes(b.mode as Mode) ? (b.mode as Mode) : null;
  if (!mode) return null;
  const advance: Advance = b.advance === "manual" ? "manual" : "auto";
  const questions: NewPlan["questions"] = [];
  if (mode !== "rsvp") {
    if (!Array.isArray(b.questions) || b.questions.length < 1 || b.questions.length > MAX_QUESTIONS) return null;
    for (const q of b.questions as Record<string, unknown>[]) {
      const kind = KINDS.includes(q?.kind as Kind) ? (q.kind as Kind) : null;
      const text = clean(q?.text, 80);
      const options = parseOptions(q?.options);
      if (!kind || !text || !options) return null;
      questions.push({ kind, text, options });
    }
  }
  let endsAt: string | null = null;
  if (mode !== "rsvp") {
    if (typeof b.endsAt !== "string" || Number.isNaN(Date.parse(b.endsAt))) return null;
    const ends = Date.parse(b.endsAt);
    if (ends < now.getTime() + HOUR || ends > now.getTime() + 60 * DAY) return null;
    endsAt = new Date(ends).toISOString();
  }
  const expected = typeof b.expected === "number" && Number.isInteger(b.expected) ? b.expected : 0;
  if (mode !== "rsvp" && (expected < 2 || expected > 500)) return null;
  const fixed: NewPlan["fixed"] = {};
  if (b.fixed && typeof b.fixed === "object") {
    for (const kind of KINDS) {
      const raw = (b.fixed as Record<string, unknown>)[kind];
      if (raw === undefined) continue;
      const option = parseOption(raw);
      if (!option) return null;
      fixed[kind] = option;
    }
  }
  if (mode === "rsvp" && !fixed.day) return null;
  const address = b.address === undefined || b.address === null ? null : clean(b.address, 200);
  const area = b.area === undefined || b.area === null ? null : clean(b.area, 60);
  if (address === null && b.address) return null;
  const invite = Array.isArray(b.invite) ? b.invite.filter((x): x is string => typeof x === "string").slice(0, 100) : [];
  return {
    id: b.id, title, emoji, mode, advance, endsAt, expected: Math.max(expected, 2), tz: validTz(b.tz), questions, fixed,
    address, area, addressMode: b.addressMode === "everyone" ? "everyone" : "approve", invite, link: b.link === true,
  };
}

// MARK: - Loading and the view

async function load(env: PlansEnv, id: string): Promise<Loaded | null> {
  const plan = await env.DB.prepare("SELECT * FROM plan WHERE id = ?1").bind(id).first<PlanRow>();
  if (!plan) return null;
  const questions = (await env.DB.prepare("SELECT * FROM plan_question WHERE plan_id = ?1 ORDER BY idx").bind(id)
    .all<QuestionRow>()).results.map((q) => ({ ...q, opts: JSON.parse(q.options) as Option[] }));
  const members = (await env.DB.prepare(
    `SELECT m.*, a.name FROM plan_member m LEFT JOIN account a ON a.id = m.account_id
     WHERE m.plan_id = ?1 AND m.removed = 0 ORDER BY m.via = 'host' DESC, m.added_at, m.rowid`,
  ).bind(id).all<MemberRow>()).results;
  const guests = (await env.DB.prepare("SELECT * FROM plan_guest WHERE plan_id = ?1 ORDER BY created_at").bind(id)
    .all<GuestRow>()).results;
  const votes = new Map<number, Map<string, number[]>>();
  for (const v of (await env.DB.prepare("SELECT idx, voter, picks FROM plan_vote WHERE plan_id = ?1").bind(id).all<VoteRow>()).results) {
    if (!votes.has(v.idx)) votes.set(v.idx, new Map());
    votes.get(v.idx)!.set(v.voter, JSON.parse(v.picks));
  }
  return { plan, questions, members, guests, votes };
}

function roundsOf(p: Loaded): number {
  return p.plan.mode === "rounds" ? p.questions.length : p.plan.mode === "once" ? 1 : 0;
}

/** The questions people can vote on right now. */
function openIdx(p: Loaded): number[] {
  if (p.plan.state !== "voting") return [];
  if (p.plan.mode === "once") return p.questions.filter((q) => q.winner === null).map((q) => q.idx);
  if (p.plan.mode === "rounds") return p.questions[p.plan.round] ? [p.plan.round] : [];
  return [];
}

/** The decided details: what was fixed, plus each winner. */
function final(p: Loaded): Partial<Record<Kind, Option>> {
  const out: Partial<Record<Kind, Option>> = { ...(JSON.parse(p.plan.fixed) as Partial<Record<Kind, Option>>) };
  for (const q of p.questions) if (q.winner !== null && q.opts[q.winner] && !out[q.kind]) out[q.kind] = q.opts[q.winner];
  return out;
}

function summary(p: Loaded): string {
  const f = final(p);
  return [f.day?.label, f.time?.label, f.place?.label].filter(Boolean).join(" · ");
}

function titleOf(plan: PlanRow): string {
  return plan.emoji ? `${plan.title} ${plan.emoji}` : plan.title;
}

const voterOf = (accountId: string) => `a:${accountId}`;

async function canSeeAddress(env: PlansEnv, p: Loaded, accountId: string): Promise<boolean> {
  if (accountId === p.plan.host_id || p.plan.address_mode === "everyone") return true;
  if (p.members.find((m) => m.account_id === accountId)?.address_ok) return true;
  return areFriends(env, p.plan.host_id, accountId);
}

/** O9: "Cat" and "Cat" on one plan get a faded "#1234" each, the same everywhere for that person. */
export function nameTag(id: string): string {
  let hash = 2166136261;
  for (let i = 0; i < id.length; i++) hash = Math.imul(hash ^ id.charCodeAt(i), 16777619);
  return `#${String((hash >>> 0) % 10000).padStart(4, "0")}`;
}

function withTags<T extends { id: string; accountId: string | null; name: string }>(people: T[]): (T & { tag?: string })[] {
  const count = new Map<string, number>();
  const key = (name: string) => name.trim().split(/\s+/)[0]?.toLocaleLowerCase() ?? "";
  for (const person of people) count.set(key(person.name), (count.get(key(person.name)) ?? 0) + 1);
  return people.map((person) => (count.get(key(person.name)) ?? 0) > 1 ? { ...person, tag: nameTag(person.accountId ?? person.id) } : person);
}

async function view(env: PlansEnv, loaded: Loaded, accountId: string) {
  // Someone I blocked (or who blocked me) isn't shown on a third friend's plan (B1).
  const hidden = await hiddenFor(env, accountId);
  const p = hidden.size === 0 ? loaded : {
    ...loaded,
    members: loaded.members.filter((m) => m.account_id === loaded.plan.host_id || !hidden.has(m.account_id)),
    votes: new Map([...loaded.votes.entries()].map(([idx, votes]) =>
      [idx, new Map([...votes.entries()].filter(([voter]) => !voter.startsWith("a:") || !hidden.has(voter.slice(2))))])),
  };
  const isHost = accountId === p.plan.host_id;
  const open = new Set(openIdx(p));
  const votedAny = (voter: string) => [...p.votes.values()].some((m) => m.has(voter));
  const votedOpen = (voter: string) => [...open].every((i) => p.votes.get(i)?.has(voter));
  const flags = told(p.plan);
  const people = withTags([
    ...p.members.map((m) => ({
      id: voterOf(m.account_id), accountId: m.account_id, name: m.name ?? "Someone", guest: false, host: m.via === "host",
      rsvp: m.rsvp, voted: open.size > 0 ? votedOpen(voterOf(m.account_id)) : votedAny(voterOf(m.account_id)),
      // 45: tapped "On my way". Only while still going; the phone hides it once the plan starts.
      onTheWay: m.rsvp === "yes" && flags[onTheWayKey(m.account_id)] === 1,
      ...(isHost ? { wantsAddress: m.wants_address === 1, addressOk: m.address_ok === 1 } : {}),
    })),
    ...p.guests.map((g) => ({
      id: `g:${g.id}`, accountId: null, name: g.name, guest: true, host: false, rsvp: g.rsvp,
      voted: open.size > 0 ? votedOpen(`g:${g.id}`) : votedAny(`g:${g.id}`),
      ...(isHost ? { wantsAddress: g.wants_address === 1, addressOk: g.address_ok === 1 } : {}),
    })),
  ]);
  const me = p.members.find((m) => m.account_id === accountId);
  const seeAddress = await canSeeAddress(env, p, accountId);
  return {
    id: p.plan.id, title: p.plan.title, emoji: p.plan.emoji, mode: p.plan.mode, advance: p.plan.advance,
    state: p.plan.state, round: p.plan.round, rounds: roundsOf(p), startsAt: p.plan.starts_at, endsAt: p.plan.ends_at,
    roundStartedAt: p.plan.round_started_at, roundEndsAt: p.plan.round_ends_at, expected: p.plan.expected, tz: p.plan.tz,
    host: { id: p.plan.host_id, name: await nameOf(env, p.plan.host_id) }, isHost,
    questions: p.questions.map((q) => ({
      idx: q.idx, kind: q.kind, text: q.text, winner: q.winner, open: open.has(q.idx),
      options: q.opts.map((o, i) => ({
        ...o, voters: [...(p.votes.get(q.idx) ?? new Map()).entries()].filter(([, picks]) => picks.includes(i)).map(([v]) => v),
      })),
    })),
    fixed: JSON.parse(p.plan.fixed), final: final(p), people,
    change: p.plan.last_change ? (JSON.parse(p.plan.last_change) as Change) : null,
    address: seeAddress ? p.plan.address : null, area: p.plan.area,
    ...(isHost ? {
      addressMode: p.plan.address_mode, link: p.plan.link_token, nudgesLeft: Math.max(0, MAX_NUDGES - p.plan.host_nudges),
    } : {}),
    me: {
      rsvp: me?.rsvp ?? null, oldRsvp: me?.old_rsvp ?? null, askedAddress: me?.wants_address === 1, canSeeAddress: seeAddress,
      canNudgeHost: !isHost && waitingOnHost(p) && !flags[hostNudgeKey(p, voterOf(accountId))],
      votes: Object.fromEntries([...p.votes.entries()].filter(([, m]) => m.has(voterOf(accountId)))
        .map(([i, m]) => [i, m.get(voterOf(accountId))])),
    },
  };
}

/** What a guest sees by the link: no names, no counts while voting. */
function guestView(p: Loaded, hostName: string, guest: GuestRow | null) {
  const decided = p.plan.state === "decided";
  const open = new Set(openIdx(p));
  const seeAddress = p.plan.address_mode === "everyone" || guest?.address_ok === 1;
  return {
    title: p.plan.title, emoji: p.plan.emoji, host: hostName, state: p.plan.state, mode: p.plan.mode,
    endsAt: p.plan.advance === "auto" ? p.plan.round_ends_at ?? p.plan.ends_at : p.plan.ends_at,
    questions: p.questions.filter((q) => open.has(q.idx))
      .map((q) => ({ idx: q.idx, kind: q.kind, text: q.text, options: q.opts.map((o) => o.label) })),
    final: decided ? final(p) : null,
    address: decided && seeAddress ? p.plan.address : null, area: decided ? p.plan.area : null,
    going: decided ? p.members.filter((m) => m.rsvp === "yes").length + p.guests.filter((g) => g.rsvp === "yes").length : null,
    me: guest ? {
      name: guest.name, code: guest.code, rsvp: guest.rsvp, askedAddress: guest.wants_address === 1,
      canNudgeHost: waitingOnHost(p) && !told(p.plan)[hostNudgeKey(p, `g:${guest.id}`)],
      votes: Object.fromEntries([...p.votes.entries()].filter(([, m]) => m.has(`g:${guest.id}`))
        .map(([i, m]) => [i, m.get(`g:${guest.id}`)])),
    } : null,
  };
}

// MARK: - Changing a plan safely

/** Claims the plan for one change: false if something else changed it first. */
async function claim(env: PlansEnv, plan: PlanRow, now: Date, set = "", ...args: unknown[]): Promise<boolean> {
  const extra = set ? `, ${set}` : "";
  const result = await env.DB.prepare(
    `UPDATE plan SET version = version + 1, updated_at = ?1${extra} WHERE id = ?2 AND version = ?3`,
  ).bind(now.toISOString(), plan.id, plan.version, ...args).run();
  if ((result.meta?.changes ?? 0) === 0) return false;
  plan.version += 1;
  return true;
}

function told(plan: PlanRow): Record<string, number> {
  return JSON.parse(plan.told) as Record<string, number>;
}

async function markTold(env: PlansEnv, plan: PlanRow, key: string): Promise<boolean> {
  const flags = told(plan);
  if (flags[key]) return false;
  flags[key] = 1;
  const result = await env.DB.prepare("UPDATE plan SET told = ?1 WHERE id = ?2 AND told = ?3")
    .bind(JSON.stringify(flags), plan.id, plan.told).run();
  if ((result.meta?.changes ?? 0) === 0) return false;
  plan.told = JSON.stringify(flags);
  return true;
}

function tally(p: Loaded, idx: number): number[] {
  const q = p.questions.find((x) => x.idx === idx)!;
  const counts = q.opts.map(() => 0);
  for (const picks of (p.votes.get(idx) ?? new Map()).values()) for (const i of picks) if (i < counts.length) counts[i] += 1;
  return counts;
}

/** The option with the most votes, and whether it's a clear win. */
export function leader(counts: number[], expected: number): { top: number | null; clear: boolean } {
  const most = Math.max(0, ...counts);
  if (most === 0) return { top: null, clear: false };
  const top = counts.indexOf(most);
  const tie = counts.filter((c) => c === most).length > 1;
  return { top, clear: !tie && most >= Math.ceil(expected / 2) };
}

function others(p: Loaded, except: string | null): string[] {
  return p.members.filter((m) => m.account_id !== except).map((m) => m.account_id);
}

function weekday(iso: string, tz: string): string {
  return new Intl.DateTimeFormat("en-US", { weekday: "short", timeZone: tz }).format(new Date(iso));
}

function questionLine(p: Loaded, idx: number): string {
  const q = p.questions.find((x) => x.idx === idx)!;
  const by = p.plan.advance === "auto" && p.plan.round_ends_at ? ` Vote by ${weekday(p.plan.round_ends_at, p.plan.tz)}.` : "";
  return `${KIND_EMOJI[q.kind]} ${q.text}${by}`;
}

function hostFrom(p: Loaded, hostName: string): PushMessage["from"] {
  return { id: p.plan.host_id, name: hostName };
}

/** When a round ends at its deadline in automatic: the poll's time left, split between the rounds left. */
function nextRoundEnd(p: Loaded, now: Date, roundsLeft: number): string | null {
  if (p.plan.advance !== "auto" || !p.plan.ends_at || roundsLeft <= 0) return null;
  const left = Date.parse(p.plan.ends_at) - now.getTime();
  // Out of time: each round left still gets a day.
  const length = Math.max(left / roundsLeft, DAY);
  return new Date(now.getTime() + length).toISOString();
}

/**
 * Closes the open round: clear wins are decided, and then the next round opens, or
 * the plan is decided. No clear win: the host decides. `actor` is who did it (no push to them).
 */
async function closeRound(env: PlansEnv, p: Loaded, now: Date, actor: string | null, push: PushSender): Promise<void> {
  const open = openIdx(p);
  if (open.length === 0) return;
  const winners = new Map<number, number>();
  let stuck = false;
  for (const idx of open) {
    const { top, clear } = leader(tally(p, idx), p.plan.expected);
    if (clear && top !== null) winners.set(idx, top);
    else stuck = true;
  }
  if (stuck) {
    if (!(await claim(env, p.plan, now, "state = 'stuck', round_ends_at = NULL"))) return;
    p.plan.state = "stuck";
  } else if (!(await claim(env, p.plan, now))) {
    return;
  }
  for (const [idx, w] of winners) {
    await env.DB.prepare("UPDATE plan_question SET winner = ?1 WHERE plan_id = ?2 AND idx = ?3").bind(w, p.plan.id, idx).run();
    p.questions.find((q) => q.idx === idx)!.winner = w;
  }
  if (stuck) {
    if (actor !== p.plan.host_id) {
      const unclear = open.find((i) => !winners.has(i))!;
      const counts = tally(p, unclear);
      const { top } = leader(counts, p.plan.expected);
      const q = p.questions.find((x) => x.idx === unclear)!;
      await push(env, [p.plan.host_id], {
        title: `🤔 ${p.plan.title} · no clear winner`,
        body: top === null ? "Nobody voted yet. Pick what's next." : `${q.opts[top].label} has ${counts[top]} of ~${p.plan.expected}. Pick what's next.`,
        planId: p.plan.id,
      });
    }
    return;
  }
  await afterWinners(env, p, now, actor, push);
}

/** Every open question has its winner: the next round, or decided. */
async function afterWinners(env: PlansEnv, p: Loaded, now: Date, actor: string | null, push: PushSender): Promise<void> {
  const hostName = await nameOf(env, p.plan.host_id);
  const next = p.plan.mode === "rounds" ? p.questions.find((q) => q.idx > p.plan.round && q.winner === null) : undefined;
  if (next) {
    const ends = nextRoundEnd(p, now, p.questions.filter((q) => q.idx >= next.idx && q.winner === null).length);
    const at = now.toISOString();
    await env.DB.prepare("UPDATE plan SET state = 'voting', round = ?1, round_started_at = ?2, round_ends_at = ?3 WHERE id = ?4")
      .bind(next.idx, at, ends, p.plan.id).run();
    const closed = p.questions.find((q) => q.idx === p.plan.round);
    Object.assign(p.plan, { state: "voting", round: next.idx, round_started_at: at, round_ends_at: ends });
    await push(env, others(p, p.plan.host_id), {
      title: `🗳 ${p.plan.title} · round ${next.idx + 1} is in!`, body: questionLine(p, next.idx),
      planId: p.plan.id, from: hostFrom(p, hostName),
    });
    if (actor !== p.plan.host_id && closed && closed.winner !== null) {
      await push(env, [p.plan.host_id], {
        title: `✅ ${p.plan.title} · ${closed.opts[closed.winner].label} won`,
        body: `Round ${next.idx + 1} started: ${questionLine(p, next.idx)}`, planId: p.plan.id,
      });
    }
    return;
  }
  await decide(env, p, now, actor, push, hostName);
}

/** Decided: RSVPs start from the votes, and everyone hears. */
async function decide(env: PlansEnv, p: Loaded, now: Date, actor: string | null, push: PushSender, hostName: string) {
  await env.DB.prepare("UPDATE plan SET state = 'decided', round_ends_at = NULL WHERE id = ?1").bind(p.plan.id).run();
  p.plan.state = "decided";
  const start = (voter: string): Rsvp | null => {
    let voted = false;
    let all = true;
    for (const q of p.questions) {
      const picks = p.votes.get(q.idx)?.get(voter);
      if (!picks) continue;
      voted = true;
      if (q.winner === null || !picks.includes(q.winner)) all = false;
    }
    return voted ? (all ? "yes" : "maybe") : null;
  };
  for (const m of p.members) {
    const rsvp = m.rsvp ?? start(voterOf(m.account_id));
    if (rsvp && !m.rsvp) {
      await env.DB.prepare("UPDATE plan_member SET rsvp = ?1 WHERE plan_id = ?2 AND account_id = ?3").bind(rsvp, p.plan.id, m.account_id).run();
      m.rsvp = rsvp;
    }
  }
  for (const g of p.guests) {
    const rsvp = g.rsvp ?? start(`g:${g.id}`);
    if (rsvp && !g.rsvp) {
      await env.DB.prepare("UPDATE plan_guest SET rsvp = ?1 WHERE id = ?2").bind(rsvp, g.id).run();
      g.rsvp = rsvp;
    }
  }
  await push(env, others(p, actor), {
    title: `🎉 ${p.plan.title} is happening!`, body: `${summary(p)} · RSVP now`, planId: p.plan.id,
    ...(actor === p.plan.host_id ? { from: hostFrom(p, hostName) } : {}),
  });
}

/** Everyone on wait. (besides the host) voted on what's open. */
function everyoneVoted(p: Loaded): boolean {
  const open = openIdx(p);
  const voters = p.members.filter((m) => m.account_id !== p.plan.host_id);
  return open.length > 0 && voters.length > 0 && voters.every((m) => open.every((i) => p.votes.get(i)?.has(voterOf(m.account_id))));
}

async function afterVote(env: PlansEnv, p: Loaded, now: Date, actor: string, push: PushSender) {
  if (!everyoneVoted(p)) return;
  if (p.plan.advance === "auto") {
    await closeRound(env, p, now, actor, push);
    return;
  }
  if (await markTold(env, p.plan, `all:${p.plan.round}:${p.questions.filter((q) => q.winner !== null).length}`)) {
    const idx = openIdx(p)[0];
    const { top } = leader(tally(p, idx), p.plan.expected);
    const q = p.questions.find((x) => x.idx === idx)!;
    const nextQ = p.plan.mode === "rounds" ? p.questions.find((x) => x.idx > idx) : undefined;
    const lead = top === null ? "" : `${q.opts[top].label} is winning. `;
    await push(env, [p.plan.host_id], {
      title: `🙌 ${p.plan.title} · everyone voted`,
      body: nextQ ? `${lead}Move on to ${KIND_EMOJI[nextQ.kind]} ${nextQ.text}` : `${lead}Ready to decide?`,
      planId: p.plan.id, category: "PLAN_NEXT",
    });
  }
}

// MARK: - Routes (app)

type Handler = (request: Request, env: PlansEnv, accountId: string, push?: PushSender, now?: Date) => Promise<Response>;

const bad = () => Response.json({ error: "bad_request" }, { status: 400 });
const notFound = () => Response.json({ error: "not_found" }, { status: 404 });
const tooLate = (state: string) => Response.json({ error: "too_late", state }, { status: 409 });

async function body(request: Request): Promise<Record<string, unknown> | null> {
  const value = await readJson(request);
  return value && typeof value === "object" ? (value as Record<string, unknown>) : null;
}

/** Loads a plan I'm on (not removed). */
async function mine(env: PlansEnv, id: unknown, accountId: string): Promise<Loaded | null> {
  if (typeof id !== "string") return null;
  const p = await load(env, id);
  if (!p || !p.members.some((m) => m.account_id === accountId)) return null;
  return p;
}

async function hosted(env: PlansEnv, id: unknown, accountId: string): Promise<Loaded | null> {
  const p = await mine(env, id, accountId);
  return p && p.plan.host_id === accountId ? p : null;
}

function makeToken(bytes = 16): string {
  const raw = crypto.getRandomValues(new Uint8Array(bytes));
  let binary = "";
  for (const byte of raw) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export async function listPlans(env: PlansEnv, accountId: string): Promise<Response> {
  const ids = await env.DB.prepare("SELECT plan_id FROM plan_member WHERE account_id = ?1 AND removed = 0 ORDER BY added_at DESC LIMIT 100")
    .bind(accountId).all<{ plan_id: string }>();
  const plans = [];
  for (const { plan_id } of ids.results) {
    const p = await load(env, plan_id);
    if (p) plans.push(await view(env, p, accountId));
  }
  // Taken off because we parted ways (block.ts): these leave my calendar too.
  const gone = await env.DB.prepare("SELECT plan_id FROM plan_member WHERE account_id = ?1 AND removed = 2 ORDER BY added_at DESC LIMIT 100")
    .bind(accountId).all<{ plan_id: string }>();
  return Response.json({ plans, gone: gone.results.map((row) => row.plan_id) });
}

export const createPlan: Handler = async (request, env, accountId, push = sendPush, now = new Date()) => {
  const plan = parsePlan(await readJson(request), now);
  if (!plan) return bad();
  const existing = await env.DB.prepare("SELECT host_id FROM plan WHERE id = ?1").bind(plan.id).first<string>("host_id");
  if (existing) {
    // A retry: same answer. Someone else's id: no.
    if (existing !== accountId) return bad();
    return Response.json({ plan: await view(env, (await load(env, plan.id))!, accountId) });
  }
  const open = await env.DB.prepare("SELECT COUNT(*) AS n FROM plan WHERE host_id = ?1 AND state IN ('voting', 'stuck', 'decided')")
    .bind(accountId).first<number>("n");
  if ((open ?? 0) >= MAX_OPEN_HOSTED) return Response.json({ error: "too_many" }, { status: 429 });
  const at = now.toISOString();
  const rounds = plan.mode === "rounds" ? plan.questions.length : 1;
  const state: State = plan.mode === "rsvp" ? "decided" : "voting";
  const roundEnds = plan.mode === "rsvp" || plan.advance === "manual" || !plan.endsAt ? null
    : new Date(now.getTime() + (Date.parse(plan.endsAt) - now.getTime()) / rounds).toISOString();
  const statements = [
    env.DB.prepare(
      `INSERT INTO plan (id, host_id, title, emoji, mode, advance, state, round, round_started_at, round_ends_at, starts_at,
         ends_at, expected, tz, fixed, address, area, address_mode, link_token, created_at, updated_at)
       VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, 0, ?8, ?9, ?8, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?8, ?8)`,
    ).bind(plan.id, accountId, plan.title, plan.emoji, plan.mode, plan.advance, state, at, roundEnds, plan.endsAt,
      plan.expected, plan.tz, JSON.stringify(plan.fixed), plan.address, plan.area, plan.addressMode, plan.link ? makeToken() : null),
    env.DB.prepare("INSERT INTO plan_member (plan_id, account_id, via, rsvp, added_at) VALUES (?1, ?2, 'host', ?3, ?4)")
      .bind(plan.id, accountId, plan.mode === "rsvp" ? "yes" : null, at),
    ...plan.questions.map((q, idx) => env.DB.prepare(
      "INSERT INTO plan_question (plan_id, idx, kind, text, options) VALUES (?1, ?2, ?3, ?4, ?5)",
    ).bind(plan.id, idx, q.kind, q.text, JSON.stringify(q.options))),
  ];
  await env.DB.batch(statements);
  if (plan.invite.length > 0) await invite(env, plan.id, accountId, plan.invite, push, now);
  return Response.json({ plan: await view(env, (await load(env, plan.id))!, accountId) });
};

/** Adds my friends to my plan, and tells them. Returns who was added. */
async function invite(env: PlansEnv, planId: string, host: string, ids: string[], push: PushSender, now: Date): Promise<string[]> {
  const p = (await load(env, planId))!;
  const added: string[] = [];
  const count = p.members.length;
  for (const id of [...new Set(ids)]) {
    if (id === host || count + added.length >= MAX_MEMBERS) continue;
    if (!(await areFriends(env, host, id)) || (await isBlocked(env, host, id))) continue;
    const result = await env.DB.prepare(
      `INSERT INTO plan_member (plan_id, account_id, via, added_at) VALUES (?1, ?2, 'invite', ?3)
       ON CONFLICT (plan_id, account_id) DO UPDATE SET removed = 0, via = 'invite' WHERE plan_member.removed <> 0`,
    ).bind(planId, id, now.toISOString()).run();
    if ((result.meta?.changes ?? 0) > 0) added.push(id);
  }
  if (added.length === 0) return added;
  const hostName = await nameOf(env, host);
  const open = openIdx(p);
  await push(env, added, p.plan.state === "decided"
    ? { title: `📅 ${hostName} invited you: ${titleOf(p.plan)}`, body: `${summary(p)} · RSVP now`, planId, from: hostFrom(p, hostName) }
    : {
      title: `🗳 ${hostName} started a poll: ${titleOf(p.plan)}`,
      body: open.length === 1 ? questionLine(p, open[0]) : "Tap all that work.", planId, from: hostFrom(p, hostName),
    });
  return added;
}

export const invitePlan: Handler = async (request, env, accountId, push = sendPush, now = new Date()) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  if (!p || !Array.isArray(b?.friends)) return p ? bad() : notFound();
  if (p.plan.state === "cancelled") return tooLate(p.plan.state);
  const ids = (b!.friends as unknown[]).filter((x): x is string => typeof x === "string").slice(0, 100);
  const added = await invite(env, p.plan.id, accountId, ids, push, now);
  return Response.json({ added, plan: await view(env, (await load(env, p.plan.id))!, accountId) });
};

async function byToken(env: PlansEnv, token: unknown): Promise<Loaded | null> {
  if (typeof token !== "string" || !/^[A-Za-z0-9_-]{16,40}$/.test(token)) return null;
  const id = await env.DB.prepare("SELECT id FROM plan WHERE link_token = ?1").bind(token).first<string>("id");
  return id ? load(env, id) : null;
}

export const joinPlan: Handler = async (request, env, accountId, _push, now = new Date()) => {
  const b = await body(request);
  const p = await byToken(env, b?.token);
  if (!p || p.plan.state === "cancelled") return notFound();
  if (await isBlocked(env, p.plan.host_id, accountId)) return notFound();
  const row = await env.DB.prepare("SELECT removed FROM plan_member WHERE plan_id = ?1 AND account_id = ?2")
    .bind(p.plan.id, accountId).first<number>("removed");
  if (row === 1) return notFound();
  if (row === null) {
    if (p.members.length >= MAX_MEMBERS) return Response.json({ error: "full" }, { status: 409 });
    await env.DB.prepare("INSERT INTO plan_member (plan_id, account_id, via, added_at) VALUES (?1, ?2, 'link', ?3)")
      .bind(p.plan.id, accountId, now.toISOString()).run();
  }
  return Response.json({ plan: await view(env, (await load(env, p.plan.id))!, accountId) });
};

/** Too many wrong codes on this plan this hour? Counts this try. */
async function codeTry(env: PlansEnv, plan: PlanRow, now: Date): Promise<boolean> {
  const hour = now.toISOString().slice(0, 13);
  const tries = plan.code_tries_hour === hour ? plan.code_tries : 0;
  if (tries >= CODE_TRIES_PER_HOUR) return false;
  await env.DB.prepare("UPDATE plan SET code_tries = ?1, code_tries_hour = ?2 WHERE id = ?3").bind(tries + 1, hour, plan.id).run();
  return true;
}

function normalGuestCode(code: unknown): string | null {
  if (typeof code !== "string") return null;
  const m = code.toUpperCase().replace(/[^A-Z0-9]/g, "").match(/^([A-Z]{1,3})(\d{4})$/);
  return m ? `${m[1]}-${m[2]}` : null;
}

/** A guest who got the app: their votes and RSVP move to my account. */
export const claimGuest: Handler = async (request, env, accountId, _push, now = new Date()) => {
  const b = await body(request);
  const p = await byToken(env, b?.token);
  const code = normalGuestCode(b?.code);
  if (!p || !code || p.plan.state === "cancelled") return notFound();
  if (!(await codeTry(env, p.plan, now))) return Response.json({ error: "too_many" }, { status: 429 });
  const guest = p.guests.find((g) => g.code === code);
  if (!guest || (await isBlocked(env, p.plan.host_id, accountId))) return notFound();
  const row = await env.DB.prepare("SELECT removed FROM plan_member WHERE plan_id = ?1 AND account_id = ?2")
    .bind(p.plan.id, accountId).first<number>("removed");
  if (row === 1) return notFound();
  const me = voterOf(accountId);
  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO plan_member (plan_id, account_id, via, rsvp, address_ok, wants_address, added_at)
       VALUES (?1, ?2, 'link', ?3, ?4, ?5, ?6) ON CONFLICT (plan_id, account_id) DO UPDATE SET
         rsvp = COALESCE(plan_member.rsvp, excluded.rsvp), address_ok = MAX(plan_member.address_ok, excluded.address_ok)`,
    ).bind(p.plan.id, accountId, guest.rsvp, guest.address_ok, guest.wants_address, now.toISOString()),
    // My own votes win; theirs fill in the rest.
    env.DB.prepare(
      `UPDATE OR IGNORE plan_vote SET voter = ?1 WHERE plan_id = ?2 AND voter = ?3`,
    ).bind(me, p.plan.id, `g:${guest.id}`),
    env.DB.prepare("DELETE FROM plan_vote WHERE plan_id = ?1 AND voter = ?2").bind(p.plan.id, `g:${guest.id}`),
    env.DB.prepare("DELETE FROM plan_guest WHERE id = ?1").bind(guest.id),
  ]);
  return Response.json({ plan: await view(env, (await load(env, p.plan.id))!, accountId) });
};

/** {questionIdx: [optionIdx]} for the open questions only. */
function parseVotes(raw: unknown, p: Loaded): Map<number, number[]> | null {
  if (!raw || typeof raw !== "object") return null;
  const open = new Set(openIdx(p));
  const out = new Map<number, number[]>();
  for (const [key, picks] of Object.entries(raw as Record<string, unknown>)) {
    const idx = Number(key);
    const q = p.questions.find((x) => x.idx === idx);
    if (!q || !open.has(idx) || !Array.isArray(picks)) return null;
    const clean = [...new Set(picks)].filter((i): i is number => Number.isInteger(i) && i >= 0 && i < q.opts.length);
    if (clean.length !== picks.length) return null;
    out.set(idx, clean.sort((a, b) => a - b));
  }
  return out.size > 0 ? out : null;
}

async function saveVotes(env: PlansEnv, p: Loaded, voter: string, votes: Map<number, number[]>, now: Date) {
  const statements = [...votes.entries()].map(([idx, picks]) => picks.length === 0
    ? env.DB.prepare("DELETE FROM plan_vote WHERE plan_id = ?1 AND idx = ?2 AND voter = ?3").bind(p.plan.id, idx, voter)
    : env.DB.prepare(
      `INSERT INTO plan_vote (plan_id, idx, voter, picks, updated_at) VALUES (?1, ?2, ?3, ?4, ?5)
       ON CONFLICT (plan_id, idx, voter) DO UPDATE SET picks = excluded.picks, updated_at = excluded.updated_at`,
    ).bind(p.plan.id, idx, voter, JSON.stringify(picks), now.toISOString()));
  await env.DB.batch(statements);
  for (const [idx, picks] of votes) {
    if (!p.votes.has(idx)) p.votes.set(idx, new Map());
    if (picks.length === 0) p.votes.get(idx)!.delete(voter);
    else p.votes.get(idx)!.set(voter, picks);
  }
}

export const votePlan: Handler = async (request, env, accountId, push = sendPush, now = new Date()) => {
  const b = await body(request);
  const p = await mine(env, b?.id, accountId);
  if (!p) return notFound();
  if (p.plan.state !== "voting") return tooLate(p.plan.state);
  const votes = parseVotes(b?.votes, p);
  if (!votes) return bad();
  await saveVotes(env, p, voterOf(accountId), votes, now);
  await afterVote(env, p, now, accountId, push);
  return Response.json({ plan: await view(env, (await load(env, p.plan.id))!, accountId) });
};

async function tellHostRsvp(env: PlansEnv, p: Loaded, name: string, rsvp: Rsvp, from: PushMessage["from"], push: PushSender) {
  const going = p.members.filter((m) => m.rsvp === "yes").length + p.guests.filter((g) => g.rsvp === "yes").length;
  const maybe = p.members.filter((m) => m.rsvp === "maybe").length + p.guests.filter((g) => g.rsvp === "maybe").length;
  const title = rsvp === "yes" ? `✅ ${name} is going to ${p.plan.title}`
    : rsvp === "maybe" ? `🤔 ${name} might go to ${p.plan.title}` : `❌ ${name} can't make ${p.plan.title}`;
  await push(env, [p.plan.host_id], { title, body: `${going} going · ${maybe} maybe`, planId: p.plan.id, ...(from ? { from } : {}) });
}

export const rsvpPlan: Handler = async (request, env, accountId, push = sendPush) => {
  const b = await body(request);
  const p = await mine(env, b?.id, accountId);
  if (!p) return notFound();
  if (p.plan.state !== "decided") return tooLate(p.plan.state);
  const rsvp = RSVPS.includes(b?.rsvp as Rsvp) ? (b!.rsvp as Rsvp) : null;
  if (!rsvp) return bad();
  const me = p.members.find((m) => m.account_id === accountId)!;
  if (me.rsvp === rsvp && !me.old_rsvp) return Response.json({ plan: await view(env, p, accountId) });
  await env.DB.prepare("UPDATE plan_member SET rsvp = ?1, old_rsvp = NULL WHERE plan_id = ?2 AND account_id = ?3").bind(rsvp, p.plan.id, accountId).run();
  me.rsvp = rsvp;
  me.old_rsvp = null;
  if (accountId !== p.plan.host_id) {
    const name = await nameOf(env, accountId);
    await tellHostRsvp(env, p, name, rsvp, { id: accountId, name }, push);
    // Going, and can't see the address yet: the host is asked for it.
    if (rsvp === "yes" && !me.wants_address && !(await canSeeAddress(env, p, accountId))) await wantAddress(env, p, me, push);
  }
  return Response.json({ plan: await view(env, p, accountId) });
};

// MARK: - On my way (45)

const onTheWayKey = (accountId: string) => `omw:${accountId}`;

/** "I'm on my way": the others going hear it, once per person per plan. Never where I am. */
export const onMyWayPlan: Handler = async (request, env, accountId, push = sendPush) => {
  const b = await body(request);
  let p = await mine(env, b?.id, accountId);
  if (!p) return notFound();
  if (p.plan.state !== "decided") return tooLate(p.plan.state);
  if (p.members.find((m) => m.account_id === accountId)?.rsvp !== "yes") return bad();
  // Someone else may change the plan at the same moment: try again with a fresh copy.
  let first = false;
  for (let attempt = 0; attempt < 3 && p; attempt++) {
    if (told(p.plan)[onTheWayKey(accountId)]) break;
    if (await markTold(env, p.plan, onTheWayKey(accountId))) { first = true; break; }
    p = await load(env, p.plan.id);
  }
  if (!p) return notFound();
  if (first) {
    const others = p.members.filter((m) => m.rsvp === "yes" && m.account_id !== accountId).map((m) => m.account_id);
    if (others.length > 0) {
      const name = await nameOf(env, accountId);
      const time = final(p).time?.label;
      await push(env, others, {
        title: `🚗 ${name} is on the way`, body: [p.plan.title, time].filter(Boolean).join(" · "),
        planId: p.plan.id, from: { id: accountId, name },
      });
    }
  }
  return Response.json({ plan: await view(env, p, accountId) });
};

async function wantAddress(env: PlansEnv, p: Loaded, me: MemberRow, push: PushSender) {
  await env.DB.prepare("UPDATE plan_member SET wants_address = 1 WHERE plan_id = ?1 AND account_id = ?2").bind(p.plan.id, me.account_id).run();
  me.wants_address = 1;
  const name = await nameOf(env, me.account_id);
  await push(env, [p.plan.host_id], {
    title: `📍 ${name} wants the address`, body: `${name} isn't your friend yet.`, planId: p.plan.id,
    from: { id: me.account_id, name }, category: "PLAN_ADDRESS", who: voterOf(me.account_id),
  });
}

async function guestWantsAddress(env: PlansEnv, p: Loaded, guest: GuestRow, push: PushSender) {
  if (guest.wants_address || guest.address_ok || p.plan.address_mode === "everyone" || !p.plan.address) return;
  await env.DB.prepare("UPDATE plan_guest SET wants_address = 1 WHERE id = ?1").bind(guest.id).run();
  guest.wants_address = 1;
  await push(env, [p.plan.host_id], {
    title: `📍 ${guest.name} wants the address`, body: `${guest.name} is a guest.`, planId: p.plan.id,
    category: "PLAN_ADDRESS", who: `g:${guest.id}`,
  });
}

export const askAddress: Handler = async (request, env, accountId, push = sendPush) => {
  const b = await body(request);
  const p = await mine(env, b?.id, accountId);
  if (!p) return notFound();
  if (await canSeeAddress(env, p, accountId)) return Response.json({ plan: await view(env, p, accountId) });
  const me = p.members.find((m) => m.account_id === accountId)!;
  if (!me.wants_address) await wantAddress(env, p, me, push);
  return Response.json({ plan: await view(env, p, accountId) });
};

export const leavePlan: Handler = async (request, env, accountId) => {
  const b = await body(request);
  const p = await mine(env, b?.id, accountId);
  if (!p) return notFound();
  if (p.plan.host_id === accountId) return bad(); // the host cancels instead
  await env.DB.batch([
    env.DB.prepare("DELETE FROM plan_member WHERE plan_id = ?1 AND account_id = ?2").bind(p.plan.id, accountId),
    env.DB.prepare("DELETE FROM plan_vote WHERE plan_id = ?1 AND voter = ?2").bind(p.plan.id, voterOf(accountId)),
  ]);
  return Response.json({ ok: true });
};

export const nextRound: Handler = async (request, env, accountId, push = sendPush, now = new Date()) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  if (!p) return notFound();
  if (p.plan.state !== "voting") return tooLate(p.plan.state);
  await closeRound(env, p, now, accountId, push);
  return Response.json({ plan: await view(env, (await load(env, p.plan.id))!, accountId) });
};

/** No clear win (or the host wants to settle it): go with the top, re-vote the top 3, pick one, or new options. */
export const decidePlan: Handler = async (request, env, accountId, push = sendPush, now = new Date()) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  if (!p) return notFound();
  if (p.plan.state !== "stuck") return tooLate(p.plan.state);
  const pending = p.questions.filter((q) => q.winner === null && (p.plan.mode === "once" || q.idx === p.plan.round));
  const q = typeof b?.idx === "number" ? pending.find((x) => x.idx === b.idx) : pending[0];
  if (!q) return bad();
  const how = b?.how;
  const counts = tally(p, q.idx);
  if (how === "top" || how === "pick") {
    const option = how === "top" ? leader(counts, p.plan.expected).top : b?.option;
    if (typeof option !== "number" || !Number.isInteger(option) || option < 0 || option >= q.opts.length) return bad();
    if (!(await claim(env, p.plan, now))) return tooLate("changed");
    await env.DB.prepare("UPDATE plan_question SET winner = ?1 WHERE plan_id = ?2 AND idx = ?3").bind(option, p.plan.id, q.idx).run();
    q.winner = option;
    if (p.questions.some((x) => x.winner === null && (p.plan.mode === "once" || x.idx === p.plan.round))) {
      return Response.json({ plan: await view(env, p, accountId) }); // more to settle in this round
    }
    await afterWinners(env, p, now, accountId, push);
    return Response.json({ plan: await view(env, (await load(env, p.plan.id))!, accountId) });
  }
  let options: Option[] | null = null;
  if (how === "top3") {
    const order = q.opts.map((_, i) => i).sort((x, y) => counts[y] - counts[x] || x - y).slice(0, 3).sort((x, y) => x - y);
    if (order.length < 2) return bad();
    options = order.map((i) => q.opts[i]);
  } else if (how === "options") {
    options = parseOptions(b?.options);
  }
  if (!options) return bad();
  const left = p.plan.mode === "rounds" ? p.questions.filter((x) => x.idx >= q.idx && x.winner === null).length : 1;
  const ends = nextRoundEnd(p, now, left);
  if (!(await claim(env, p.plan, now, "state = 'voting', round_started_at = ?4, round_ends_at = ?5", now.toISOString(), ends))) {
    return tooLate("changed");
  }
  await env.DB.batch([
    env.DB.prepare("UPDATE plan_question SET options = ?1 WHERE plan_id = ?2 AND idx = ?3").bind(JSON.stringify(options), p.plan.id, q.idx),
    env.DB.prepare("DELETE FROM plan_vote WHERE plan_id = ?1 AND idx = ?2").bind(p.plan.id, q.idx),
  ]);
  const fresh = (await load(env, p.plan.id))!;
  const hostName = await nameOf(env, accountId);
  await push(env, others(fresh, accountId), {
    title: how === "top3" ? `🔁 ${p.plan.title} · quick re-vote` : `🗳 ${p.plan.title} · new options`,
    body: how === "top3" ? `${KIND_EMOJI[q.kind]} Pick from the top 3.` : questionLine(fresh, q.idx),
    planId: p.plan.id, from: hostFrom(fresh, hostName),
  });
  return Response.json({ plan: await view(env, fresh, accountId) });
};

export const setAdvance: Handler = async (request, env, accountId, _push, now = new Date()) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  if (!p) return notFound();
  if (b?.advance !== "auto" && b?.advance !== "manual") return bad();
  if (p.plan.mode === "rsvp" || p.plan.advance === b.advance) return Response.json({ plan: await view(env, p, accountId) });
  p.plan.advance = b.advance;
  const left = p.plan.mode === "rounds" ? p.questions.filter((q) => q.winner === null).length : 1;
  const ends = p.plan.state === "voting" ? nextRoundEnd(p, now, left) : null;
  if (!(await claim(env, p.plan, now, "advance = ?4, round_ends_at = ?5", b.advance, ends))) return tooLate("changed");
  return Response.json({ plan: await view(env, (await load(env, p.plan.id))!, accountId) });
};

/** 👋 the people on wait. who haven't voted on what's open. */
async function nudgeNonVoters(env: PlansEnv, p: Loaded, push: PushSender, now: Date, counted: boolean): Promise<string[]> {
  const open = openIdx(p);
  const ids = p.members.filter((m) => m.account_id !== p.plan.host_id && (!counted || m.nudged < MAX_NUDGES)
    && !open.every((i) => p.votes.get(i)?.has(voterOf(m.account_id)))).map((m) => m.account_id);
  if (ids.length === 0) return ids;
  if (counted) {
    for (const id of ids) {
      await env.DB.prepare("UPDATE plan_member SET nudged = nudged + 1 WHERE plan_id = ?1 AND account_id = ?2").bind(p.plan.id, id).run();
    }
  }
  const q = p.questions.find((x) => x.idx === open[0])!;
  const ends = p.plan.round_ends_at ?? p.plan.ends_at;
  const days = ends ? Math.ceil((Date.parse(ends) - now.getTime()) / DAY) : 0;
  const left = days > 1 ? ` ${days} days left.` : days === 1 ? " Last day." : "";
  const hostName = await nameOf(env, p.plan.host_id);
  await push(env, ids, {
    title: `👋 ${p.plan.title} · we still need you`,
    body: open.length > 1 ? `Your vote's still missing.${left}` : `Pick the ${KIND_PLURAL[q.kind]} that work.${left}`,
    planId: p.plan.id, from: hostFrom(p, hostName),
  });
  return ids;
}

export const nudgePlan: Handler = async (request, env, accountId, push = sendPush, now = new Date()) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  if (!p) return notFound();
  if (p.plan.state !== "voting") return tooLate(p.plan.state);
  if (p.plan.advance !== "manual") return Response.json({ error: "automatic" }, { status: 409 });
  const length = p.plan.ends_at ? Date.parse(p.plan.ends_at) - Date.parse(p.plan.starts_at) : 0;
  if (length <= DAY) return Response.json({ error: "too_short" }, { status: 409 });
  if (p.plan.host_nudges >= MAX_NUDGES) return Response.json({ error: "no_nudges_left" }, { status: 429 });
  if (!(await claim(env, p.plan, now, "host_nudges = host_nudges + 1"))) return tooLate("changed");
  p.plan.host_nudges += 1;
  const sent = await nudgeNonVoters(env, p, push, now, false);
  return Response.json({ sent: sent.length, plan: await view(env, p, accountId) });
};

// MARK: - O4 Waiting on the host

/** Only the host can move it along: no clear win yet, or rounds moved by hand. */
function waitingOnHost(p: Loaded): boolean {
  return p.plan.state === "stuck" || (p.plan.state === "voting" && p.plan.advance === "manual" && p.plan.mode !== "rsvp");
}

/** One 👋 to the host per person, per round (and again once it's stuck). */
function hostNudgeKey(p: Loaded, voter: string): string {
  return `asked:${p.plan.round}:${p.plan.state}:${voter}`;
}

async function nudgeHost(env: PlansEnv, p: Loaded, voter: string, name: string, from: PushMessage["from"], push: PushSender): Promise<boolean> {
  if (!waitingOnHost(p) || !(await markTold(env, p.plan, hostNudgeKey(p, voter)))) return false;
  await push(env, [p.plan.host_id], {
    title: `👋 ${name} is waiting on ${p.plan.title}`,
    body: p.plan.state === "stuck" ? "No clear winner yet. Pick one so everyone can plan." : "Ready to move it to what's next?",
    planId: p.plan.id, from, category: "PLAN_TIP",
  });
  return true;
}

export const nudgeHostPlan: Handler = async (request, env, accountId, push = sendPush) => {
  const b = await body(request);
  const p = await mine(env, b?.id, accountId);
  if (!p) return notFound();
  if (accountId === p.plan.host_id) return bad();
  if (!waitingOnHost(p)) return tooLate(p.plan.state);
  const name = await nameOf(env, accountId);
  const sent = await nudgeHost(env, p, voterOf(accountId), name, { id: accountId, name }, push);
  if (!sent) return Response.json({ error: "already_nudged" }, { status: 429 });
  return Response.json({ plan: await view(env, p, accountId) });
};

export const setLink: Handler = async (request, env, accountId, _push, now = new Date()) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  if (!p) return notFound();
  const token = b?.on === true ? (b?.renew === true || !p.plan.link_token ? makeToken() : p.plan.link_token) : null;
  if (!(await claim(env, p.plan, now, "link_token = ?4", token))) return tooLate("changed");
  return Response.json({ link: token });
};

function parseWho(who: unknown): { account?: string; guest?: string } | null {
  if (typeof who !== "string") return null;
  if (who.startsWith("a:")) return { account: who.slice(2) };
  if (who.startsWith("g:")) return { guest: who.slice(2) };
  return null;
}

export const removeFromPlan: Handler = async (request, env, accountId) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  const who = parseWho(b?.who);
  if (!p) return notFound();
  if (!who || who.account === accountId) return bad();
  if (who.account) {
    await env.DB.batch([
      env.DB.prepare("UPDATE plan_member SET removed = 1, rsvp = NULL WHERE plan_id = ?1 AND account_id = ?2").bind(p.plan.id, who.account),
      env.DB.prepare("DELETE FROM plan_vote WHERE plan_id = ?1 AND voter = ?2").bind(p.plan.id, voterOf(who.account)),
    ]);
  } else {
    await env.DB.batch([
      env.DB.prepare("DELETE FROM plan_guest WHERE id = ?1 AND plan_id = ?2").bind(who.guest, p.plan.id),
      env.DB.prepare("DELETE FROM plan_vote WHERE plan_id = ?1 AND voter = ?2").bind(p.plan.id, `g:${who.guest}`),
    ]);
  }
  return Response.json({ plan: await view(env, (await load(env, p.plan.id))!, accountId) });
};

/** "+ Add friend" for someone going too (34.21): only people on the same plan, no code needed. */
export const befriendOnPlan: Handler = async (request, env, accountId, push = sendPush, now = new Date()) => {
  const b = await body(request);
  const p = await mine(env, b?.id, accountId);
  const who = parseWho(b?.who);
  if (!p) return notFound();
  if (!who?.account || who.account === accountId) return bad();
  const other = p.members.find((m) => m.account_id === who.account);
  if (!other) return notFound();
  return requestFriend(env, accountId, { id: other.account_id, name: other.name }, push, now);
};

export const approveAddress: Handler = async (request, env, accountId) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  const who = parseWho(b?.who);
  if (!p) return notFound();
  if (!who) return bad();
  if (who.account) {
    await env.DB.prepare("UPDATE plan_member SET address_ok = 1 WHERE plan_id = ?1 AND account_id = ?2").bind(p.plan.id, who.account).run();
  } else {
    await env.DB.prepare("UPDATE plan_guest SET address_ok = 1 WHERE plan_id = ?1 AND id = ?2").bind(p.plan.id, who.guest).run();
  }
  return Response.json({ plan: await view(env, (await load(env, p.plan.id))!, accountId) });
};

/** "Sat 19 10 AM": the day and time as people read them. */
function whenOf(f: Partial<Record<Kind, Option>>): string {
  return [f.day?.label, f.time?.label].filter(Boolean).join(" ");
}

export const editPlan: Handler = async (request, env, accountId, push = sendPush, now = new Date()) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  if (!p || !b) return notFound();
  if (p.plan.state === "cancelled") return tooLate(p.plan.state);
  const was = final(p);
  const before = { when: whenOf(was), title: p.plan.title, address: p.plan.address, place: was.place?.label ?? null };
  const title = b.title === undefined ? p.plan.title : clean(b.title, 80);
  const emoji = typeof b.emoji === "string" ? [...b.emoji.trim()].slice(0, 4).join("") : p.plan.emoji;
  const address = b.address === undefined ? p.plan.address : b.address === null ? null : clean(b.address, 200);
  const area = b.area === undefined ? p.plan.area : b.area === null ? null : clean(b.area, 60);
  const mode = b.addressMode === "everyone" || b.addressMode === "approve" ? b.addressMode : p.plan.address_mode;
  if (!title || (b.address && !address)) return bad();
  const winners = new Map<number, number>();
  if (b.winners && typeof b.winners === "object") {
    if (p.plan.state !== "decided") return tooLate(p.plan.state);
    for (const [key, value] of Object.entries(b.winners as Record<string, unknown>)) {
      const q = p.questions.find((x) => x.idx === Number(key));
      if (!q || typeof value !== "number" || !Number.isInteger(value) || value < 0 || value >= q.opts.length) return bad();
      winners.set(q.idx, value);
    }
  }
  // 58.2: a new day, time or place, straight from the host. Not one people are voting on right now.
  const fixed = JSON.parse(p.plan.fixed) as Partial<Record<Kind, Option>>;
  const open = new Set(openIdx(p).map((i) => p.questions.find((q) => q.idx === i)!.kind));
  for (const kind of [...winners.keys()].map((i) => p.questions.find((q) => q.idx === i)!.kind)) delete fixed[kind];
  if (b.fixed && typeof b.fixed === "object") {
    for (const kind of ["day", "time", "place"] as Kind[]) {
      const raw = (b.fixed as Record<string, unknown>)[kind];
      if (raw === undefined) continue;
      if (open.has(kind)) return tooLate("voting");
      if (raw === null) { delete fixed[kind]; continue; }
      const option = parseOption(raw);
      if (!option) return bad();
      fixed[kind] = option;
    }
    if (p.plan.mode === "rsvp" && !fixed.day) return bad();
  }
  if (!(await claim(env, p.plan, now, "title = ?4, emoji = ?5, address = ?6, area = ?7, address_mode = ?8, fixed = ?9",
    title, emoji, address, area, mode, JSON.stringify(fixed)))) return tooLate("changed");
  Object.assign(p.plan, { title, emoji, address, area, address_mode: mode, fixed: JSON.stringify(fixed) });
  for (const [idx, w] of winners) {
    await env.DB.prepare("UPDATE plan_question SET winner = ?1 WHERE plan_id = ?2 AND idx = ?3").bind(w, p.plan.id, idx).run();
    p.questions.find((q) => q.idx === idx)!.winner = w;
  }
  const after = final(p);
  const when = whenOf(after);
  const hostName = await nameOf(env, accountId);
  const from = hostFrom(p, hostName);
  const decided = p.plan.state === "decided";
  // 58.3, O8: a new day or time asks everyone "Still going?", but what they said stays: a Yes
  // is still a Yes (and the plan stays on their calendar) until they say otherwise.
  // old_rsvp marks "asked again, not answered yet"; any answer clears it.
  if (decided && when !== before.when && before.when) {
    const what: Change["what"] = was.day?.label !== after.day?.label && was.time?.label !== after.time?.label ? "when"
      : was.day?.label !== after.day?.label ? "day" : "time";
    const change: Change = { by: hostName, what, from: before.when, to: when, at: now.toISOString() };
    await env.DB.batch([
      env.DB.prepare(`UPDATE plan_member SET old_rsvp = COALESCE(old_rsvp, rsvp)
                      WHERE plan_id = ?1 AND account_id != ?2 AND removed = 0 AND rsvp IS NOT NULL`).bind(p.plan.id, accountId),
      env.DB.prepare("UPDATE plan SET last_change = ?1 WHERE id = ?2").bind(JSON.stringify(change), p.plan.id),
    ]);
    for (const m of p.members) {
      if (m.account_id === accountId) continue;
      const asked = m.rsvp === "yes" || m.rsvp === "maybe" ? "Still going?" : "Can you make it?";
      await push(env, [m.account_id], {
        title: hostName, body: `changed ${p.plan.title}: ${before.when} → ${when}. ${asked}`, planId: p.plan.id, from,
      });
    }
  } else {
    // Anything else is just news, for people who might come.
    const changes = [
      title !== before.title ? `renamed ${before.title} to ${title}` : "",
      (address !== before.address && address) || (after.place?.label ?? null) !== before.place ? `changed where ${title} is` : "",
      decided && when !== before.when ? `set ${title} for ${when}` : "",
    ].filter(Boolean);
    if (changes.length > 0) {
      const coming = p.members.filter((m) => m.account_id !== accountId && m.rsvp !== "no").map((m) => m.account_id);
      await push(env, coming, { title: hostName, body: changes.join(", and "), planId: p.plan.id, from });
    }
  }
  return Response.json({ plan: await view(env, (await load(env, p.plan.id))!, accountId) });
};

/** 58.4: add or take away options while people vote. Votes so far stay; someone whose only
 *  picks were taken away is asked to vote again. Rounds don't restart. */
export const editOptions: Handler = async (request, env, accountId, push = sendPush, now = new Date()) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  if (!p || !b) return notFound();
  if (p.plan.state !== "voting") return tooLate(p.plan.state);
  const q = p.questions.find((x) => x.idx === b.idx);
  if (!q || !openIdx(p).includes(q.idx)) return bad();
  const add: Option[] = [];
  for (const raw of Array.isArray(b.add) ? b.add : []) {
    const option = parseOption(raw);
    if (!option) return bad();
    if (!q.opts.some((o) => o.label === option.label) && !add.some((o) => o.label === option.label)) add.push(option);
  }
  const remove = new Set((Array.isArray(b.remove) ? b.remove : []).filter((i): i is number =>
    typeof i === "number" && Number.isInteger(i) && i >= 0 && i < q.opts.length));
  const kept = q.opts.map((o, i) => ({ o, i })).filter(({ i }) => !remove.has(i));
  const opts = [...kept.map(({ o }) => o), ...add];
  if (opts.length < 2 || opts.length > MAX_OPTIONS) return bad();
  if (!(await claim(env, p.plan, now))) return tooLate("changed");
  const moved = new Map(kept.map(({ i }, at) => [i, at]));
  const statements = [env.DB.prepare("UPDATE plan_question SET options = ?1 WHERE plan_id = ?2 AND idx = ?3")
    .bind(JSON.stringify(opts), p.plan.id, q.idx)];
  const lost: string[] = [];
  for (const [voter, picks] of p.votes.get(q.idx) ?? new Map<string, number[]>()) {
    const next = picks.filter((i) => moved.has(i)).map((i) => moved.get(i)!);
    if (next.length === picks.length && next.every((x, k) => x === picks[k])) continue;
    if (next.length === 0) {
      statements.push(env.DB.prepare("DELETE FROM plan_vote WHERE plan_id = ?1 AND idx = ?2 AND voter = ?3").bind(p.plan.id, q.idx, voter));
      if (voter.startsWith("a:") && voter.slice(2) !== accountId) lost.push(voter.slice(2));
    } else {
      statements.push(env.DB.prepare("UPDATE plan_vote SET picks = ?1 WHERE plan_id = ?2 AND idx = ?3 AND voter = ?4")
        .bind(JSON.stringify(next), p.plan.id, q.idx, voter));
    }
  }
  await env.DB.batch(statements);
  const hostName = await nameOf(env, accountId);
  if (lost.length > 0) {
    await push(env, lost, { title: hostName, body: `changed the ${KIND_PLURAL[q.kind]} for ${p.plan.title}. Vote again?`, planId: p.plan.id, from: hostFrom(p, hostName) });
  }
  return Response.json({ plan: await view(env, (await load(env, p.plan.id))!, accountId) });
};

/** 58.1 "Start over with a new vote": same plan, same questions, a fresh vote as long as the first. */
export const restartPlan: Handler = async (request, env, accountId, push = sendPush, now = new Date()) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  if (!p) return notFound();
  if (p.plan.state === "cancelled") return tooLate(p.plan.state);
  if (p.plan.mode === "rsvp" || p.questions.length === 0) return bad();
  const length = p.plan.ends_at ? Math.min(Math.max(Date.parse(p.plan.ends_at) - Date.parse(p.plan.starts_at), DAY), 60 * DAY) : 3 * DAY;
  const at = now.toISOString();
  const endsAt = new Date(now.getTime() + length).toISOString();
  const rounds = p.plan.mode === "rounds" ? p.questions.length : 1;
  const roundEnds = p.plan.advance === "manual" ? null : new Date(now.getTime() + length / rounds).toISOString();
  if (!(await claim(env, p.plan, now,
    "state = 'voting', round = 0, round_started_at = ?4, round_ends_at = ?5, starts_at = ?4, ends_at = ?6, host_nudges = 0, told = '{}', last_change = NULL",
    at, roundEnds, endsAt))) return tooLate("changed");
  await env.DB.batch([
    env.DB.prepare("UPDATE plan_question SET winner = NULL WHERE plan_id = ?1").bind(p.plan.id),
    env.DB.prepare("DELETE FROM plan_vote WHERE plan_id = ?1").bind(p.plan.id),
    env.DB.prepare("UPDATE plan_member SET rsvp = NULL, old_rsvp = NULL, nudged = 0 WHERE plan_id = ?1").bind(p.plan.id),
    env.DB.prepare("UPDATE plan_guest SET rsvp = NULL WHERE plan_id = ?1").bind(p.plan.id),
  ]);
  const hostName = await nameOf(env, accountId);
  await push(env, others(p, accountId), {
    title: hostName, body: `started a new vote for ${p.plan.title}. Pick what works.`, planId: p.plan.id, from: hostFrom(p, hostName),
  });
  return Response.json({ plan: await view(env, (await load(env, p.plan.id))!, accountId) });
};

export const cancelPlan: Handler = async (request, env, accountId, push = sendPush, now = new Date()) => {
  const b = await body(request);
  const p = await hosted(env, b?.id, accountId);
  if (!p) return notFound();
  if (p.plan.state === "cancelled") return Response.json({ ok: true });
  if (!(await claim(env, p.plan, now, "state = 'cancelled', round_ends_at = NULL, link_token = NULL"))) return tooLate("changed");
  const hostName = await nameOf(env, accountId);
  await push(env, others(p, accountId), { title: `🚫 ${p.plan.title} is off`, body: `${hostName} cancelled it.`, planId: p.plan.id, from: hostFrom(p, hostName) });
  return Response.json({ ok: true });
};

// MARK: - Guests, by the link

type GuestRoute = (request: Request, env: PlansEnv, token: string, push: PushSender, now: Date) => Promise<Response>;

async function guestBySecret(env: PlansEnv, p: Loaded, secret: unknown): Promise<GuestRow | null> {
  if (typeof secret !== "string" || secret.length < 16 || secret.length > 64) return null;
  const hash = await sha256Hex(secret);
  const id = await env.DB.prepare("SELECT id FROM plan_guest WHERE secret_hash = ?1 AND plan_id = ?2").bind(hash, p.plan.id).first<string>("id");
  return id ? p.guests.find((g) => g.id === id) ?? null : null;
}

function codeFor(name: string): string {
  const letters = name.normalize("NFD").replace(/[^A-Za-z]/g, "").toUpperCase().slice(0, 3) || "GST";
  const digits = String(crypto.getRandomValues(new Uint16Array(1))[0] % 10000).padStart(4, "0");
  return `${letters}-${digits}`;
}

async function guestPlan(env: PlansEnv, token: string): Promise<Loaded | null> {
  const p = await byToken(env, token);
  return p && p.plan.state !== "cancelled" ? p : null;
}

export const guestGet = async (env: PlansEnv, token: string, secret: string | null): Promise<Response> => {
  const p = await guestPlan(env, token);
  if (!p) return notFound();
  const guest = await guestBySecret(env, p, secret);
  return Response.json(guestView(p, await nameOf(env, p.plan.host_id), guest));
};

export const guestVote: GuestRoute = async (request, env, token, push, now) => {
  const p = await guestPlan(env, token);
  const b = await body(request);
  if (!p) return notFound();
  if (p.plan.state !== "voting") return tooLate(p.plan.state);
  const votes = parseVotes(b?.votes, p);
  if (!votes) return bad();
  let guest = await guestBySecret(env, p, b?.secret);
  let secret = typeof b?.secret === "string" ? b.secret : "";
  if (!guest) {
    const name = cleanName(b?.name);
    if (!name) return bad();
    if (p.guests.length >= MAX_GUESTS) return Response.json({ error: "full" }, { status: 409 });
    secret = makeToken(24);
    let code = codeFor(name);
    for (let i = 0; i < 5 && p.guests.some((g) => g.code === code); i++) code = codeFor(name);
    if (p.guests.some((g) => g.code === code)) return Response.json({ error: "full" }, { status: 409 });
    guest = { id: makeToken(12), plan_id: p.plan.id, name, code, rsvp: null, address_ok: 0, wants_address: 0, created_at: now.toISOString() };
    await env.DB.prepare(
      "INSERT INTO plan_guest (id, plan_id, name, code, secret_hash, created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
    ).bind(guest.id, p.plan.id, name, code, await sha256Hex(secret), guest.created_at).run();
    p.guests.push(guest);
  }
  await saveVotes(env, p, `g:${guest.id}`, votes, now);
  // Guests don't end a round: only everyone on wait. voting does.
  return Response.json({ secret, code: guest.code, plan: guestView(p, await nameOf(env, p.plan.host_id), guest) });
};

export const guestRsvp: GuestRoute = async (request, env, token, push, now) => {
  const p = await guestPlan(env, token);
  const b = await body(request);
  if (!p) return notFound();
  if (p.plan.state !== "decided") return tooLate(p.plan.state);
  const rsvp = RSVPS.includes(b?.rsvp as Rsvp) ? (b!.rsvp as Rsvp) : null;
  if (!rsvp) return bad();
  let guest = await guestBySecret(env, p, b?.secret);
  let secret = typeof b?.secret === "string" ? b.secret : "";
  if (!guest) {
    // Missed the vote: they can still RSVP, with a name.
    const name = cleanName(b?.name);
    if (!name) return bad();
    if (p.guests.length >= MAX_GUESTS) return Response.json({ error: "full" }, { status: 409 });
    secret = makeToken(24);
    let code = codeFor(name);
    for (let i = 0; i < 5 && p.guests.some((g) => g.code === code); i++) code = codeFor(name);
    guest = { id: makeToken(12), plan_id: p.plan.id, name, code, rsvp: null, address_ok: 0, wants_address: 0, created_at: now.toISOString() };
    await env.DB.prepare(
      "INSERT INTO plan_guest (id, plan_id, name, code, secret_hash, created_at) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
    ).bind(guest.id, p.plan.id, name, code, await sha256Hex(secret), guest.created_at).run();
    p.guests.push(guest);
  }
  if (guest.rsvp !== rsvp) {
    await env.DB.prepare("UPDATE plan_guest SET rsvp = ?1 WHERE id = ?2").bind(rsvp, guest.id).run();
    guest.rsvp = rsvp;
    await tellHostRsvp(env, p, guest.name, rsvp, undefined, push);
    if (rsvp === "yes") await guestWantsAddress(env, p, guest, push);
  }
  return Response.json({ secret, code: guest.code, plan: guestView(p, await nameOf(env, p.plan.host_id), guest) });
};

export const guestAddress: GuestRoute = async (request, env, token, push) => {
  const p = await guestPlan(env, token);
  const b = await body(request);
  if (!p) return notFound();
  const guest = await guestBySecret(env, p, b?.secret);
  if (!guest) return notFound();
  await guestWantsAddress(env, p, guest, push);
  return Response.json({ plan: guestView(p, await nameOf(env, p.plan.host_id), guest) });
};

/** Coming back on another browser with my code. */
export const guestMe: GuestRoute = async (request, env, token, _push, now) => {
  const p = await guestPlan(env, token);
  const b = await body(request);
  const code = normalGuestCode(b?.code);
  if (!p || !code) return notFound();
  if (!(await codeTry(env, p.plan, now))) return Response.json({ error: "too_many" }, { status: 429 });
  const guest = p.guests.find((g) => g.code === code);
  if (!guest) return notFound();
  // A new secret for this browser; the old one stops working.
  const secret = makeToken(24);
  await env.DB.prepare("UPDATE plan_guest SET secret_hash = ?1 WHERE id = ?2").bind(await sha256Hex(secret), guest.id).run();
  return Response.json({ secret, code, plan: guestView(p, await nameOf(env, p.plan.host_id), guest) });
};

/** O4: a guest can 👋 the host too, once a round. */
export const guestNudgeHost: GuestRoute = async (request, env, token, push) => {
  const p = await guestPlan(env, token);
  const b = await body(request);
  if (!p) return notFound();
  const guest = await guestBySecret(env, p, b?.secret);
  if (!guest) return notFound();
  if (!waitingOnHost(p)) return tooLate(p.plan.state);
  if (!(await nudgeHost(env, p, `g:${guest.id}`, guest.name, undefined, push))) {
    return Response.json({ error: "already_nudged" }, { status: 429 });
  }
  return Response.json({ plan: guestView(p, await nameOf(env, p.plan.host_id), guest) });
};

/** /v1/link/<token>[/vote|/rsvp|/address|/me|/nudge]: no account. */
export async function guestRoute(request: Request, env: PlansEnv, path: string, push: PushSender = sendPush, now = new Date()): Promise<Response | null> {
  const m = path.match(/^\/v1\/link\/([A-Za-z0-9_-]{16,40})(?:\/(vote|rsvp|address|me|nudge))?$/);
  if (!m) return null;
  const [, token, action] = m;
  if (!action && request.method === "GET") return guestGet(env, token, request.headers.get("x-guest-secret"));
  if (request.method !== "POST") return null;
  const routes: Record<string, GuestRoute> = { vote: guestVote, rsvp: guestRsvp, address: guestAddress, me: guestMe, nudge: guestNudgeHost };
  return routes[action!](request, env, token, push, now);
}

// MARK: - Every minute

/**
 * Rounds whose time is up close, people who haven't voted get one 👋 halfway through
 * a round, a host moving it along hears when time's running out, and old plans go.
 */
export async function tickPlans(env: PlansEnv, now = new Date(), push: PushSender = sendPush): Promise<void> {
  const at = now.toISOString();
  // Automatic rounds whose deadline came, and any poll past its last day (once).
  const due = await env.DB.prepare(
    `SELECT id FROM plan WHERE state = 'voting' AND ((advance = 'auto' AND round_ends_at <= ?1)
       OR (ends_at <= ?1 AND told NOT LIKE '%"over"%')) LIMIT 50`,
  ).bind(at).all<{ id: string }>();
  for (const { id } of due.results) {
    const p = await load(env, id);
    if (!p) continue;
    if (p.plan.ends_at && p.plan.ends_at <= at) await markTold(env, p.plan, "over");
    await closeRound(env, p, now, null, push);
  }

  // Halfway through an automatic round of a day or more.
  const halfway = await env.DB.prepare(
    `SELECT id FROM plan WHERE state = 'voting' AND advance = 'auto' AND round_ends_at IS NOT NULL LIMIT 200`,
  ).all<{ id: string }>();
  for (const { id } of halfway.results) {
    const p = await load(env, id);
    if (!p?.plan.round_started_at || !p.plan.round_ends_at) continue;
    const start = Date.parse(p.plan.round_started_at);
    const end = Date.parse(p.plan.round_ends_at);
    if (end - start < DAY || now.getTime() < start + (end - start) / 2) continue;
    if (await markTold(env, p.plan, `nudge:${p.plan.round}:${p.plan.round_started_at}`)) await nudgeNonVoters(env, p, push, now, true);
  }

  // Moving it along by hand, a quarter of the time left, rounds still to go.
  const manual = await env.DB.prepare(
    `SELECT id FROM plan WHERE state = 'voting' AND advance = 'manual' AND mode = 'rounds' AND ends_at > ?1
       AND told NOT LIKE '%"tip"%' LIMIT 200`,
  ).bind(at).all<{ id: string }>();
  for (const { id } of manual.results) {
    const p = await load(env, id);
    if (!p?.plan.ends_at) continue;
    const start = Date.parse(p.plan.starts_at);
    const end = Date.parse(p.plan.ends_at);
    const roundsLeft = p.questions.filter((q) => q.winner === null).length;
    if (roundsLeft < 2 || end - now.getTime() > (end - start) / 4) continue;
    if (!(await markTold(env, p.plan, "tip"))) continue;
    const days = Math.ceil((end - now.getTime()) / DAY);
    await push(env, [p.plan.host_id], {
      title: `🗳 ${p.plan.title} · ${days === 1 ? "1 day" : `${days} days`} left`,
      body: `You're still on round ${p.plan.round + 1}. Switch to automatic so I split the rest?`,
      planId: p.plan.id, category: "PLAN_TIP",
    });
  }

  // O4: waiting on the host for days (no clear win, or rounds moved by hand): one 👋 a round.
  const staleCutoff = new Date(now.getTime() - STALE_DAYS * DAY).toISOString();
  const stale = await env.DB.prepare(
    `SELECT id FROM plan WHERE ((state = 'stuck' AND updated_at < ?1)
       OR (state = 'voting' AND advance = 'manual' AND mode != 'rsvp' AND COALESCE(round_started_at, starts_at) < ?1))
       AND told NOT LIKE '%"stale:' || round || ':' || state || '"%' LIMIT 100`,
  ).bind(staleCutoff).all<{ id: string }>();
  for (const { id } of stale.results) {
    const p = await load(env, id);
    if (!p || !waitingOnHost(p) || !(await markTold(env, p.plan, `stale:${p.plan.round}:${p.plan.state}`))) continue;
    const stuck = p.plan.state === "stuck";
    await push(env, [p.plan.host_id], {
      title: `🗳 ${p.plan.title} is waiting on you`,
      body: stuck ? "No clear winner. Go with the top one, or pick one yourself."
        : `This round's been open ${STALE_DAYS} days. Move it along, or nudge people to vote.`,
      planId: p.plan.id, category: "PLAN_TIP",
    });
  }

  // Once an hour (O1): plans 90 days past their day, and cancelled ones after 14 days.
  // A plan with a day far ahead is kept, and marked so it isn't looked at again until then.
  if (now.getUTCMinutes() === 0) {
    const cutoff = new Date(now.getTime() - KEEP_DAYS * DAY).toISOString();
    const cancelled = new Date(now.getTime() - 14 * DAY).toISOString();
    const old = await env.DB.prepare(
      `SELECT id FROM plan WHERE (state = 'cancelled' AND updated_at < ?2)
         OR (updated_at < ?1 AND COALESCE(json_extract(told, '$.keep'), 0) < ?3) LIMIT 100`,
    ).bind(cutoff, cancelled, now.getTime()).all<{ id: string }>();
    for (const { id } of old.results) {
      const p = await load(env, id);
      if (!p) continue;
      const keep = p.plan.state === "cancelled" ? 0 : keepUntil(p);
      if (keep > now.getTime()) {
        const flags = told(p.plan);
        flags.keep = keep;
        await env.DB.prepare("UPDATE plan SET told = ?1 WHERE id = ?2").bind(JSON.stringify(flags), id).run();
      } else {
        await deletePlan(env, id);
      }
    }
  }
}

/** O1: 90 days after the plan's last possible day: the day it's on, or any day still in the
 *  vote, or the end of the poll, or its last change, whichever is latest. */
export function keepUntil(p: Loaded): number {
  const days: string[] = [];
  const f = final(p);
  if (f.day?.value) days.push(f.day.value);
  for (const q of p.questions) if (q.kind === "day" && q.winner === null) for (const o of q.opts) if (o.value) days.push(o.value);
  let last = Math.max(Date.parse(p.plan.updated_at) || 0, Date.parse(p.plan.ends_at ?? "") || 0);
  for (const day of days) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) continue;
    // The end of that day anywhere: a day late is fine for a 90-day keep.
    const at = Date.parse(`${day}T00:00:00Z`) + 2 * DAY;
    if (at > last) last = at;
  }
  return last + KEEP_DAYS * DAY;
}

export function deletePlanStatements(env: PlansEnv, id: string): D1PreparedStatement[] {
  return ["plan_vote", "plan_guest", "plan_member", "plan_question"].map((table) =>
    env.DB.prepare(`DELETE FROM ${table} WHERE plan_id = ?1`).bind(id))
    .concat(env.DB.prepare("DELETE FROM plan WHERE id = ?1").bind(id));
}

async function deletePlan(env: PlansEnv, id: string) {
  await env.DB.batch(deletePlanStatements(env, id));
}

/** Account deleted: the plans I host go, and I'm off everyone else's. */
export function accountPlanStatements(env: PlansEnv, accountId: string): D1PreparedStatement[] {
  const hostedPlans = "SELECT id FROM plan WHERE host_id = ?1";
  return [
    env.DB.prepare(`DELETE FROM plan_vote WHERE plan_id IN (${hostedPlans}) OR voter = 'a:' || ?1`).bind(accountId),
    env.DB.prepare(`DELETE FROM plan_guest WHERE plan_id IN (${hostedPlans})`).bind(accountId),
    env.DB.prepare(`DELETE FROM plan_member WHERE plan_id IN (${hostedPlans}) OR account_id = ?1`).bind(accountId),
    env.DB.prepare(`DELETE FROM plan_question WHERE plan_id IN (${hostedPlans})`).bind(accountId),
    env.DB.prepare("DELETE FROM plan WHERE host_id = ?1").bind(accountId),
  ];
}

export const PLAN_ROUTES: Record<string, Handler> = {
  "POST /v1/plans": createPlan,
  "POST /v1/plans/invite": invitePlan,
  "POST /v1/plans/join": joinPlan,
  "POST /v1/plans/claim": claimGuest,
  "POST /v1/plans/vote": votePlan,
  "POST /v1/plans/rsvp": rsvpPlan,
  "POST /v1/plans/onmyway": onMyWayPlan,
  "POST /v1/plans/address": askAddress,
  "POST /v1/plans/befriend": befriendOnPlan,
  "POST /v1/plans/leave": leavePlan,
  "POST /v1/plans/next": nextRound,
  "POST /v1/plans/decide": decidePlan,
  "POST /v1/plans/advance": setAdvance,
  "POST /v1/plans/nudge": nudgePlan,
  "POST /v1/plans/nudgehost": nudgeHostPlan,
  "POST /v1/plans/link": setLink,
  "POST /v1/plans/remove": removeFromPlan,
  "POST /v1/plans/approve": approveAddress,
  "POST /v1/plans/edit": editPlan,
  "POST /v1/plans/options": editOptions,
  "POST /v1/plans/restart": restartPlan,
  "POST /v1/plans/cancel": cancelPlan,
};

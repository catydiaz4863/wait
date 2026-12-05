// POST /v1/capture: turns what I typed (or said) into changes to my list, using Claude.
// New things become items; "brunch moved to sunday" updates the brunch I already have;
// "am I free tonight?" gets an answer from my list.
//
//   in:  { text, now: "2026-12-05T14:03:00-05:00", timeZone: "America/New_York",
//          items?: [ExistingItem],        // my open items, each with a short ref ("i3")
//          images?: [{ mediaType: "image/jpeg", data: "<base64>" }],  // flyers, screenshots
//          history?: [{ said, replied }] }   // the last few turns of this chat, oldest first
//        (text may be empty when there are images)
//   out: { actions: [Action], summary, question, answer, answerRefs, usage: { model, costUsd } }
//
// Dates and times are in my local time ("2026-12-12", "19:00"); the phone turns
// them into real dates with its own calendar.

import Anthropic from "@anthropic-ai/sdk";
import { z } from "zod";

export interface CaptureEnv {
  DB: D1Database;
  ANTHROPIC_API_KEY?: string;
  /** Optional overrides (Worker vars); defaults below. */
  CAPTURE_MODEL?: string;
  CAPTURE_EFFORT?: string;
  DAILY_BUDGET_USD?: string;
}

const DEFAULT_MODEL = "claude-opus-5-5";
const DEFAULT_EFFORT = "low";
const DEFAULT_DAILY_BUDGET_USD = 0.5; // ≈ $15/month at most
const MAX_TEXT = 4000;
const MAX_IMAGES = 3;
const MAX_IMAGE_BASE64 = 5 * 1024 * 1024; // Claude's per-image limit is 5 MB; the app sends ~0.5 MB
const IMAGE_TYPES = ["image/jpeg", "image/png", "image/webp", "image/gif"] as const;
const MAX_HISTORY = 6;
const MAX_EXISTING = 80;

// $ per million tokens: [input, output, cache read, cache write].
const PRICES: Record<string, [number, number, number, number]> = {
  "claude-opus-5-5": [4, 20, 0.2, 5],
  "claude-opus-5": [5, 25, 0.5, 6.25],
  "claude-opus-4-8": [5, 25, 0.5, 6.25],
  "claude-sonnet-5-5": [2, 10, 0.1, 2.5],
  "claude-haiku-5-5": [0.1, 0.5, 0.01, 0.125],
};
const UNKNOWN_PRICE: [number, number, number, number] = [5, 25, 0.5, 6.25]; // err on the high side

// MARK: - Shapes

const PRECISIONS = ["none", "day", "partOfDay", "exact", "range"] as const;
const KINDS = ["task", "plan", "loop", "money", "recurring"] as const;
const PARTS = ["", "morning", "afternoon", "evening", "night"] as const;
const ACTION_TYPES = ["create", "update", "complete", "drop"] as const;

const ITEM_FIELDS = {
  title: { type: "string" },
  kind: { type: "string", enum: KINDS },
  importance: { type: "string", enum: ["must", "nice"] },
  firmness: { type: "string", enum: ["tentative", "flexible", "locked"] },
  precision: { type: "string", enum: PRECISIONS },
  date: { type: "string", description: "YYYY-MM-DD, or empty" },
  time: { type: "string", description: "HH:MM 24-hour, or empty" },
  endDate: { type: "string", description: "YYYY-MM-DD for ranges, or empty" },
  endTime: { type: "string", description: "HH:MM 24-hour, or empty" },
  partOfDay: { type: "string", enum: PARTS },
  waitingOn: { type: "string" },
  location: { type: "string", description: "Where it happens: place name and/or address, or empty" },
  people: { type: "array", items: { type: "string" }, description: "Names of the people involved, or []" },
  note: { type: "string" },
} as const;

/** JSON schema Claude must follow. "" means "not given". */
const OUTPUT_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["actions", "summary", "question", "answer", "answerRefs"],
  properties: {
    actions: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: ["type", "ref", ...Object.keys(ITEM_FIELDS)],
        properties: {
          type: { type: "string", enum: ACTION_TYPES },
          ref: { type: "string", description: "The existing item's ref for update/complete/drop; empty for create" },
          ...ITEM_FIELDS,
        },
      },
    },
    summary: { type: "string" },
    question: { type: "string" },
    answer: { type: "string", description: "The answer when they asked something about their list, else empty" },
    answerRefs: { type: "array", items: { type: "string" }, description: "Refs of the items the answer is about" },
  },
} as const;

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const TIME = /^([01]\d|2[0-3]):[0-5]\d$/;

const ItemFields = z.object({
  title: z.string().trim().min(1).max(120),
  kind: z.enum(KINDS),
  importance: z.enum(["must", "nice"]),
  firmness: z.enum(["tentative", "flexible", "locked"]),
  precision: z.enum(PRECISIONS),
  date: z.string(),
  time: z.string(),
  endDate: z.string(),
  endTime: z.string(),
  partOfDay: z.enum(PARTS),
  waitingOn: z.string(),
  location: z.string().max(200),
  people: z.array(z.string().max(60)).max(10),
  note: z.string(),
});
export type ItemFields = z.infer<typeof ItemFields>;

const Action = ItemFields.extend({ type: z.enum(ACTION_TYPES), ref: z.string() });
export type Action = z.infer<typeof Action>;

const CaptureOutput = z.object({
  actions: z.array(Action).max(30),
  summary: z.string(),
  question: z.string(),
  answer: z.string(),
  answerRefs: z.array(z.string()).max(30),
});

/** What the phone sends about each open item (no notes: they stay on the phone). */
const ExistingItem = z.object({
  ref: z.string().regex(/^i\d{1,3}$/),
  title: z.string().max(200),
  kind: z.enum(KINDS),
  importance: z.enum(["must", "nice"]),
  firmness: z.enum(["tentative", "flexible", "locked"]),
  status: z.enum(["open", "waiting"]),
  precision: z.enum(PRECISIONS),
  date: z.string(),
  time: z.string(),
  endDate: z.string(),
  endTime: z.string(),
  partOfDay: z.enum(PARTS),
  waitingOn: z.string().max(100),
  // Optional so an app from before locations and people still works.
  location: z.string().max(200).default(""),
  people: z.array(z.string().max(60)).max(10).default([]),
});
export type ExistingItem = z.infer<typeof ExistingItem>;

// MARK: - Prompt

/** Fixed text (no dates, no items) so it can be cached. Those go in the message. */
const SYSTEM_PROMPT = `You keep one person's list in wait., their personal app for plans, to-dos and loose ends. They tell you things casually, often in Spanglish (English and Spanish mixed): new things to remember, changes to things already on their list, and questions about their list. Turn what they wrote into actions, and answer their questions. Return JSON that matches the schema.

Actions
- create: something new to remember. ref is empty.
- update: a change to an item on their list ("Their list" in the message). ref is that item's ref. Return the item's complete new state: copy every field you are not changing.
- complete: they did it, or it happened. ref is the item's ref; copy its fields.
- drop: cancelled, or they're not doing it anymore. ref is the item's ref; copy its fields.
- One action per separate thing. "pay hannah back 40 and call the landlord" is two creates.
- When they mention something already on their list, update it; never create a duplicate.
- Follow the knock-on changes they describe ("brunch moved to sunday so i'll get the cake saturday" updates both).
- Only touch items the text is actually about. Never change an item just because it's similar or nearby.
- If you can't tell which item they mean, change nothing for it and ask in question.
- They may be replying to you ("the work one", "make it 8 instead", "yes"): use "Earlier in this chat" to see what they're answering, and act on the list as it is now.
- If there is nothing to remember or change (a greeting, a feeling), return no actions.

title
- Short and clear, 2-6 words. To-dos start with a verb ("Call the landlord"); plans are a noun phrase ("Dinner with Ana", "Pole team meeting").
- Fix typos and capitalize the first letter. Keep names, places and amounts ("Pay Hannah back $40").
- Keep the language they used for the thing itself; don't translate "Lavar los platos".
- Never put the date or time, or filler like "i gotta", "remind me to", "tengo que", in the title.
- For an event from a flyer or post, use the event's own name ("Winter Pole Showcase"). Don't put the place in the title when it's in location.
- On updates, keep the existing title, except: use the new one when they ask for it ("call it…", "rename"), when the thing itself changed, or when a flyer, ticket, invite or post shows the thing's real name (their "Pole workshop" + a flyer for "Heels & Floorwork with Mia" → "Heels & Floorwork with Mia").

kind
- plan: something that happens at a time or place, usually with other people: hangouts, dates, appointments, classes, events, trips.
- task: something they need to do.
- loop: they are waiting on someone else to answer, decide or do something.
- money: a one-off payment or an IOU in either direction.
- recurring: a bill or subscription that repeats (rent, Spotify, phone bill).

importance
- must: bills, debts, deadlines, health, appointments, anything with real consequences if missed.
- nice: everything else, and anything said with "maybe", "someday", "should probably".

firmness (plans only; other kinds are "flexible")
- locked: can't-miss things: flights, trips, concerts, weddings, exams, tickets already bought, or when they say they can't miss it.
- tentative: vague or unconfirmed ("maybe", "we might", "he said saturday but idk").
- flexible: everything else.

When (resolve everything against "Now" in the message)
- precision "none": no date at all. Leave date and time empty. Don't invent one.
- "day": a date without a time ("saturday", "the 12th"). Don't invent a time.
- "partOfDay": a date plus morning / afternoon / evening / night ("saturday night", "tonight" = today evening). Set partOfDay.
- "exact": a clock time ("at 3", "a las 8", "in an hour"). "in an hour" means Now plus one hour, to the minute. Set time.
- "range": several days ("this weekend", "dec 20-27", a trip). date is the first day, endDate the last.
- Hours without am/pm: 1-6 mean pm; otherwise pick the next time that hasn't passed.
- A weekday name means the next one coming; if it's today's weekday, today. "next friday" is the Friday of next week.
- "this weekend" is the coming Saturday-Sunday (today-Sunday if it's already the weekend).
- "mañana" means tomorrow, except "de la mañana" / "por la mañana", which mean the morning.
- Relative changes ("an hour earlier", "push it to next week") are relative to the item's current time.
- endTime only when they gave an end ("7 to 8:30"). If a plan with an end moves, move the end with it.

waitingOn: for loops, who or what they're waiting on ("Hannah", "the clinic"); otherwise empty.
location: where it happens, for plans and errands with a real place: a place name and/or address ("Lucia's", "Brooklyn Bowl, 61 Wythe Ave, Brooklyn"). Empty when there's no place. On updates, keep it unless the place changed.
people: the people involved besides them, by name (["Ana"], ["Hannah", "Mike"]). Use the spelling already on their list. Include who a loop waits on. [] when nobody is named. Not businesses or places.
note: details worth keeping that don't fit elsewhere, one per line with a label: "Phone: (718) 555-0142", "Email: ana@example.com", "Link: https://…", "Price: $15", "Code: K7Q2PX", "Bring: ID". Copy numbers, emails and links exactly. Don't repeat the title, time, place or people. Otherwise empty. On updates, leave it empty unless they gave new details.
summary: one short, friendly sentence saying what you did ("Moved brunch to Sunday at 11 and the cake pickup to Saturday."). Empty if there are no actions.
Images
- They may share images: screenshots of chats, flyers, posters, event posts, tickets, confirmation emails, photos of a whiteboard. Pull out what they'd want to remember: events (date, time, place), deadlines, things to pay, buy or do.
- What they wrote with the image says what they want ("remind me to buy tickets for this", "this moved to friday"). Follow it. With no words, assume they want the event or task in the image on their list.
- A flyer or event post is a plan. A ticket, booking or confirmation is a locked plan.
- Use the image's own dates. If a year isn't shown, use the next time that date comes. Use the image's times; don't invent one.
- Put useful details in note: address or place, price, who it's with, a link or code. Keep the title short ("Pole showcase", "Flight to Mexico City").
- Ignore ads, app buttons, and things in the image that clearly aren't theirs.
- If the image already matches something on their list, update that item instead of creating it again.

Questions about their list ("am I free tonight?", "anything going on tomorrow?", "when's my next doctor appointment?", "what do I owe Hannah?")
- Answer in answer, using only "Their list". Never invent or assume anything that isn't on it. If nothing matches, say so plainly ("Nothing on your list for tomorrow ✨").
- Short and friendly: 1-3 sentences, like a friend who knows their calendar. Match their language (English, Spanish or Spanglish). Times in 12-hour style ("7:30 PM"); days as "today", "tomorrow", "Saturday" or "Sat Dec 12".
- Free or busy: plans and anything with a time make them busy for that time (an exact time with no end: about an hour). "Tonight" is today from about 5 PM; "morning" until noon; "afternoon" noon-5 PM. To-dos without a time don't make them busy, but you can mention one briefly if it's due that day.
- "Next" means the soonest one from Now on; also mention if there's one later the same day.
- Match by meaning: "doc appt" matches "Dentist", "Dr. Lee", "Checkup"; "plans with ana" matches items with Ana in people or the title.
- answerRefs: the refs of the items your answer mentions, soonest first. [] if none.
- A question alone changes nothing: no actions, empty summary. Asking about something doesn't add it. If they also tell you things in the same message, do both.
- When they didn't ask anything, answer is empty and answerRefs is [].

question: almost always empty. Ask one short question only when you couldn't act without it (which item they mean, or something unreadable). Never ask about time or importance; the app lets them fix those.`;

// MARK: - Handler

type CaptureImage = { mediaType: (typeof IMAGE_TYPES)[number]; data: string };
type Turn = { said: string; replied: string };
type CaptureRequest = {
  text: string;
  now: string;
  timeZone: string;
  items: ExistingItem[];
  images: CaptureImage[];
  history?: Turn[];
};

export async function capture(request: Request, env: CaptureEnv): Promise<Response> {
  let body: CaptureRequest;
  try {
    body = parseCaptureRequest(await request.json());
  } catch (error) {
    return Response.json({ error: "bad_request", detail: String(error) }, { status: 400 });
  }
  if (!env.ANTHROPIC_API_KEY) {
    return Response.json({ error: "ai_not_configured" }, { status: 503 });
  }

  const budget = Number(env.DAILY_BUDGET_USD ?? DEFAULT_DAILY_BUDGET_USD);
  const today = new Date().toISOString().slice(0, 10);
  const spentMicro =
    (await env.DB.prepare("SELECT micro_usd FROM spend WHERE day = ?1").bind(today).first<number>("micro_usd")) ?? 0;
  if (spentMicro >= budget * 1_000_000) {
    return Response.json({ error: "daily_budget_reached" }, { status: 429 });
  }

  const model = env.CAPTURE_MODEL ?? DEFAULT_MODEL;
  const effort = (env.CAPTURE_EFFORT ?? DEFAULT_EFFORT) as "low" | "medium" | "high";
  const client = new Anthropic({ apiKey: env.ANTHROPIC_API_KEY });

  let message: Anthropic.Beta.BetaMessage;
  try {
    message = await client.beta.messages.create({
      model,
      max_tokens: 8000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      output_config: { effort, format: { type: "json_schema", schema: OUTPUT_SCHEMA } },
      system: [{ type: "text", text: SYSTEM_PROMPT, cache_control: { type: "ephemeral" } }],
      messages: [{ role: "user", content: userContent(body) }],
    });
  } catch (error) {
    if (error instanceof Anthropic.RateLimitError) {
      return Response.json({ error: "ai_busy" }, { status: 503 });
    }
    if (error instanceof Anthropic.AuthenticationError) {
      return Response.json({ error: "ai_key_invalid" }, { status: 503 });
    }
    if (error instanceof Anthropic.APIError) {
      console.error("wait. capture: API error", error.status);
      return Response.json({ error: "ai_error" }, { status: 502 });
    }
    throw error;
  }

  const costUsd = cost(message);
  await env.DB.prepare(
    `INSERT INTO spend (day, micro_usd, calls) VALUES (?1, ?2, 1)
     ON CONFLICT (day) DO UPDATE SET micro_usd = micro_usd + excluded.micro_usd, calls = calls + 1`,
  ).bind(today, Math.ceil(costUsd * 1_000_000)).run();

  if (message.stop_reason === "refusal") {
    return Response.json({ error: "ai_declined" }, { status: 502 });
  }
  if (message.stop_reason === "max_tokens") {
    return Response.json({ error: "ai_too_long" }, { status: 502 });
  }

  const text = message.content.map((block) => (block.type === "text" ? block.text : "")).join("");
  let output: z.infer<typeof CaptureOutput>;
  try {
    output = CaptureOutput.parse(JSON.parse(text));
  } catch {
    return Response.json({ error: "ai_bad_output" }, { status: 502 });
  }

  return Response.json({
    actions: cleanActions(output.actions, body.items),
    summary: output.summary.trim(),
    question: output.question.trim(),
    answer: output.answer.trim(),
    answerRefs: [...new Set(output.answerRefs)].filter((ref) => body.items.some((item) => item.ref === ref)),
    usage: { model: message.model, costUsd: Math.round(costUsd * 10_000) / 10_000 },
  });
}

// MARK: - Helpers

function parseCaptureRequest(raw: unknown): CaptureRequest {
  if (typeof raw !== "object" || raw === null) throw new Error("body must be an object");
  const { text = "", now, timeZone, items, images, history } = raw as Record<string, unknown>;
  const turns = z
    .array(z.object({ said: z.string().max(MAX_TEXT), replied: z.string().max(MAX_TEXT) }))
    .max(MAX_HISTORY)
    .parse(history ?? []);
  const shared = z
    .array(z.object({ mediaType: z.enum(IMAGE_TYPES), data: z.string().min(100).max(MAX_IMAGE_BASE64) }))
    .max(MAX_IMAGES)
    .parse(images ?? []);
  if (typeof text !== "string") throw new Error("text must be a string");
  if (text.trim().length === 0 && shared.length === 0) throw new Error("text or images are required");
  if (text.length > MAX_TEXT) throw new Error(`text is longer than ${MAX_TEXT} characters`);
  if (typeof now !== "string" || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/.test(now)) throw new Error("now must be a local ISO date-time");
  if (typeof timeZone !== "string" || timeZone.length > 64) throw new Error("timeZone is required");
  const existing = z.array(ExistingItem).max(MAX_EXISTING).parse(items ?? []);
  return { text: text.trim(), now, timeZone, items: existing, images: shared, history: turns };
}

const WEEKDAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];

/** The images (if any), then the text part of the message. */
function userContent(body: CaptureRequest): Anthropic.Beta.BetaContentBlockParam[] {
  const images: Anthropic.Beta.BetaContentBlockParam[] = body.images.map((image) => ({
    type: "image",
    source: { type: "base64", media_type: image.mediaType, data: image.data },
  }));
  return [...images, { type: "text", text: userMessage(body) }];
}

/** "Now: Saturday 2026-12-05 14:03 (America/New_York)", their list, then the text. */
export function userMessage({ text, now, timeZone, items, images = [], history = [] }: Omit<CaptureRequest, "images"> & { images?: CaptureImage[] }): string {
  const date = now.slice(0, 10);
  const time = now.slice(11, 16);
  const [y, m, d] = date.split("-").map(Number);
  const weekday = WEEKDAYS[new Date(Date.UTC(y, m - 1, d)).getUTCDay()];
  const list = items.length ? items.map(describe).join("\n") : "(empty)";
  const earlier = history.length
    ? `Earlier in this chat (already handled; never redo it, only use it to understand what they mean now):\n${history
        .map((turn) => `They: ${turn.said || "(an image)"}\nYou: ${turn.replied}`)
        .join("\n")}\n\n`
    : "";
  return `Now: ${weekday} ${date} ${time} (${timeZone})

Their list (as it is now, including what earlier messages changed):
${list}

${earlier}${images.length ? `They shared ${images.length === 1 ? "an image" : `${images.length} images`} (above).\n\n` : ""}What they wrote:
<text>
${text || "(nothing, just the image)"}
</text>`;
}

/** One compact line per existing item: "i3 | plan | Brunch with Ana | Sat 2026-12-12 11:00 | must | locked". */
export function describe(item: ExistingItem): string {
  const parts = [item.ref, item.kind, item.title, when(item), item.importance];
  if (item.kind === "plan") parts.push(item.firmness);
  if (item.status === "waiting" || item.waitingOn) parts.push(`waiting on ${item.waitingOn || "someone"}`);
  if (item.location) parts.push(`at ${item.location}`);
  if (item.people.length) parts.push(`with ${item.people.join(", ")}`);
  return parts.join(" | ");
}

function when(item: ExistingItem): string {
  const weekday = (date: string) => {
    const [y, m, d] = date.split("-").map(Number);
    return WEEKDAYS[new Date(Date.UTC(y, m - 1, d)).getUTCDay()].slice(0, 3);
  };
  if (item.precision === "none" || !DATE.test(item.date)) return "no date";
  const day = `${weekday(item.date)} ${item.date}`;
  switch (item.precision) {
    case "exact":
      return `${day} ${item.time}${item.endTime ? `-${item.endTime}` : ""}`;
    case "partOfDay":
      return `${day} ${item.partOfDay}`;
    case "range":
      return `${day} to ${item.endDate}`;
    default:
      return day;
  }
}

/** Drops actions that point at items I don't have, and tidies time fields. */
export function cleanActions(actions: Action[], existing: ExistingItem[]): Action[] {
  const refs = new Set(existing.map((item) => item.ref));
  const seen = new Set<string>();
  const out: Action[] = [];
  for (const action of actions) {
    if (action.type === "create") {
      out.push({ ...normalize(action), ref: "" });
      continue;
    }
    if (!refs.has(action.ref) || seen.has(action.ref)) continue; // unknown item, or two changes to one item
    seen.add(action.ref);
    out.push(normalize(action));
  }
  return out;
}

/** Makes sure the time fields agree with the precision, so the phone can trust them. */
export function normalize<T extends ItemFields>(item: T): T {
  const people = [...new Set(item.people.map((name) => name.trim()).filter(Boolean))];
  const out = { ...item, title: item.title.trim(), location: item.location.trim(), people };
  const hasDate = DATE.test(out.date);
  if (!hasDate) out.date = "";
  if (!TIME.test(out.time)) out.time = "";
  if (!DATE.test(out.endDate)) out.endDate = "";
  if (!TIME.test(out.endTime)) out.endTime = "";

  if (!hasDate) out.precision = "none";
  if (out.precision === "exact" && !out.time) out.precision = "day";
  if (out.precision === "partOfDay" && !out.partOfDay) out.precision = "day";
  if (out.precision === "range" && (!out.endDate || out.endDate <= out.date)) out.precision = "day";

  if (out.precision !== "exact") { out.time = ""; out.endTime = ""; }
  if (out.precision !== "partOfDay") out.partOfDay = "";
  if (out.precision !== "range") out.endDate = "";
  if (out.precision === "none") out.date = "";
  if (out.kind !== "plan") out.firmness = "flexible";
  if (out.kind !== "loop") out.waitingOn = "";
  return out;
}

function cost(message: Anthropic.Beta.BetaMessage): number {
  const [input, output, cacheRead, cacheWrite] = PRICES[message.model] ?? UNKNOWN_PRICE;
  const usage = message.usage;
  return (
    (usage.input_tokens * input +
      usage.output_tokens * output +
      (usage.cache_read_input_tokens ?? 0) * cacheRead +
      (usage.cache_creation_input_tokens ?? 0) * cacheWrite) /
    1_000_000
  );
}

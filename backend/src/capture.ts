// POST /v1/capture: turns what I typed (or said) into clean items, using Claude.
//
//   in:  { text, now: "2026-12-05T14:03:00-05:00", timeZone: "America/New_York" }
//   out: { items: [CapturedItem], question, usage: { model, costUsd } }
//
// Dates and times come back in my local time ("2026-12-12", "19:00"); the phone
// turns them into real dates with its own calendar.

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

// $ per million tokens: [input, output, cache read, cache write].
const PRICES: Record<string, [number, number, number, number]> = {
  "claude-opus-5-5": [4, 20, 0.2, 5],
  "claude-opus-5": [5, 25, 0.5, 6.25],
  "claude-opus-4-8": [5, 25, 0.5, 6.25],
  "claude-sonnet-5-5": [2, 10, 0.1, 2.5],
  "claude-haiku-5-5": [0.1, 0.5, 0.01, 0.125],
};
const UNKNOWN_PRICE: [number, number, number, number] = [5, 25, 0.5, 6.25]; // err on the high side

// MARK: - Output shape

const PRECISIONS = ["none", "day", "partOfDay", "exact", "range"] as const;
const KINDS = ["task", "plan", "loop", "money", "recurring"] as const;

/** JSON schema Claude must follow. "" means "not given". */
const OUTPUT_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["items", "question"],
  properties: {
    items: {
      type: "array",
      items: {
        type: "object",
        additionalProperties: false,
        required: [
          "title", "kind", "importance", "firmness", "precision", "date", "time",
          "endDate", "endTime", "partOfDay", "waitingOn", "note",
        ],
        properties: {
          title: { type: "string" },
          kind: { type: "string", enum: KINDS },
          importance: { type: "string", enum: ["must", "nice"] },
          firmness: { type: "string", enum: ["tentative", "flexible", "locked"] },
          precision: { type: "string", enum: PRECISIONS },
          date: { type: "string", description: "YYYY-MM-DD, or empty" },
          time: { type: "string", description: "HH:MM 24-hour, or empty" },
          endDate: { type: "string", description: "YYYY-MM-DD for ranges, or empty" },
          endTime: { type: "string", description: "HH:MM 24-hour, or empty" },
          partOfDay: { type: "string", enum: ["", "morning", "afternoon", "evening", "night"] },
          waitingOn: { type: "string" },
          note: { type: "string" },
        },
      },
    },
    question: { type: "string" },
  },
} as const;

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const TIME = /^([01]\d|2[0-3]):[0-5]\d$/;

const CapturedItem = z.object({
  title: z.string().trim().min(1).max(120),
  kind: z.enum(KINDS),
  importance: z.enum(["must", "nice"]),
  firmness: z.enum(["tentative", "flexible", "locked"]),
  precision: z.enum(PRECISIONS),
  date: z.string(),
  time: z.string(),
  endDate: z.string(),
  endTime: z.string(),
  partOfDay: z.enum(["", "morning", "afternoon", "evening", "night"]),
  waitingOn: z.string(),
  note: z.string(),
});
export type CapturedItem = z.infer<typeof CapturedItem>;

const CaptureOutput = z.object({
  items: z.array(CapturedItem).max(20),
  question: z.string(),
});

// MARK: - Prompt

/** Fixed text (no dates in it) so it can be cached. The date goes in the message. */
const SYSTEM_PROMPT = `You turn what one person types or says into items for wait., their personal app for plans, to-dos and loose ends. They write casually, often in Spanglish (English and Spanish mixed). Return JSON that matches the schema.

Items
- One item per separate thing to remember. "pay hannah back 40 and call the landlord" is two items. Details of one thing stay in that one item.
- If there is nothing to remember (a greeting, a feeling with no action), return no items.

title
- Short and clear, 2-6 words. To-dos start with a verb ("Call the landlord"); plans are a noun phrase ("Dinner with Ana", "Pole team meeting").
- Fix typos and capitalize the first letter. Keep names, places and amounts ("Pay Hannah back $40").
- Keep the language they used for the thing itself; don't translate "Lavar los platos".
- Never put the date or time, or filler like "i gotta", "remind me to", "tengo que", in the title.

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
- endTime only when they gave an end ("7 to 8:30").

waitingOn: for loops, who or what they're waiting on ("Hannah", "the clinic"); otherwise empty.
note: useful details that don't fit elsewhere (an address, what to bring); otherwise empty.
question: almost always empty. Ask one short question only if an item can't be saved sensibly without it. Never ask about time or importance; the app lets them fix those.`;

// MARK: - Handler

type CaptureRequest = { text: string; now: string; timeZone: string };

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
      messages: [{ role: "user", content: userMessage(body) }],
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
    items: output.items.map(normalize),
    question: output.question.trim(),
    usage: { model: message.model, costUsd: Math.round(costUsd * 10_000) / 10_000 },
  });
}

// MARK: - Helpers

function parseCaptureRequest(raw: unknown): CaptureRequest {
  if (typeof raw !== "object" || raw === null) throw new Error("body must be an object");
  const { text, now, timeZone } = raw as Record<string, unknown>;
  if (typeof text !== "string" || text.trim().length === 0) throw new Error("text is required");
  if (text.length > MAX_TEXT) throw new Error(`text is longer than ${MAX_TEXT} characters`);
  if (typeof now !== "string" || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}/.test(now)) throw new Error("now must be a local ISO date-time");
  if (typeof timeZone !== "string" || timeZone.length > 64) throw new Error("timeZone is required");
  return { text: text.trim(), now, timeZone };
}

const WEEKDAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];

/** "Now: Saturday 2026-12-05 14:03 (America/New_York)", then the text. */
export function userMessage({ text, now, timeZone }: CaptureRequest): string {
  const date = now.slice(0, 10);
  const time = now.slice(11, 16);
  const [y, m, d] = date.split("-").map(Number);
  const weekday = WEEKDAYS[new Date(Date.UTC(y, m - 1, d)).getUTCDay()];
  return `Now: ${weekday} ${date} ${time} (${timeZone})\n\nWhat they wrote:\n<text>\n${text}\n</text>`;
}

/** Makes sure the time fields agree with the precision, so the phone can trust them. */
export function normalize(item: CapturedItem): CapturedItem {
  const out = { ...item, title: item.title.trim() };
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

// POST /v1/estimate (59.5): "✨ Estimate the rest" on a list with prices. Only when AI is on,
// and only when tapped. Only the things' names (and how many) are sent: no list name,
// no people, no notes, no place.
//
//   in:  { things: [{ ref: "e1", text: "Ancho chiles", quantity?: 2 }], currency: "USD" }
//   out: { guesses: [{ ref: "e1", cents: 450 }], usage: { model, costUsd } }
//
// A guess is a typical US store price for the whole thing (quantity included). Things it
// can't price (a trip, "something nice") are left out rather than made up.

import Anthropic from "@anthropic-ai/sdk";
import { z } from "zod";
import { cost, tellOwner, type CaptureEnv } from "./capture";

export interface EstimateEnv extends CaptureEnv {
  /** Optional override (Worker var). */
  ESTIMATE_MODEL?: string;
}

const DEFAULT_MODEL = "claude-haiku-5-5";
const MAX_THINGS = 60;
const MAX_TEXT = 120;
/** Nothing on a list is guessed above this ($5,000). */
const MAX_CENTS = 500_000;

const Thing = z.object({
  ref: z.string().min(1).max(12),
  text: z.string().trim().min(1).max(MAX_TEXT),
  quantity: z.number().int().min(1).max(99).optional(),
});
const EstimateRequest = z.object({
  things: z.array(Thing).min(1).max(MAX_THINGS),
  currency: z.string().regex(/^[A-Z]{3}$/).default("USD"),
});
export type EstimateRequest = z.infer<typeof EstimateRequest>;

export function parseEstimateRequest(raw: unknown): EstimateRequest {
  return EstimateRequest.parse(raw);
}

const OUTPUT_SCHEMA = {
  type: "object",
  properties: {
    guesses: {
      type: "array",
      items: {
        type: "object",
        properties: { ref: { type: "string" }, price: { type: "number" } },
        required: ["ref", "price"],
        additionalProperties: false,
      },
    },
  },
  required: ["guesses"],
  additionalProperties: false,
} as const;

const SYSTEM_PROMPT = `You guess what things on someone's list cost, so they can see about how much it all adds up to.
For each thing, give a typical everyday price in the given currency for the whole line (if it says ×2, the price of two), as a plain number like 4.5.
Use ordinary store prices, not luxury or bulk. Leave out anything you can't reasonably price (an experience, "something nice", a vague idea): don't make one up.
Answer only with JSON: {"guesses":[{"ref":"e1","price":4.5}]}.`;

export function userMessage(body: EstimateRequest): string {
  const lines = body.things.map((t) => `${t.ref}: ${t.text}${(t.quantity ?? 1) > 1 ? ` ×${t.quantity}` : ""}`);
  return `Currency: ${body.currency}\n${lines.join("\n")}`;
}

/** Only refs that were asked about, once each, as whole cents within reason. */
export function cleanGuesses(raw: unknown, body: EstimateRequest): { ref: string; cents: number }[] {
  const asked = new Set(body.things.map((t) => t.ref));
  const seen = new Set<string>();
  const out: { ref: string; cents: number }[] = [];
  const list = (raw as { guesses?: unknown })?.guesses;
  if (!Array.isArray(list)) return out;
  for (const item of list) {
    const ref = (item as { ref?: unknown })?.ref;
    const price = (item as { price?: unknown })?.price;
    if (typeof ref !== "string" || !asked.has(ref) || seen.has(ref)) continue;
    if (typeof price !== "number" || !Number.isFinite(price) || price <= 0) continue;
    const cents = Math.round(price * 100);
    if (cents < 1 || cents > MAX_CENTS) continue;
    seen.add(ref);
    out.push({ ref, cents });
  }
  return out;
}

export async function estimate(request: Request, env: EstimateEnv, accountId: string): Promise<Response> {
  let body: EstimateRequest;
  try {
    body = parseEstimateRequest(await request.json());
  } catch (error) {
    return Response.json({ error: "bad_request", detail: String(error) }, { status: 400 });
  }
  if (!env.ANTHROPIC_API_KEY) {
    return Response.json({ error: "ai_not_configured" }, { status: 503 });
  }

  // The same daily limits as the chat.
  const budget = Number(env.DAILY_BUDGET_USD ?? 20);
  const accountBudget = Number(env.ACCOUNT_DAILY_BUDGET_USD ?? 2);
  const today = new Date().toISOString().slice(0, 10);
  const spent = (await env.DB.prepare("SELECT micro_usd FROM spend WHERE day = ?1").bind(today).first<number>("micro_usd")) ?? 0;
  const mine = (await env.DB.prepare("SELECT micro_usd FROM account_spend WHERE account_id = ?1 AND day = ?2")
    .bind(accountId, today).first<number>("micro_usd")) ?? 0;
  if (spent >= budget * 1_000_000 || mine >= accountBudget * 1_000_000) {
    return Response.json({ error: "daily_budget_reached" }, { status: 429 });
  }

  const client = new Anthropic({ apiKey: env.ANTHROPIC_API_KEY });
  let message: Anthropic.Beta.BetaMessage;
  try {
    message = await client.beta.messages.create({
      model: env.ESTIMATE_MODEL ?? DEFAULT_MODEL,
      max_tokens: 3000,
      betas: ["server-side-fallback-2026-07-01"],
      fallbacks: "default",
      output_config: { format: { type: "json_schema", schema: OUTPUT_SCHEMA } },
      system: SYSTEM_PROMPT,
      messages: [{ role: "user", content: userMessage(body) }],
    });
  } catch (error) {
    if (error instanceof Anthropic.RateLimitError) return Response.json({ error: "ai_busy" }, { status: 503 });
    if (error instanceof Anthropic.AuthenticationError) return Response.json({ error: "ai_key_invalid" }, { status: 503 });
    if (error instanceof Anthropic.APIError) {
      console.error("wait. estimate: API error", error.status, error.message);
      return Response.json({ error: "ai_error" }, { status: 502 });
    }
    throw error;
  }

  const costMicro = Math.ceil(cost(message) * 1_000_000);
  const [totalRow, accountRow] = await env.DB.batch<{ micro_usd: number }>([
    env.DB.prepare(
      `INSERT INTO spend (day, micro_usd, calls) VALUES (?1, ?2, 1)
       ON CONFLICT (day) DO UPDATE SET micro_usd = micro_usd + excluded.micro_usd, calls = calls + 1
       RETURNING micro_usd`,
    ).bind(today, costMicro),
    env.DB.prepare(
      `INSERT INTO account_spend (account_id, day, micro_usd, calls) VALUES (?1, ?2, ?3, 1)
       ON CONFLICT (account_id, day) DO UPDATE SET micro_usd = micro_usd + excluded.micro_usd, calls = calls + 1
       RETURNING micro_usd`,
    ).bind(accountId, today, costMicro),
  ]);
  try {
    await tellOwner(env, today, costMicro, totalRow.results[0]?.micro_usd ?? 0, accountRow.results[0]?.micro_usd ?? 0,
      budget, accountBudget);
  } catch (error) {
    console.error("wait. estimate: owner alert failed", error);
  }

  if (message.stop_reason === "refusal") return Response.json({ error: "ai_declined" }, { status: 502 });
  const text = message.content.map((block) => (block.type === "text" ? block.text : "")).join("");
  let parsed: unknown;
  try {
    parsed = JSON.parse(text.slice(text.indexOf("{"), text.lastIndexOf("}") + 1));
  } catch {
    return Response.json({ error: "ai_bad_output" }, { status: 502 });
  }
  return Response.json({
    guesses: cleanGuesses(parsed, body),
    usage: { model: message.model, costUsd: Math.round(costMicro / 100) / 10_000 },
  });
}

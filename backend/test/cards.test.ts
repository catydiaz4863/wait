// Big cards the server starts on the lock screen (src/cards.ts), against real SQL.
import { beforeEach, describe, expect, it } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { type CardSender, parseCard, sendDueCards, startPayload } from "../src/cards";
import { makeD1 } from "./d1";

let env: Env;
const TOKEN = "ab".repeat(40);

async function signIn(id: string) {
  await env.DB.prepare("INSERT INTO account (id, apple_sub, created_at) VALUES (?1, ?2, ?3)")
    .bind(id, `sub-${id}`, new Date().toISOString()).run();
  await env.DB.prepare("INSERT INTO account_session (token_hash, account_id, created_at) VALUES (?1, ?2, ?3)")
    .bind(await sha256Hex(`token-${id}`), id, new Date().toISOString()).run();
}

async function post(who: string, path: string, body: unknown, method = "POST") {
  const response = await worker.fetch(new Request(`https://wait.test${path}`, {
    method,
    headers: { Authorization: `Bearer token-${who}`, "content-type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  }), env);
  return response.status;
}

const card = (key: string, fireAt: number, overrides: Record<string, unknown> = {}) => ({
  key, fireAt, staleAt: fireAt + 3600, endAt: fireAt + 5400,
  attributes: { itemID: "dentist", kind: "plan", accent: 0xb8576a },
  state: { title: "Dentist", subtitle: "2:00 PM · Smile Dental", startsAt: fireAt + 3600, lines: [] },
  ...overrides,
});

function recorder() {
  const sent: { token: string; payload: any }[] = [];
  const send: CardSender = async (_env, token, payload) => {
    sent.push({ token: token.token, payload });
    return true;
  };
  return { sent, send };
}

beforeEach(async () => {
  env = { DB: makeD1() } as Env;
  await signIn("cat");
});

describe("big cards", () => {
  it("sends each card once, at its time, to that person's phones", async () => {
    expect(await post("cat", "/v1/cards", { token: TOKEN, sandbox: true, cards: [card("a", 1000), card("b", 5000)] })).toBe(200);
    const { sent, send } = recorder();

    await sendDueCards(env, 900, send);
    expect(sent).toHaveLength(0);

    await sendDueCards(env, 1000, send);
    expect(sent).toHaveLength(1);
    expect(sent[0].token).toBe(TOKEN);
    expect(sent[0].payload.aps.event).toBe("start");
    expect(sent[0].payload.aps["attributes-type"]).toBe("WaitCardAttributes");
    expect(sent[0].payload.aps["content-state"].title).toBe("Dentist");
    expect(sent[0].payload.aps.alert.title).toBe("Dentist");
    expect(sent[0].payload.aps.alert.sound).toBe("default");

    await sendDueCards(env, 1060, send);
    expect(sent).toHaveLength(1);
  });

  it("a new list replaces cards not sent yet, and sent ones stay sent", async () => {
    await post("cat", "/v1/cards", { token: TOKEN, cards: [card("a", 1000), card("b", 5000)] });
    const { sent, send } = recorder();
    await sendDueCards(env, 1000, send);
    // "b" got answered; "a" is still on the list.
    await post("cat", "/v1/cards", { cards: [card("a", 1000)] });
    await sendDueCards(env, 5000, send);
    expect(sent.map((s) => s.payload.aps["content-state"].title)).toEqual(["Dentist"]);
  });

  it("forgets cards once they end, and skips ones that ended unsent", async () => {
    await post("cat", "/v1/cards", { token: TOKEN, cards: [card("a", 1000)] });
    const { sent, send } = recorder();
    await sendDueCards(env, 1000 + 5400, send);
    expect(sent).toHaveLength(0);
    const left = await env.DB.prepare("SELECT COUNT(*) AS n FROM live_card").first<number>("n");
    expect(left).toBe(0);
  });

  it("drops a phone's address when Apple says it's gone", async () => {
    await post("cat", "/v1/cards", { token: TOKEN, cards: [card("a", 1000)] });
    await sendDueCards(env, 1000, async () => false);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM card_token").first<number>("n")).toBe(0);
  });

  it("rejects bad cards and keeps text short", async () => {
    expect(await post("cat", "/v1/cards", { cards: [card("a", 1000, { attributes: { itemID: "x", kind: "spam", accent: 1 } })] })).toBe(400);
    expect(await post("cat", "/v1/cards", { token: "not hex", cards: [] })).toBe(400);
    const long = parseCard(card("a", 1000, { state: { title: "x".repeat(500), subtitle: "", startsAt: 0, lines: ["1", "2", "3", "4"] } }));
    expect(long!.state.title.length).toBe(120);
    expect(long!.state.lines).toHaveLength(3);
    expect(startPayload(long!, 1).aps.alert.body).toBe(long!.state.title);
  });

  it("goes with the account", async () => {
    await post("cat", "/v1/cards", { token: TOKEN, cards: [card("a", 1000)] });
    expect(await post("cat", "/v1/account", undefined, "DELETE")).toBe(200);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM live_card").first<number>("n")).toBe(0);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM card_token").first<number>("n")).toBe(0);
  });
});

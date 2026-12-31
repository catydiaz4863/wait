// Edge cases from the review (the fix plan, part 4): accounts, errors and the website.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { sendReceipt } from "../src/pages";
import { serverError } from "../src/trouble";
import type { PushMessage } from "../src/push";
import { makeD1 } from "./d1";

let env: Env;

async function account(id: string, name: string, createdAt: string): Promise<void> {
  await env.DB.prepare("INSERT INTO account (id, apple_sub, created_at, name) VALUES (?1, ?2, ?3, ?4)")
    .bind(id, `sub-${id}`, createdAt, name).run();
  await env.DB.prepare("INSERT INTO account_session (token_hash, account_id, created_at) VALUES (?1, ?2, ?3)")
    .bind(await sha256Hex(`token-${id}`), id, createdAt).run();
}

async function call(who: string, method: string, path: string, body?: unknown) {
  const response = await worker.fetch(new Request(`https://wait.test${path}`, {
    method,
    headers: { Authorization: `Bearer token-${who}`, "content-type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  }), env);
  return { status: response.status, body: (await response.json()) as any };
}

const now = "2026-12-29T00:00:00.000Z";

async function hostPlan(id: string, host: string, title: string, guests: string[]) {
  await env.DB.prepare(
    `INSERT INTO plan (id, host_id, title, emoji, mode, advance, state, starts_at, expected, tz, created_at, updated_at)
     VALUES (?1, ?2, ?3, '🥞', 'rsvp', 'auto', 'decided', ?4, 4, 'America/Chicago', ?4, ?4)`,
  ).bind(id, host, title, now).run();
  for (const who of [host, ...guests]) {
    await env.DB.prepare("INSERT INTO plan_member (plan_id, account_id, via, added_at) VALUES (?1, ?2, ?3, ?4)")
      .bind(id, who, who === host ? "host" : "invite", now).run();
  }
}

async function shareList(id: string, owner: string, title: string, others: string[]) {
  await env.DB.prepare("INSERT INTO share_group (id, kind, created_by, created_at, rev) VALUES (?1, 'list', ?2, ?3, 1)")
    .bind(id, owner, now).run();
  await env.DB.prepare("INSERT INTO share_row (kind, id, group_id, data, updated_at, rev) VALUES ('list', ?1, ?1, ?2, ?3, 1)")
    .bind(id, JSON.stringify({ id, name: title }), now).run();
  for (const who of [owner, ...others]) {
    await env.DB.prepare("INSERT INTO share_member (group_id, account_id, status, updated_at, rev) VALUES (?1, ?2, 'going', ?3, 1)")
      .bind(id, who, now).run();
  }
}

beforeEach(async () => {
  env = { DB: makeD1() } as Env;
  await account("cat", "Cat", "2026-01-01T00:00:00.000Z");
  await account("angel", "Angel", "2026-02-01T00:00:00.000Z");
  await account("diego", "Diego", "2026-03-01T00:00:00.000Z");
});

afterEach(() => vi.unstubAllGlobals());

describe("deleting an account (S6, O3)", () => {
  it("lists what friends will lose: hosted plans and shared lists with other people on them", async () => {
    await hostPlan("p1", "angel", "Brunch", ["cat", "diego"]);
    await hostPlan("p2", "angel", "Alone time", []);
    await hostPlan("p3", "cat", "Cat's party", ["angel"]);
    await shareList("l1", "angel", "Groceries", ["cat"]);
    const { status, body } = await call("angel", "GET", "/v1/account/losing");
    expect(status).toBe(200);
    expect(body).toEqual({
      plans: [{ title: "🥞 Brunch", people: 2 }], challenges: [], lists: [{ title: "Groceries", people: 1 }], plus: false,
    });
  });

  it("tells everyone on a hosted plan before it goes", async () => {
    await hostPlan("p1", "angel", "Brunch", ["cat", "diego"]);
    await env.DB.prepare(
      "INSERT INTO activity (id, account_id, at, title, body, mine) VALUES ('x', 'cat', ?1, 't', 'b', 0)",
    ).bind(now).run();
    const sent: { to: string[]; message: PushMessage }[] = [];
    const { deleteAccount } = await import("../src/auth");
    const response = await deleteAccount({ accountId: "angel" }, env, undefined, fetch, async (_env, to, message) => {
      sent.push({ to, message });
    });
    expect(response.status).toBe(200);
    expect(sent).toHaveLength(1);
    expect(sent[0].to.sort()).toEqual(["cat", "diego"]);
    expect(sent[0].message.body).toBe("Angel deleted their account, so 🥞 Brunch is cancelled for everyone.");
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM plan").first("n")).toBe(0);
  });
});

describe("settings for a new phone (S2)", () => {
  it("keeps the newest copy and hands it to the next phone", async () => {
    expect((await call("cat", "GET", "/v1/settings")).body).toEqual({ data: null });
    const first = await call("cat", "PUT", "/v1/settings", { data: "YWJj", updatedAt: "2026-12-28T10:00:00.000Z" });
    expect(first.body).toEqual({ data: "YWJj", updatedAt: "2026-12-28T10:00:00.000Z" });
    // An older phone's copy doesn't win.
    const older = await call("cat", "PUT", "/v1/settings", { data: "b2xk", updatedAt: "2026-12-27T10:00:00.000Z" });
    expect(older.body.data).toBe("YWJj");
    expect((await call("angel", "GET", "/v1/settings")).body).toEqual({ data: null });
    expect((await call("cat", "PUT", "/v1/settings", { data: "not base64!", updatedAt: now })).status).toBe(400);
  });

  it("goes with the account", async () => {
    await call("angel", "PUT", "/v1/settings", { data: "YWJj", updatedAt: now });
    const { deleteAccount } = await import("../src/auth");
    await deleteAccount({ accountId: "angel" }, env, undefined, fetch, async () => {});
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM account_settings").first("n")).toBe(0);
  });
});

describe("telling the owner about trouble (X1, X3)", () => {
  it("sends at most one server-error alert an hour", async () => {
    const sent: string[][] = [];
    const push = async (_env: unknown, to: string[]) => { sent.push(to); };
    const t = Date.parse(now);
    await serverError(env, "/v1/sync", push, t);
    await serverError(env, "/v1/sync", push, t + 10 * 60_000);
    await serverError(env, "/v1/sync", push, t + 61 * 60_000);
    expect(sent).toEqual([["cat"], ["cat"]]);
  });

  it("hears from a phone that couldn't reach wait. for a while", async () => {
    const short = await call("angel", "POST", "/v1/trouble", { minutes: 5, what: "backup" });
    expect(short.status).toBe(200);
    expect((await call("angel", "POST", "/v1/trouble", { minutes: "x" })).status).toBe(200);
    expect((await call("angel", "POST", "/v1/trouble", "nope")).status).toBe(200);
  });
});

describe("support messages (Y1)", () => {
  it("are only for the owner, newest first, and can be marked read", async () => {
    await env.DB.prepare(
      "INSERT INTO support_message (first_name, last_name, email, topic, message, created_at) VALUES ('Ana', 'R', 'a@b.co', 'A question', 'Hi', ?1)",
    ).bind(now).run();
    expect((await call("angel", "GET", "/v1/support/messages")).status).toBe(404);
    const list = await call("cat", "GET", "/v1/support/messages");
    expect(list.body.messages).toEqual([
      { id: 1, name: "Ana R", email: "a@b.co", topic: "A question", message: "Hi", createdAt: now, read: false },
    ]);
    await call("cat", "POST", "/v1/support/read", { id: 1 });
    expect((await call("cat", "GET", "/v1/support/messages")).body.messages[0].read).toBe(true);
  });

  it("emails a 'we got it' only when Resend is set up", async () => {
    const asks: any[] = [];
    const fetcher = (async (_url: string, init: RequestInit) => {
      asks.push(JSON.parse(String(init.body)));
      return new Response("{}", { status: 200 });
    }) as unknown as typeof fetch;
    const who = { first_name: "Ana", email: "a@b.co", topic: "A question", message: "Hi\nthere" };
    expect(await sendReceipt({}, who, fetcher)).toBe(false);
    expect(await sendReceipt({ RESEND_API_KEY: "k", SUPPORT_FROM: "hello@waitplanner.com" }, who, fetcher)).toBe(true);
    expect(asks[0]).toMatchObject({ from: "wait. <hello@waitplanner.com>", to: ["a@b.co"], subject: "We got your message" });
    expect(asks[0].text).toContain("> Hi\n> there");
  });
});

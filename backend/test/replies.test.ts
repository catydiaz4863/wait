// Chat replies that keep going after the phone leaves (src/replies.ts).
import { describe, expect, it } from "vitest";
import { ReplyRunner, replyPush, captureInBackground, replyRoute, type RepliesEnv } from "../src/replies";
import type { PushMessage } from "../src/push";
import { makeD1 } from "./d1";

/** Durable Object storage in memory, with the alarm kept to look at. */
function fakeState() {
  const data = new Map<string, unknown>();
  const state = {
    alarm: null as number | null,
    data,
    storage: {
      async get(key: string | string[]) {
        if (Array.isArray(key)) return new Map(key.filter((k) => data.has(k)).map((k) => [k, data.get(k)]));
        return data.get(key);
      },
      async put(key: string | Record<string, unknown>, value?: unknown) {
        if (typeof key === "string") data.set(key, value);
        else for (const [k, v] of Object.entries(key)) data.set(k, v);
      },
      async delete(key: string | string[]) {
        for (const k of Array.isArray(key) ? key : [key]) data.delete(k);
      },
      async deleteAll() { data.clear(); },
      async setAlarm(at: number) { state.alarm = at; },
    },
  };
  return state;
}

function setup() {
  const state = fakeState();
  const env = { DB: makeD1() } as RepliesEnv; // no AI key: every reply is "ai_not_configured"
  const runner = new ReplyRunner(state as unknown as DurableObjectState, env);
  const pushes: PushMessage[] = [];
  runner.push = async (_env, _ids, message) => { pushes.push(message); };
  return { state, runner, pushes };
}

const message = JSON.stringify({ text: "dentist tuesday at 3", now: "2026-12-28T10:00:00-05:00", timeZone: "America/New_York" });

describe("ReplyRunner", () => {
  it("runs the reply in its alarm, keeps it for an hour, then forgets it", async () => {
    const { state, runner, pushes } = setup();
    await runner.start("a1", "r-0001", message, null);
    expect(state.alarm).not.toBeNull();
    expect(await runner.wait(0)).toBeNull();
    expect(JSON.parse((await runner.status())!)).toEqual({ status: "working" });

    await runner.alarm();
    const saved = JSON.parse((await runner.wait(0))!);
    expect(saved).toEqual({ code: 503, reply: { error: "ai_not_configured" } });
    expect([...state.data.keys()].some((key) => key.startsWith("piece:"))).toBe(false); // the message isn't kept
    expect(pushes).toEqual([]); // I never left
    expect(state.alarm! - Date.now()).toBeGreaterThan(50 * 60_000);

    await runner.alarm(); // an hour later
    expect(state.data.size).toBe(0);
    expect(await runner.status()).toBeNull();
  });

  it("wakes a waiting request as soon as the reply is saved", async () => {
    const { runner } = setup();
    await runner.start("a1", "r-0002", message, null);
    const waiting = runner.wait(60_000);
    await runner.alarm();
    expect(JSON.parse((await waiting)!).code).toBe(503);
  });

  it("pushes once when I left before it finished", async () => {
    const { runner, pushes } = setup();
    await runner.start("a1", "r-0003", message, null);
    expect(await runner.setAway(true)).toBe(true);
    await runner.alarm();
    await runner.setAway(true);
    expect(pushes).toEqual([{ title: "wait. couldn't finish that", body: "Tap to try again.", source: "chat", replyId: "r-0003" }]);
  });

  it("doesn't push when I came back before it finished", async () => {
    const { runner, pushes } = setup();
    await runner.start("a1", "r-0004", message, null);
    await runner.setAway(true);
    await runner.setAway(false);
    await runner.alarm();
    expect(pushes).toEqual([]);
  });

  it("pushes when I leave after it finished but before I saw it, not after", async () => {
    const seen = setup();
    await seen.runner.start("a1", "r-0005", message, null);
    await seen.runner.alarm();
    await seen.runner.status(); // picked up
    await seen.runner.setAway(true);
    expect(seen.pushes).toEqual([]);

    const unseen = setup();
    await unseen.runner.start("a1", "r-0006", message, null);
    await unseen.runner.alarm();
    await unseen.runner.setAway(true);
    expect(unseen.pushes.length).toBe(1);
  });

  it("doesn't start again for the same message, and keeps big messages in pieces", async () => {
    const { state, runner } = setup();
    const big = JSON.stringify({ text: "x", now: "2026-12-28T10:00:00-05:00", timeZone: "UTC", images: [{ mediaType: "image/jpeg", data: "a".repeat(1_200_000) }] });
    await runner.start("a1", "r-0007", big, null);
    expect([...state.data.keys()].filter((key) => key.startsWith("piece:")).length).toBe(3);
    state.alarm = null;
    await runner.start("a1", "r-0007", message, null);
    expect(state.alarm).toBeNull();
  });

  it("answers a message that isn't JSON with bad_request", async () => {
    const { runner } = setup();
    await runner.start("a1", "r-0008", "{not json", null);
    await runner.alarm();
    expect(JSON.parse((await runner.wait(0))!)).toEqual({ code: 400, reply: { error: "bad_request" } });
  });
});

describe("replyPush", () => {
  it("shows talk, not changes", () => {
    expect(replyPush({ code: 200, reply: { answer: "You're free after 6.", summary: "", question: "" } }))
      .toEqual({ title: "wait. replied", body: "You're free after 6." });
    expect(replyPush({ code: 200, reply: { answer: "", summary: "Added the dentist Tuesday at 3.", question: "" } }))
      .toEqual({ title: "wait. replied", body: "Tap to see it." });
    expect(replyPush({ code: 502, reply: { error: "ai_error" } }).title).toBe("wait. couldn't finish that");
  });
});

describe("without the REPLIES binding", () => {
  it("leaves /v1/capture as it was", async () => {
    const env = { DB: makeD1() } as RepliesEnv;
    const request = new Request("https://wait.test/v1/capture", { method: "POST", headers: { "X-Wait-Reply-Id": "r-0009" }, body: message });
    expect(await captureInBackground(request, env, "a1")).toBeNull();
    const status = await replyRoute(new Request("https://wait.test/v1/capture/reply/r-0009"), env, "a1", "/v1/capture/reply/r-0009");
    expect(status?.status).toBe(404);
  });
});

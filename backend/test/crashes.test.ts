// Crash reports: kept without an account, capped, and only the owner reads them.
import { beforeEach, describe, expect, it } from "vitest";
import worker, { type Env } from "../src/index";
import { sha256Hex } from "../src/auth";
import { summary } from "../src/crashes";
import { makeD1 } from "./d1";

let env: Env;

async function account(id: string): Promise<void> {
  await env.DB.prepare("INSERT INTO account (id, apple_sub, created_at) VALUES (?1, ?2, ?3)")
    .bind(id, `sub-${id}`, new Date().toISOString()).run();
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

const crash = {
  diagnosticMetaData: { appVersion: "1.0", appBuildVersion: "12", osVersion: "iPhone OS 26.1", deviceType: "iPhone17,1", exceptionType: 1, signal: 11 },
  callStackTree: { callStacks: [] },
};

beforeEach(async () => {
  env = { DB: makeD1() } as Env;
  await account("cat");
  await account("jenny");
});

describe("crash reports", () => {
  it("keeps a summary with no account id, and only the owner can list them", async () => {
    expect((await call("jenny", "POST", "/v1/crashes", { kind: "crash", diagnostic: crash })).status).toBe(200);
    const row = await env.DB.prepare("SELECT * FROM crash_report").first<any>();
    expect(row).toMatchObject({ kind: "crash", app_version: "1.0 (12)", device: "iPhone17,1", summary: "EXC_BAD_ACCESS (SIGSEGV)" });
    expect(JSON.stringify(row)).not.toContain("jenny");

    expect((await call("jenny", "GET", "/v1/crashes")).status).toBe(404);
    const list = (await call("cat", "GET", "/v1/crashes")).body.crashes;
    expect(list).toHaveLength(1);
    expect(list[0]).not.toHaveProperty("body");
  });

  it("takes only crashes and hangs, and at most 10 a day from a phone", async () => {
    expect((await call("jenny", "POST", "/v1/crashes", { kind: "other", diagnostic: crash })).status).toBe(400);
    expect((await call("jenny", "POST", "/v1/crashes", { kind: "crash", diagnostic: "x" })).status).toBe(400);
    for (let i = 0; i < 10; i++) {
      expect((await call("jenny", "POST", "/v1/crashes", { kind: "hang", diagnostic: { diagnosticMetaData: { hangDuration: "3.2 sec" } } })).status).toBe(200);
    }
    expect((await call("jenny", "POST", "/v1/crashes", { kind: "hang", diagnostic: {} })).status).toBe(429);
    expect((await call("cat", "POST", "/v1/crashes", { kind: "hang", diagnostic: {} })).status).toBe(200);
    expect((await call("jenny", "DELETE", "/v1/account")).status).toBe(200);
    expect(await env.DB.prepare("SELECT COUNT(*) AS n FROM crash_use WHERE account_id = 'jenny'").first("n")).toBe(0);
  });

  it("names what happened", () => {
    expect(summary("hang", { hangDuration: "3.2 sec" })).toBe("Hang 3.2 sec");
    expect(summary("crash", { exceptionType: 10, signal: 6, terminationReason: "Namespace SIGNAL" })).toBe("EXC_CRASH (SIGABRT) Namespace SIGNAL");
    expect(summary("crash", {})).toBe("Crash");
  });
});

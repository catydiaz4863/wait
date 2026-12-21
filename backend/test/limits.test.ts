// Telling the owner about AI limits: once, and never who or what they asked.
import { describe, expect, it } from "vitest";
import { ownerAlerts, tellOwner, type CaptureEnv } from "../src/capture";
import type { PushMessage } from "../src/push";
import { makeD1 } from "./d1";

const M = 1_000_000;
const base = { budget: 20, accountBudget: 2, atLimitToday: 0 };

describe("owner alerts", () => {
  it("says so once, on the call that reaches a person's limit", () => {
    expect(ownerAlerts({ ...base, costMicro: 0.1 * M, totalMicro: 3 * M, accountMicro: 1.9 * M })).toEqual([]);
    expect(ownerAlerts({ ...base, atLimitToday: 1, costMicro: 0.2 * M, totalMicro: 3 * M, accountMicro: 2.05 * M }))
      .toEqual(["🤖 Someone hit their AI limit today (1 person so far)"]);
    // Already past it before this call: nothing new.
    expect(ownerAlerts({ ...base, atLimitToday: 1, costMicro: 0.1 * M, totalMicro: 3 * M, accountMicro: 2.2 * M })).toEqual([]);
    expect(ownerAlerts({ ...base, atLimitToday: 3, costMicro: 0.2 * M, totalMicro: 3 * M, accountMicro: 2 * M }))
      .toEqual(["🤖 Someone hit their AI limit today (3 people so far)"]);
  });

  it("warns at 80% of everyone's limit, once", () => {
    expect(ownerAlerts({ ...base, costMicro: 0.3 * M, totalMicro: 16.1 * M, accountMicro: 1 * M }))
      .toEqual(["🤖 AI today: $16.10 of $20"]);
    expect(ownerAlerts({ ...base, costMicro: 0.3 * M, totalMicro: 16.5 * M, accountMicro: 1 * M })).toEqual([]);
  });

  it("goes only to the owner, and only when there is one", async () => {
    const DB = makeD1();
    const day = "2026-12-21";
    await DB.prepare("INSERT INTO account_spend (account_id, day, micro_usd, calls) VALUES ('angel', ?1, ?2, 9)")
      .bind(day, 2.1 * M).run();
    const sent: { to: string[]; message: PushMessage }[] = [];
    const push = async (_env: unknown, to: string[], message: PushMessage) => { sent.push({ to, message }); };

    await tellOwner({ DB } as CaptureEnv, day, 0.2 * M, 3 * M, 2.1 * M, 20, 2, push);
    expect(sent).toEqual([]);

    await tellOwner({ DB, OWNER_ACCOUNT_ID: "cat" } as CaptureEnv, day, 0.2 * M, 3 * M, 2.1 * M, 20, 2, push);
    expect(sent).toHaveLength(1);
    expect(sent[0].to).toEqual(["cat"]);
    expect(sent[0].message.title).toBe("🤖 Someone hit their AI limit today (1 person so far)");
    expect(JSON.stringify(sent[0].message)).not.toMatch(/angel/i);
  });
});

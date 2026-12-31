// Who gets what: the owner and comp accounts, beta testers for 6 months after launch,
// App Store subscriptions (real ones, not TestFlight's free test purchases), then Free.
import { describe, expect, it } from "vitest";
import type { StoreTransaction } from "../src/appstore";
import { StoreError } from "../src/appstore";
import { appStoreNotification, chatChoice, viewAs, LIMITS, productTier, saveSubscriptions, tierFor, type TierEnv } from "../src/tiers";
import { makeD1 } from "./d1";

async function setup(launch?: string) {
  const DB = makeD1();
  const add = (id: string, created: string, comp = 0) =>
    DB.prepare("INSERT INTO account (id, apple_sub, created_at, comp) VALUES (?1, ?2, ?3, ?4)").bind(id, `sub-${id}`, created, comp).run();
  await add("cat", "2026-12-01T00:00:00Z");           // the owner: the first account
  await add("angel", "2026-12-02T00:00:00Z", 1);      // comp
  await add("tester", "2026-12-10T00:00:00Z");        // beta tester
  await add("new", "2027-02-01T00:00:00Z");           // signed up after launch
  const env: TierEnv = { DB, LAUNCH_DATE: launch };
  return { DB, env };
}

const at = (iso: string) => new Date(iso);

describe("tiers", () => {
  it("gives everyone everything before launch", async () => {
    const { env } = await setup();
    const before = await tierFor(env, "new");
    expect(before).toMatchObject({ why: "beta", limits: { messages: null, smart: null } });
    expect(before.until).toBeUndefined(); // nothing for sale yet
    const { env: later } = await setup("2027-01-15");
    // Once the date is set, the app can sell (for Apple's review), but nobody loses anything yet.
    expect(await tierFor(later, "new", at("2027-01-10T00:00:00Z")))
      .toMatchObject({ tier: "photos", why: "beta", until: "2027-07-15T00:00:00.000Z", limits: { smart: null } });
  });

  it("keeps the owner and comp accounts free forever, without daily counts", async () => {
    const { env } = await setup("2027-01-15");
    const far = at("2030-01-01T00:00:00Z");
    expect(await tierFor(env, "cat", far)).toMatchObject({ tier: "photos", why: "owner", limits: { messages: null, smart: null } });
    expect(await tierFor(env, "angel", far)).toMatchObject({ tier: "photos", why: "comp", limits: { smart: null } });
  });

  it("gives beta testers 6 months after launch, then Free", async () => {
    const { env } = await setup("2027-01-15");
    expect(await tierFor(env, "tester", at("2027-07-14T00:00:00Z")))
      .toMatchObject({ tier: "photos", why: "beta", until: "2027-07-15T00:00:00.000Z" });
    expect(await tierFor(env, "tester", at("2027-07-15T00:00:00Z"))).toMatchObject({ tier: "free", why: "free" });
    expect(await tierFor(env, "new", at("2027-02-02T00:00:00Z"))).toMatchObject({ tier: "free" });
  });

  it("counts subscriptions (test ones too, for Apple's review) until they run out", async () => {
    const { DB, env } = await setup("2027-01-15");
    const add = (id: string, tier: string, expires: string, environment = "Production", revoked = 0) =>
      DB.prepare(`INSERT INTO subscription VALUES (?1, 'new', ?2, ?3, ?4, ?5, ?6, '2027-02-01T00:00:00Z')`)
        .bind(id, `com.waitplanner.wait.${tier}.monthly`, tier, expires, environment, revoked).run();
    await add("t1", "plus", "2027-03-01T00:00:00.000Z");
    await add("t2", "photos", "2027-03-01T00:00:00.000Z", "Sandbox");
    await add("t3", "photos", "2027-03-01T00:00:00.000Z", "Production", 1);
    const now = at("2027-02-15T00:00:00Z");
    expect(await tierFor(env, "new", now)).toMatchObject({ tier: "photos", why: "subscription", until: "2027-03-01T00:00:00.000Z" });
    await DB.prepare("DELETE FROM subscription WHERE original_transaction_id = 't2'").run();
    expect(await tierFor(env, "new", now)).toMatchObject({ tier: "plus", why: "subscription" });
    // Before launch, a reviewer who bought Plus sees Plus; everyone else keeps everything.
    expect(await tierFor(env, "new", at("2027-01-10T00:00:00Z"))).toMatchObject({ tier: "plus", why: "subscription" });
    expect(await tierFor(env, "cat2", at("2027-01-10T00:00:00Z"))).toMatchObject({ tier: "photos", why: "beta" });
    expect(await tierFor(env, "new", at("2027-03-02T00:00:00Z"))).toMatchObject({ tier: "free" });
  });

  it("lets only the owner view the app as another plan", async () => {
    const { env } = await setup("2027-01-15");
    const owner = await tierFor(env, "cat");
    expect(viewAs(owner, "free")).toMatchObject({ tier: "free", limits: { messages: 20 } });
    expect(viewAs(owner, "plus")).toMatchObject({ tier: "plus", limits: { smart: 20 } });
    expect(viewAs(owner, "gold")).toBe(owner);
    const angel = await tierFor(env, "angel");
    expect(viewAs(angel, "free")).toBe(angel);
  });

  it("knows the product ids", () => {
    expect(productTier("com.waitplanner.wait.plus.yearly", "com.waitplanner.wait")).toBe("plus");
    expect(productTier("com.waitplanner.wait.photos.monthly", "com.waitplanner.wait")).toBe("photos");
    expect(productTier("com.other.app.plus.yearly", "com.waitplanner.wait")).toBeNull();
    expect(productTier("com.waitplanner.wait.gold", "com.waitplanner.wait")).toBeNull();
  });
});

describe("the chat's daily limits", () => {
  const none = { calls: 0, smartCalls: 0, images: 0, micro: 0 };
  const chat = { images: 0, mode: "chat" };

  it("gives Free 20 messages on the fast AI, 3 photos, no debrief", () => {
    expect(chatChoice(LIMITS.free, none, chat)).toEqual({ ok: true, smart: false });
    expect(chatChoice(LIMITS.free, { ...none, calls: 20 }, chat)).toMatchObject({ ok: false, error: "free_limit" });
    expect(chatChoice(LIMITS.free, { ...none, images: 2 }, { images: 1, mode: "chat" })).toMatchObject({ ok: true });
    expect(chatChoice(LIMITS.free, { ...none, images: 2 }, { images: 2, mode: "chat" })).toMatchObject({ error: "photo_limit" });
    expect(chatChoice(LIMITS.free, none, { images: 0, mode: "debrief" })).toMatchObject({ status: 402, error: "plus_needed" });
  });

  it("gives Plus 20 smart messages, then the fast AI", () => {
    expect(chatChoice(LIMITS.plus, { ...none, calls: 50, smartCalls: 19 }, chat)).toEqual({ ok: true, smart: true });
    expect(chatChoice(LIMITS.plus, { ...none, calls: 50, smartCalls: 20 }, chat)).toEqual({ ok: true, smart: false });
    expect(chatChoice(LIMITS.plus, none, { images: 0, mode: "debrief" })).toMatchObject({ ok: true });
  });

  it("lets Free paste about 650 words and the paid tiers about 3,000", () => {
    const pasted = (chars: number) => ({ images: 0, mode: "chat", chars });
    expect(chatChoice(LIMITS.free, none, pasted(4000))).toMatchObject({ ok: true });
    expect(chatChoice(LIMITS.free, none, pasted(4001))).toMatchObject({ ok: false, status: 413, error: "too_long" });
    // Too long is said before "that's today's 20", so nobody is told to wait for nothing.
    expect(chatChoice(LIMITS.free, { ...none, calls: 20 }, pasted(5000))).toMatchObject({ error: "too_long" });
    expect(chatChoice(LIMITS.plus, none, pasted(20000))).toMatchObject({ ok: true });
    expect(chatChoice(LIMITS.photos, none, pasted(20001))).toMatchObject({ error: "too_long" });
    // The debrief keeps its own 12,000 (capture.ts).
    expect(chatChoice(LIMITS.plus, none, { images: 0, mode: "debrief", chars: 11000 })).toMatchObject({ ok: true });
  });

  it("still stops at the day's dollars", () => {
    expect(chatChoice(LIMITS.plus, { ...none, micro: 2_000_000 }, chat)).toMatchObject({ error: "daily_budget_reached" });
    expect(chatChoice(LIMITS.free, { ...none, micro: 100_000 }, chat)).toMatchObject({ error: "daily_budget_reached" });
  });
});

describe("saving subscriptions", () => {
  const base: StoreTransaction = {
    originalTransactionId: "o1", transactionId: "x1", productId: "com.waitplanner.wait.plus.monthly",
    bundleId: "com.waitplanner.wait", expiresDate: Date.parse("2099-03-01T00:00:00Z"), environment: "Production",
  };
  const post = (transactions: unknown) =>
    new Request("https://x/v1/subscription", { method: "POST", body: JSON.stringify({ transactions }) });
  const fake = (byJws: Record<string, StoreTransaction>) => async (jws: string) => {
    if (!byJws[jws]) throw new StoreError("bad signature");
    return byJws[jws];
  };

  it("saves a purchase, keeps the later renewal, and answers with the new tier", async () => {
    const { DB, env } = await setup("2026-01-01");
    const renewal = { ...base, transactionId: "x2", productId: "com.waitplanner.wait.photos.monthly", expiresDate: Date.parse("2099-04-01T00:00:00Z") };
    const verify = fake({ a: base, b: renewal });
    let response = await saveSubscriptions(post(["a"]), env, "new", verify);
    expect(await response.json()).toMatchObject({ tier: "plus", why: "subscription" });
    response = await saveSubscriptions(post(["b"]), env, "new", verify);
    expect(await response.json()).toMatchObject({ tier: "photos" });
    // The old one again doesn't undo the renewal.
    await saveSubscriptions(post(["a"]), env, "new", verify);
    const row = await DB.prepare("SELECT tier, expires_at FROM subscription").first<{ tier: string; expires_at: string }>();
    expect(row).toEqual({ tier: "photos", expires_at: "2099-04-01T00:00:00.000Z" });
  });

  it("ends a refunded subscription", async () => {
    const { env } = await setup("2026-01-01");
    const verify = fake({ a: base, r: { ...base, revocationDate: Date.now() } });
    await saveSubscriptions(post(["a"]), env, "new", verify);
    const response = await saveSubscriptions(post(["r"]), env, "new", verify);
    expect(await response.json()).toMatchObject({ tier: "free" });
  });

  it("refuses forged, foreign and someone else's subscriptions", async () => {
    const { env } = await setup("2026-01-01");
    const verify = fake({ a: base, other: { ...base, originalTransactionId: "o2", bundleId: "com.other" } });
    expect((await saveSubscriptions(post(["forged"]), env, "new", verify)).status).toBe(400);
    expect((await saveSubscriptions(post(["other"]), env, "new", verify)).status).toBe(400);
    expect((await saveSubscriptions(post("a"), env, "new", verify)).status).toBe(400);
    await saveSubscriptions(post(["a"]), env, "new", verify);
    expect((await saveSubscriptions(post(["a"]), env, "tester", verify)).status).toBe(409);
  });

  it("moves the subscription to whoever taps Restore purchases (M3)", async () => {
    const { DB, env } = await setup("2026-01-01");
    const verify = fake({ a: base });
    await saveSubscriptions(post(["a"]), env, "new", verify);
    const restore = new Request("https://x/v1/subscription", {
      method: "POST", body: JSON.stringify({ transactions: ["a"], restore: true }),
    });
    const response = await saveSubscriptions(restore, env, "tester", verify);
    expect(await response.json()).toMatchObject({ tier: "plus", why: "subscription" });
    expect(await DB.prepare("SELECT account_id FROM subscription").first("account_id")).toBe("tester");
    expect(await tierFor(env, "new")).toMatchObject({ tier: "free" });
  });
});

describe("App Store Server Notifications", () => {
  const base: StoreTransaction = {
    originalTransactionId: "o1", transactionId: "x1", productId: "com.waitplanner.wait.plus.monthly",
    bundleId: "com.waitplanner.wait", expiresDate: Date.parse("2099-03-01T00:00:00Z"), environment: "Production",
  };
  const note = (signedPayload: unknown) =>
    new Request("https://x/v1/appstore/notifications", { method: "POST", body: JSON.stringify({ signedPayload }) });
  const payloads: Record<string, Record<string, unknown>> = {
    refund: { notificationType: "REFUND", data: { signedTransactionInfo: "refunded" } },
    test: { notificationType: "TEST", data: {} },
    stranger: { notificationType: "DID_RENEW", data: { signedTransactionInfo: "stranger" } },
    grace: { notificationType: "DID_FAIL_TO_RENEW", subtype: "GRACE_PERIOD",
      data: { signedTransactionInfo: "lapsed", signedRenewalInfo: "renewal" } },
    renewal: { gracePeriodExpiresDate: Date.parse("2099-03-17T00:00:00Z") },
  };
  const verify = async (jws: string) => {
    if (!payloads[jws]) throw new StoreError("bad signature");
    return payloads[jws];
  };
  const verifyTx = async (jws: string) => ({
    refunded: { ...base, revocationDate: Date.now() },
    stranger: { ...base, originalTransactionId: "o9" },
    lapsed: base,
  } as Record<string, StoreTransaction>)[jws];

  it("keeps Plus on through a billing grace period", async () => {
    const { DB, env } = await setup("2026-01-01");
    await saveSubscriptions(
      new Request("https://x", { method: "POST", body: JSON.stringify({ transactions: ["a"] }) }),
      env, "new", async () => base);
    expect((await appStoreNotification(note("grace"), env, verify, verifyTx)).status).toBe(200);
    expect(await DB.prepare("SELECT expires_at FROM subscription").first<string>("expires_at")).toBe("2099-03-17T00:00:00.000Z");
    // The phone sending the old transaction again doesn't cut the grace period short.
    await saveSubscriptions(
      new Request("https://x", { method: "POST", body: JSON.stringify({ transactions: ["a"] }) }),
      env, "new", async () => base);
    expect(await DB.prepare("SELECT expires_at FROM subscription").first<string>("expires_at")).toBe("2099-03-17T00:00:00.000Z");
  });

  it("ends a refunded subscription while the app is closed", async () => {
    const { DB, env } = await setup("2026-01-01");
    await saveSubscriptions(
      new Request("https://x", { method: "POST", body: JSON.stringify({ transactions: ["a"] }) }),
      env, "new", async () => base);
    expect((await tierFor(env, "new")).tier).toBe("plus");
    const response = await appStoreNotification(note("refund"), env, verify, verifyTx);
    expect(response.status).toBe(200);
    expect((await tierFor(env, "new")).tier).toBe("free");
    expect(await DB.prepare("SELECT revoked FROM subscription").first<number>("revoked")).toBe(1);
  });

  it("answers Apple's test, ignores subscriptions no phone sent, refuses forgeries", async () => {
    const { DB, env } = await setup("2026-01-01");
    expect((await appStoreNotification(note("test"), env, verify, verifyTx)).status).toBe(200);
    expect((await appStoreNotification(note("stranger"), env, verify, verifyTx)).status).toBe(200);
    expect(await DB.prepare("SELECT COUNT(*) AS n FROM subscription").first<number>("n")).toBe(0);
    expect((await appStoreNotification(note("forged"), env, verify, verifyTx)).status).toBe(400);
  });
});

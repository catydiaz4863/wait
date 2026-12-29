// Paid tiers: Free, Plus, and Plus + Photos.
//
//   GET  /v1/tier          → what this account gets today                       (auth)
//   POST /v1/subscription  → { transactions: [signed StoreKit transactions] }    (auth)
//                            → the same as GET /v1/tier, after saving them
//
// Who gets what, first match wins:
//   1. The owner (the first account) and accounts marked comp = 1: everything, always.
//   2. Before LAUNCH_DATE (or while it isn't set): everyone gets everything (the beta).
//   3. Accounts made before LAUNCH_DATE (the beta testers): everything until
//      BETA_MONTHS (6) months after it.
//   4. An App Store subscription that hasn't run out.
//   5. Free.
//
// Sandbox (test) purchases count, because Apple's reviewers buy that way. TestFlight test
// subscriptions stop renewing after a few days, so a tester can't keep one for free.

import { StoreError, verifySigned, verifyTransaction, type StoreTransaction } from "./appstore";
import { ownerId } from "./owner";

export type Tier = "free" | "plus" | "photos";
export type TierWhy = "owner" | "comp" | "beta" | "subscription" | "free";

export type TierEnv = {
  DB: D1Database;
  /** The day the App Store version comes out, YYYY-MM-DD. Unset: still in beta. */
  LAUNCH_DATE?: string;
  /** How long beta testers keep everything after launch. */
  BETA_MONTHS?: string;
  APPLE_BUNDLE_ID?: string;
  /** Tests only: a stand-in for Apple's root certificate. */
  STORE_ROOT_SHA256?: string;
};

export type TierInfo = {
  tier: Tier;
  why: TierWhy;
  /** When this runs out (beta or subscription), ISO time. */
  until?: string;
  limits: Limits;
};

export type Limits = {
  /** Chat messages a day; null = no count, only the dollar limit. */
  messages: number | null;
  /** Messages a day on the smart AI; after that, the fast one. null = no limit. */
  smart: number | null;
  /** Photos the chat reads a day. */
  photos: number;
  /** The evening debrief and other Plus extras. */
  plus: boolean;
  /** Pictures on list items, Outfit of the day, photo diaries. */
  pictures: boolean;
  /** At most this many dollars of AI a day. */
  dollars: number;
  /** The longest chat message, in characters (a pasted wall of text). The debrief has its own. */
  chars: number;
};

const DEFAULT_BUNDLE_ID = "com.waitplanner.wait";
const DEFAULT_BETA_MONTHS = 6;

/** What each tier gets. Free costs about $0.15 a person a month on the fast AI. */
// chars: about 650 words on Free, about 3,000 on the paid tiers. Pasted text is cheap
// to read (20,000 characters is about $0.02 on the smart AI); the answer costs more.
export const LIMITS: Record<Tier, Limits> = {
  free: { messages: 20, smart: 0, photos: 3, plus: false, pictures: false, dollars: 0.1, chars: 4000 },
  plus: { messages: null, smart: 20, photos: 30, plus: true, pictures: false, dollars: 2, chars: 20000 },
  photos: { messages: null, smart: 20, photos: 30, plus: true, pictures: true, dollars: 2, chars: 20000 },
};
/** The owner and comp accounts: no daily counts, just the dollar guard. */
const UNLIMITED: Limits = { messages: null, smart: null, photos: 30, plus: true, pictures: true, dollars: 2, chars: 20000 };

/** App Store product ids (set up in App Store Connect, one subscription group). */
export const PRODUCTS: Record<string, Tier> = {
  "plus.monthly": "plus",
  "plus.yearly": "plus",
  "photos.monthly": "photos",
  "photos.yearly": "photos",
};

export function productTier(productId: string, bundleId: string): Tier | null {
  const prefix = `${bundleId}.`;
  if (!productId.startsWith(prefix)) return null;
  return PRODUCTS[productId.slice(prefix.length)] ?? null;
}

const RANK: Record<Tier, number> = { free: 0, plus: 1, photos: 2 };

// MARK: - Deciding

export async function tierFor(env: TierEnv, accountId: string, now = new Date()): Promise<TierInfo> {
  const account = await env.DB.prepare("SELECT created_at, comp FROM account WHERE id = ?1")
    .bind(accountId).first<{ created_at: string; comp: number }>();
  const owner = await ownerId(env);
  if (account && owner === accountId) return { tier: "photos", why: "owner", limits: UNLIMITED };
  if (account?.comp) return { tier: "photos", why: "comp", limits: UNLIMITED };

  const launch = launchDate(env);
  // Before launch everyone gets the top tier with no daily counts (the owner pays for it).
  // No LAUNCH_DATE yet: nothing is for sale. Once it's set (before submitting to Apple, so
  // the reviewer can buy), the app shows the buy screen and when the free time ends.
  if (!launch) return { tier: "photos", why: "beta", limits: UNLIMITED };
  const betaEnd = addMonths(launch, Number(env.BETA_MONTHS ?? DEFAULT_BETA_MONTHS));
  if (now < launch) {
    // Apple's reviewer buys before launch: show them what they bought.
    return (await subscriptionTier(env, accountId, now))
      ?? { tier: "photos", why: "beta", until: betaEnd.toISOString(), limits: UNLIMITED };
  }

  if (account && new Date(account.created_at) < launch && now < betaEnd) {
    return { tier: "photos", why: "beta", until: betaEnd.toISOString(), limits: LIMITS.photos };
  }

  return (await subscriptionTier(env, accountId, now)) ?? { tier: "free", why: "free", limits: LIMITS.free };
}

async function subscriptionTier(env: TierEnv, accountId: string, now: Date): Promise<TierInfo | null> {
  const rows = await env.DB.prepare(
    `SELECT tier, expires_at, environment FROM subscription
     WHERE account_id = ?1 AND revoked = 0 AND expires_at > ?2`,
  ).bind(accountId, now.toISOString()).all<{ tier: Tier; expires_at: string; environment: string }>();
  // Sandbox purchases count too: Apple's reviewers buy in the sandbox, against the real server.
  // TestFlight test subscriptions stop renewing on their own after a few days.
  const counted = rows.results.filter((row) => row.environment === "Production" || row.environment === "Sandbox");
  let best: { tier: Tier; expires_at: string } | null = null;
  for (const row of counted) {
    if (!(row.tier in RANK)) continue;
    if (!best || RANK[row.tier] > RANK[best.tier] || (row.tier === best.tier && row.expires_at > best.expires_at)) best = row;
  }
  return best ? { tier: best.tier, why: "subscription", until: best.expires_at, limits: LIMITS[best.tier] } : null;
}

function launchDate(env: TierEnv): Date | null {
  if (!env.LAUNCH_DATE || !/^\d{4}-\d{2}-\d{2}$/.test(env.LAUNCH_DATE)) return null;
  const date = new Date(`${env.LAUNCH_DATE}T00:00:00Z`);
  return Number.isNaN(date.getTime()) ? null : date;
}

function addMonths(date: Date, months: number): Date {
  const out = new Date(date);
  out.setUTCMonth(out.getUTCMonth() + (Number.isFinite(months) ? months : DEFAULT_BETA_MONTHS));
  return out;
}

/** The owner trying the app as another plan (Settings › wait. Plus › View the app as). Nobody else can. */
export function viewAs(info: TierInfo, asked: string | null): TierInfo {
  if (info.why !== "owner" || !asked || !(asked in LIMITS)) return info;
  const tier = asked as Tier;
  return { tier, why: tier === "free" ? "free" : "subscription", limits: LIMITS[tier] };
}

// MARK: - The chat's limits

export type DayUse = { calls: number; smartCalls: number; images: number; micro: number };

export type ChatChoice =
  | { ok: true; smart: boolean }
  | { ok: false; status: number; error: "free_limit" | "photo_limit" | "plus_needed" | "daily_budget_reached" | "too_long" };

/** Whether this message may go to the AI today, and to which one. */
export function chatChoice(
  limits: Limits, used: DayUse, request: { images: number; mode: string; chars?: number },
): ChatChoice {
  if (used.micro >= limits.dollars * 1_000_000) return { ok: false, status: 429, error: "daily_budget_reached" };
  if (request.mode === "debrief" && !limits.plus) return { ok: false, status: 402, error: "plus_needed" };
  // Before the message count: a message that's too long isn't spent.
  if (request.mode !== "debrief" && (request.chars ?? 0) > limits.chars) return { ok: false, status: 413, error: "too_long" };
  if (limits.messages !== null && used.calls >= limits.messages) return { ok: false, status: 429, error: "free_limit" };
  if (request.images > 0 && used.images + request.images > limits.photos) {
    return { ok: false, status: 429, error: "photo_limit" };
  }
  const smart = limits.smart === null || used.smartCalls < limits.smart;
  return { ok: true, smart };
}

// MARK: - Routes

export async function getTier(env: TierEnv, accountId: string): Promise<Response> {
  return Response.json(await tierFor(env, accountId));
}

/** The phone sends its current App Store subscriptions (at launch, after a purchase or renewal, on restore). */
export async function saveSubscriptions(
  request: Request, env: TierEnv, accountId: string,
  verify: (jws: string) => Promise<StoreTransaction> = (jws) =>
    verifyTransaction(jws, { rootSha256: env.STORE_ROOT_SHA256 }),
): Promise<Response> {
  let body: { transactions?: unknown; restore?: unknown };
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const list = body.transactions;
  if (!Array.isArray(list) || list.length > 10 || !list.every((t) => typeof t === "string" && t.length < 20_000)) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }

  const bundleId = env.APPLE_BUNDLE_ID ?? DEFAULT_BUNDLE_ID;
  const now = new Date().toISOString();
  for (const jws of list as string[]) {
    let transaction: StoreTransaction;
    try {
      transaction = await verify(jws);
    } catch (error) {
      if (error instanceof StoreError) {
        return Response.json({ error: "bad_transaction", detail: error.message }, { status: 400 });
      }
      throw error;
    }
    const tier = transaction.bundleId === bundleId ? productTier(transaction.productId, bundleId) : null;
    if (!tier || transaction.expiresDate === undefined) {
      return Response.json({ error: "bad_transaction", detail: "not a wait. subscription" }, { status: 400 });
    }
    // One subscription, one account: an Apple ID that pays for wait. pays for one person.
    // Tapping Restore purchases moves it to the account that's signed in now (M3): someone
    // who paid with one Apple ID and signs in to wait. with another still gets it.
    const holder = await env.DB.prepare("SELECT account_id FROM subscription WHERE original_transaction_id = ?1")
      .bind(transaction.originalTransactionId).first<string>("account_id");
    if (holder !== null && holder !== accountId) {
      if (body.restore !== true) return Response.json({ error: "subscription_elsewhere" }, { status: 409 });
      await env.DB.prepare("UPDATE subscription SET account_id = ?2, updated_at = ?3 WHERE original_transaction_id = ?1")
        .bind(transaction.originalTransactionId, accountId, now).run();
    }
    await saveTransaction(env, accountId, transaction, tier, now);
  }
  return Response.json(await tierFor(env, accountId));
}

// An older transaction sent again (from before a renewal) never shortens it; a refund always counts.
async function saveTransaction(env: TierEnv, accountId: string, transaction: StoreTransaction, tier: Tier, now: string) {
  await env.DB.prepare(
    `INSERT INTO subscription (original_transaction_id, account_id, product_id, tier, expires_at, environment, revoked, updated_at)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
     ON CONFLICT (original_transaction_id) DO UPDATE SET
       product_id = excluded.product_id, tier = excluded.tier, expires_at = excluded.expires_at,
       environment = excluded.environment, revoked = excluded.revoked, updated_at = excluded.updated_at
     WHERE excluded.expires_at >= subscription.expires_at OR excluded.revoked = 1`,
  ).bind(
    transaction.originalTransactionId, accountId, transaction.productId, tier,
    new Date(transaction.expiresDate ?? 0).toISOString(), transaction.environment,
    transaction.revocationDate !== undefined ? 1 : 0, now,
  ).run();
}

/**
 * App Store Server Notifications (version 2), set in App Store Connect as
 * https://waitplanner.com/v1/appstore/notifications for both Production and Sandbox.
 * Renewals, refunds and cancellations arrive here even while the app is closed.
 * Only subscriptions a phone already sent are updated: Apple doesn't say whose they are.
 */
export async function appStoreNotification(
  request: Request, env: TierEnv,
  verify: (jws: string) => Promise<Record<string, unknown>> = (jws) => verifySigned(jws, { rootSha256: env.STORE_ROOT_SHA256 }),
  verifyTx: (jws: string) => Promise<StoreTransaction> = (jws) => verifyTransaction(jws, { rootSha256: env.STORE_ROOT_SHA256 }),
): Promise<Response> {
  let body: { signedPayload?: unknown };
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  if (typeof body.signedPayload !== "string" || body.signedPayload.length > 50_000) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  let transaction: StoreTransaction;
  try {
    const payload = await verify(body.signedPayload);
    const data = payload.data as { signedTransactionInfo?: unknown; signedRenewalInfo?: unknown } | undefined;
    // TEST notifications and ones without a transaction: nothing to change.
    if (typeof data?.signedTransactionInfo !== "string") return Response.json({ ok: true });
    transaction = await verifyTx(data.signedTransactionInfo);
    // Billing grace period (DID_FAIL_TO_RENEW / GRACE_PERIOD): Apple keeps trying the card,
    // and they keep what they paid for until the grace period ends.
    if (typeof data.signedRenewalInfo === "string") {
      const renewal = await verify(data.signedRenewalInfo);
      const grace = renewal.gracePeriodExpiresDate;
      if (typeof grace === "number" && grace > (transaction.expiresDate ?? 0)) {
        transaction = { ...transaction, expiresDate: grace };
      }
    }
  } catch (error) {
    if (error instanceof StoreError) return Response.json({ error: "bad_notification" }, { status: 400 });
    throw error;
  }
  const bundleId = env.APPLE_BUNDLE_ID ?? DEFAULT_BUNDLE_ID;
  const tier = transaction.bundleId === bundleId ? productTier(transaction.productId, bundleId) : null;
  const holder = await env.DB.prepare("SELECT account_id FROM subscription WHERE original_transaction_id = ?1")
    .bind(transaction.originalTransactionId).first<string>("account_id");
  if (tier && holder !== null && transaction.expiresDate !== undefined) {
    await saveTransaction(env, holder, transaction, tier, new Date().toISOString());
  }
  return Response.json({ ok: true });
}

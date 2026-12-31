// wait. backend: a private sync server. Each account sees only its own data.
//
//   GET  /            → hello
//   GET  /health      → {"app":"wait.","ok":true}             (no auth)
//   GET  /privacy, /support, POST /support → public pages and the contact form   (no auth; see pages.ts)
//   POST /waitlist          → the website's Android "Notify me" box (no auth; see pages.ts)
//   POST /v1/auth/apple → Sign in with Apple → this phone's key (no auth; see auth.ts)
//   POST /v1/auth/signout → forget this phone's key and push address  (auth)
//   DELETE /v1/account → delete my account and all my data     (auth)
//   POST /v1/sync     → push changes, pull everything newer     (auth)
//   GET  /v1/export   → every item and event as JSON            (auth)
//   POST /v1/capture  → what I typed → clean items, via Claude  (auth; see capture.ts)
//   GET  /v1/capture/reply/<id>, POST …/away → a chat reply that kept going after I left (auth; see replies.ts)
//   POST /v1/transcribe → a voice note → text, via Workers AI   (auth; see transcribe.ts)
//   POST /v1/places/search, /v1/places/details → Google place search (auth; see places.ts)
//   /v1/friends…, /v1/shares… → friends, shared events and lists, nudges (auth; see friends.ts, shares.ts)
//   /v1/asks…         → "remind Angel to…": to-dos sent to a friend (auth; see asks.ts)
//   POST /v1/push/token → where to send this phone push notifications (auth; see push.ts)
//   POST /v1/cards      → the next day's big lock-screen cards (auth; see cards.ts)
//   POST /v1/crashes    → a crash or hang report, not linked to anyone (auth; see crashes.ts)
//   GET /v1/tier, POST /v1/subscription → Free / Plus / Plus + Photos (auth; see tiers.ts)
//   POST /v1/appstore/notifications → Apple's renewals and refunds (signed by Apple; see tiers.ts)
//   /v1/app/build, /v1/app/notice → "a new wait. is ready" for testers (auth; see updates.ts)
//   /v1/challenges…     → habit challenges with friends (auth; see challenges.ts)
//   /v1/plans…          → shared plans: polls in rounds, then RSVP (auth; see plans.ts)
//   /v1/link/<token>…   → the same plan for guests with the link (no auth; see plans.ts)
//   GET  /p/<token>     → the page guests open from the group chat (no auth; see guestpage.ts)
//
// Auth: `Authorization: Bearer <key>`, the key the phone got when it signed in
// (or, until it's removed, the old shared API_TOKEN, as the owner).

import { estimate, type EstimateEnv } from "./estimate";
import { block, handleReport, listReports, report, unblock } from "./block";
import { answerSee, askToSee, freeOf, pictureOf, saveBlocks, setFreeOff, setFreeShare, setPicture } from "./freetime";
import { deleteAccount, identify, signInWithApple, signOut, type AuthEnv, type Caller } from "./auth";
import { capture, type CaptureEnv } from "./capture";
import { captureInBackground, replyRoute, type RepliesEnv } from "./replies";
import { appStoreNotification, getTier, saveSubscriptions, type TierEnv } from "./tiers";
import { answerAsk, dropAsk, listAsks, nudgeAsk, sendAsk, setTrust } from "./asks";
import {
  acceptFriend, addFriend, declineFriend, listFriends, removeFriend, setBadges, setName, setVibe, type FriendsEnv,
} from "./friends";
import { placeDetails, placesSearch, type PlacesEnv } from "./places";
import {
  joinWaitlist, listSupportMessages, privacyPage, readSupportMessage, sendSupportMessage, supportPage, type PagesEnv,
} from "./pages";
import { accountLosing, getSettings, putSettings } from "./account";
import { reportTrouble, serverError } from "./trouble";
import { pingMyOtherPhones, savePushToken, sendLaterPushes } from "./push";
import { listActivity } from "./activity";
import { saveCards, sendDueCards } from "./cards";
import { listCrashes, saveCrash } from "./crashes";
import { guestPage } from "./guestpage";
import { noticeStatus, reportBuild, sendNotice, type UpdatesEnv } from "./updates";
import { guestRoute, listPlans, PLAN_ROUTES, tickPlans } from "./plans";
import {
  announce, answerShare, createShare, headingToStore, inviteToShare, nudgeNow, parseShareRows, pullShares,
  removeFromList, setScheduledNudges, setViewOnly, shareStatements, type ShareRowPush,
} from "./shares";
import { transcribe, type TranscribeEnv } from "./transcribe";
import { challengeRoute, tickChallenges, type ChallengesEnv } from "./challenges";
import { eraseDeleted } from "./sweep";

export interface Env extends CaptureEnv, RepliesEnv, EstimateEnv, TranscribeEnv, AuthEnv, PlacesEnv, FriendsEnv, PagesEnv, UpdatesEnv, TierEnv, ChallengesEnv {
  DB: D1Database;
}

type ItemPush = {
  id: string;
  updatedAt: string; // ISO 8601 UTC, milliseconds
  deletedAt: string | null;
  item: unknown; // the app's Item, stored as-is
};

type EventPush = {
  id: string;
  itemId: string;
  event: unknown;
};

/** Lists, list entries, … : anything besides items, kept as-is like items. */
type RecordPush = {
  kind: string;
  id: string;
  updatedAt: string;
  deletedAt: string | null;
  data: unknown;
};

type SyncRequest = {
  since: number;
  items: ItemPush[];
  events: EventPush[];
  records: RecordPush[];
  /** Changes to shared events and lists (see shares.ts). */
  shares: ShareRowPush[];
};

const RECORD_KINDS = new Set(["list", "listEntry", "memory", "habit", "habitCheck", "schedule", "circle", "link"]);

const MAX_ITEMS_PER_SYNC = 500;

// The Durable Object class must be exported from the Worker's main file.
export { ReplyRunner } from "./replies";

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);

    if (url.pathname === "/") {
      return text("wait. backend is running. Try /health\n");
    }
    if (url.pathname === "/health") {
      return Response.json({ app: "wait.", ok: true });
    }
    if (request.method === "GET" && (url.pathname === "/privacy" || url.pathname === "/support")) {
      return url.pathname === "/privacy" ? privacyPage(env) : supportPage(env);
    }
    if (url.pathname === "/v1/appstore/notifications" && request.method === "POST") {
      return appStoreNotification(request, env);
    }
    if (url.pathname === "/support" && request.method === "POST") {
      return sendSupportMessage(request, env);
    }
    if (url.pathname === "/waitlist" && request.method === "POST") {
      return joinWaitlist(request, env.DB);
    }

    if (url.pathname === "/v1/auth/apple" && request.method === "POST") {
      try {
        return await signInWithApple(request, env);
      } catch (error) {
        console.error("wait. sign-in error", error);
        await serverError(env, url.pathname);
        return Response.json({ error: "server_error" }, { status: 500 });
      }
    }

    if (request.method === "GET" && url.pathname.startsWith("/p/")) {
      return guestPage(url.pathname.slice(3)) ?? new Response("Not found", { status: 404 });
    }

    if (url.pathname.startsWith("/v1/link/")) {
      try {
        const response = await guestRoute(request, env, url.pathname);
        if (response) return response;
      } catch (error) {
        console.error("wait. link error", error);
        await serverError(env, url.pathname);
        return Response.json({ error: "server_error" }, { status: 500 });
      }
      return new Response("Not found", { status: 404 });
    }

    if (url.pathname.startsWith("/v1/")) {
      const caller = await identify(request, env);
      if (!caller) {
        return Response.json({ error: "unauthorized" }, { status: 401 });
      }
      try {
        if (url.pathname === "/v1/auth/signout" && request.method === "POST") {
          return await signOut(request, env);
        }
        if (url.pathname === "/v1/account" && request.method === "DELETE") {
          return await deleteAccount(caller, env, request);
        }
        if (url.pathname === "/v1/sync" && request.method === "POST") {
          return await sync(request, env, caller);
        }
        if (url.pathname === "/v1/export" && request.method === "GET") {
          return await exportAll(env, caller);
        }
        if (url.pathname === "/v1/capture" && request.method === "POST") {
          // With a reply id, it keeps going if I leave the app (replies.ts).
          return (await captureInBackground(request, env, caller.accountId)) ?? await capture(request, env, caller.accountId);
        }
        if (url.pathname.startsWith("/v1/capture/reply/")) {
          const response = await replyRoute(request, env, caller.accountId, url.pathname);
          if (response) return response;
        }
        if (url.pathname === "/v1/tier" && request.method === "GET") {
          return await getTier(env, caller.accountId);
        }
        if (url.pathname === "/v1/subscription" && request.method === "POST") {
          return await saveSubscriptions(request, env, caller.accountId);
        }
        if (url.pathname === "/v1/estimate" && request.method === "POST") {
          return await estimate(request, env, caller.accountId);
        }
        if (url.pathname === "/v1/transcribe" && request.method === "POST") {
          return await transcribe(request, env);
        }
        if (url.pathname === "/v1/places/search" && request.method === "POST") {
          return await placesSearch(request, env, caller.accountId);
        }
        if (url.pathname === "/v1/places/details" && request.method === "POST") {
          return await placeDetails(request, env, caller.accountId);
        }
        if (url.pathname === "/v1/plans" && request.method === "GET") {
          return await listPlans(env, caller.accountId);
        }
        if (url.pathname.startsWith("/v1/challenges")) {
          const response = await challengeRoute(request, env, caller.accountId, url.pathname);
          if (response) return response;
        }
        const planRoute = PLAN_ROUTES[`${request.method} ${url.pathname}`];
        if (planRoute) {
          return await planRoute(request, env, caller.accountId);
        }
        const friendRoute = FRIEND_ROUTES[`${request.method} ${url.pathname}`];
        if (friendRoute) {
          return await friendRoute(request, env, caller.accountId);
        }
      } catch (error) {
        console.error("wait. backend error", error);
        await serverError(env, url.pathname);
        return Response.json({ error: "server_error" }, { status: 500 });
      }
    }

    return new Response("Not found", { status: 404 });
  },

  // Every minute (the cron in wrangler.jsonc): big cards whose time came, shared plans' rounds,
  // challenges' Monday results,
  // and once an hour erasing old deletes.
  async scheduled(_controller: ScheduledController, env: Env, ctx: ExecutionContext): Promise<void> {
    ctx.waitUntil(sendDueCards(env).catch((error) => console.error("wait. cards cron failed", error)));
    ctx.waitUntil(tickPlans(env).catch((error) => console.error("wait. plans cron failed", error)));
    ctx.waitUntil(tickChallenges(env).catch((error) => console.error("wait. challenges cron failed", error)));
    // Once an hour: deletes from over a week ago are erased for good (51).
    ctx.waitUntil(eraseDeleted(env).catch((error) => console.error("wait. erase cron failed", error)));
    ctx.waitUntil(sendLaterPushes(env).catch((error) => console.error("wait. later pushes cron failed", error)));
  },
} satisfies ExportedHandler<Env>;

type Route = (request: Request, env: Env, accountId: string) => Promise<Response>;

const FRIEND_ROUTES: Record<string, Route> = {
  "GET /v1/friends": (_request, env, id) => listFriends(env, id),
  "GET /v1/activity": (_request, env, id) => listActivity(env, id),
  "POST /v1/friends/name": setName,
  "POST /v1/friends/add": (request, env, id) => addFriend(request, env, id),
  "POST /v1/friends/accept": (request, env, id) => acceptFriend(request, env, id),
  "POST /v1/friends/decline": declineFriend,
  "POST /v1/friends/remove": removeFriend,
  "POST /v1/friends/trust": setTrust,
  "GET /v1/asks": (_request, env, id) => listAsks(env, id),
  "POST /v1/asks": (request, env, id) => sendAsk(request, env, id),
  "POST /v1/asks/answer": (request, env, id) => answerAsk(request, env, id),
  "POST /v1/asks/nudge": (request, env, id) => nudgeAsk(request, env, id),
  "POST /v1/asks/drop": (request, env, id) => dropAsk(request, env, id),
  "POST /v1/shares": (request, env, id) => createShare(request, env, id),
  "POST /v1/shares/invite": (request, env, id) => inviteToShare(request, env, id),
  "POST /v1/shares/answer": (request, env, id) => answerShare(request, env, id),
  "POST /v1/shares/nudge": (request, env, id) => nudgeNow(request, env, id),
  "POST /v1/shares/nudges": setScheduledNudges,
  "POST /v1/shares/view-only": setViewOnly,
  "POST /v1/shares/remove": (request, env, id) => removeFromList(request, env, id),
  "POST /v1/shares/heading": (request, env, id) => headingToStore(request, env, id),
  "POST /v1/push/token": savePushToken,
  "POST /v1/cards": saveCards,
  "POST /v1/free/share": (request, env, id) => setFreeShare(request, env, id),
  "POST /v1/free/off": setFreeOff,
  "POST /v1/free/ask": (request, env, id) => askToSee(request, env, id),
  "POST /v1/free/answer": (request, env, id) => answerSee(request, env, id),
  "POST /v1/free/blocks": (request, env, id) => saveBlocks(request, env, id),
  "POST /v1/free/of": (request, env, id) => freeOf(request, env, id),
  "POST /v1/picture": setPicture,
  "POST /v1/vibe": setVibe,
  "POST /v1/badges": setBadges,
  "POST /v1/picture/of": pictureOf,
  "POST /v1/crashes": (request, env, id) => saveCrash(request, env, id),
  "GET /v1/crashes": (_request, env, id) => listCrashes(env, id),
  "POST /v1/friends/block": (request, env, id) => block(request, env, id),
  "POST /v1/friends/unblock": unblock,
  "POST /v1/friends/report": (request, env, id) => report(request, env, id),
  "GET /v1/reports": (_request, env, id) => listReports(env, id),
  "POST /v1/reports/handled": (request, env, id) => handleReport(request, env, id),
  "POST /v1/app/build": reportBuild,
  "GET /v1/app/notice": (_request, env, id) => noticeStatus(env, id),
  "POST /v1/app/notice": sendNotice,
  "GET /v1/account/losing": (_request, env, id) => accountLosing(env, id),
  "GET /v1/settings": (_request, env, id) => getSettings(env, id),
  "PUT /v1/settings": putSettings,
  "POST /v1/trouble": (request, env, id) => reportTrouble(request, env, id),
  "GET /v1/support/messages": (_request, env, id) => listSupportMessages(env, id),
  "POST /v1/support/read": readSupportMessage,
};

// MARK: - Sync

async function sync(request: Request, env: Env, caller: Caller): Promise<Response> {
  const owner = caller.accountId;
  let body: SyncRequest;
  try {
    body = parseSyncRequest(await request.json());
  } catch (error) {
    return Response.json({ error: "bad_request", detail: String(error) }, { status: 400 });
  }

  const current = (await env.DB.prepare("SELECT value FROM meta WHERE key = 'rev'").first<number>("value")) ?? 0;
  let cursor = current;

  let landed: ShareRowPush[] = [];
  if (body.items.length > 0 || body.events.length > 0 || body.records.length > 0 || body.shares.length > 0) {
    const rev = current + 1;
    const statements: D1PreparedStatement[] = [];

    for (const push of body.items) {
      // Last write wins: only replace the stored copy if this one is newer.
      statements.push(
        env.DB.prepare(
          // Someone else's row with the same id is never touched.
          `INSERT INTO item (id, data, updated_at, deleted_at, rev, account_id) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
           ON CONFLICT (id) DO UPDATE SET
             data = excluded.data, updated_at = excluded.updated_at,
             deleted_at = excluded.deleted_at, rev = excluded.rev
           WHERE excluded.updated_at > item.updated_at AND item.account_id = excluded.account_id`,
        ).bind(push.id, JSON.stringify(push.item), push.updatedAt, push.deletedAt, rev, owner),
      );
    }
    for (const push of body.events) {
      // Events are append-only history.
      statements.push(
        env.DB.prepare(
          "INSERT INTO item_event (id, item_id, data, rev, account_id) VALUES (?1, ?2, ?3, ?4, ?5) ON CONFLICT (id) DO NOTHING",
        ).bind(push.id, push.itemId, JSON.stringify(push.event), rev, owner),
      );
    }
    for (const push of body.records) {
      statements.push(
        env.DB.prepare(
          `INSERT INTO record (kind, id, data, updated_at, deleted_at, rev, account_id) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
           ON CONFLICT (kind, id) DO UPDATE SET
             data = excluded.data, updated_at = excluded.updated_at,
             deleted_at = excluded.deleted_at, rev = excluded.rev
           WHERE excluded.updated_at > record.updated_at AND record.account_id = excluded.account_id`,
        ).bind(push.kind, push.id, JSON.stringify(push.data), push.updatedAt, push.deletedAt, rev, owner),
      );
    }
    const shared = shareStatements(env, owner, body.shares, rev);
    const sharedAt = statements.length;
    statements.push(...shared.statements);
    statements.push(
      env.DB.prepare(
        "INSERT INTO meta (key, value) VALUES ('rev', ?1) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
      ).bind(rev),
    );

    const results = await env.DB.batch(statements); // one transaction
    cursor = rev;
    landed = shared.announcements
      .filter((a) => (results[sharedAt + a.index]?.meta?.changes ?? 0) > 0)
      .map((a) => a.row);
  }
  if (landed.length > 0) await announce(env, owner, landed);
  // My other phones sync too, so they don't ring for what I just did here (N6).
  if (body.items.length > 0 || body.records.length > 0) {
    const mine = (request.headers.get("x-wait-push-token") ?? "").toLowerCase() || null;
    await pingMyOtherPhones(env, owner, mine);
  }

  const items = await env.DB.prepare("SELECT data FROM item WHERE account_id = ?1 AND rev > ?2 ORDER BY rev")
    .bind(owner, body.since).all<{ data: string }>();
  const events = await env.DB.prepare("SELECT data FROM item_event WHERE account_id = ?1 AND rev > ?2 ORDER BY rev")
    .bind(owner, body.since).all<{ data: string }>();
  const records = await env.DB.prepare("SELECT kind, data FROM record WHERE account_id = ?1 AND rev > ?2 ORDER BY rev")
    .bind(owner, body.since)
    .all<{ kind: string; data: string }>();

  return Response.json({
    cursor,
    items: items.results.map((row) => JSON.parse(row.data)),
    events: events.results.map((row) => JSON.parse(row.data)),
    records: records.results.map((row) => ({ kind: row.kind, data: JSON.parse(row.data) })),
    shares: await pullShares(env, owner, body.since),
  });
}

function parseSyncRequest(raw: unknown): SyncRequest {
  if (typeof raw !== "object" || raw === null) throw new Error("body must be an object");
  const body = raw as Record<string, unknown>;
  const since = body.since;
  const items = body.items ?? [];
  const events = body.events ?? [];
  const records = body.records ?? [];

  if (typeof since !== "number" || !Number.isInteger(since) || since < 0) throw new Error("since must be a non-negative integer");
  if (!Array.isArray(items) || !Array.isArray(events) || !Array.isArray(records)) {
    throw new Error("items, events and records must be arrays");
  }
  if (records.length > MAX_ITEMS_PER_SYNC * 2) throw new Error("too many changes in one sync");
  if (items.length > MAX_ITEMS_PER_SYNC || events.length > MAX_ITEMS_PER_SYNC * 4) throw new Error("too many changes in one sync");

  for (const item of items) {
    if (typeof item?.id !== "string" || typeof item?.updatedAt !== "string" || item.item === undefined) {
      throw new Error("each item needs id, updatedAt and item");
    }
    if (item.deletedAt !== null && item.deletedAt !== undefined && typeof item.deletedAt !== "string") {
      throw new Error("deletedAt must be a string or null");
    }
    item.deletedAt ??= null;
  }
  for (const event of events) {
    if (typeof event?.id !== "string" || typeof event?.itemId !== "string" || event.event === undefined) {
      throw new Error("each event needs id, itemId and event");
    }
  }
  for (const record of records) {
    if (!RECORD_KINDS.has(record?.kind) || typeof record?.id !== "string" || typeof record?.updatedAt !== "string" || record.data === undefined) {
      throw new Error("each record needs a known kind, id, updatedAt and data");
    }
    if (record.deletedAt !== null && record.deletedAt !== undefined && typeof record.deletedAt !== "string") {
      throw new Error("deletedAt must be a string or null");
    }
    record.deletedAt ??= null;
  }
  return {
    since, items: items as ItemPush[], events: events as EventPush[], records: records as RecordPush[],
    shares: parseShareRows(body.shares),
  };
}

// MARK: - Export

async function exportAll(env: Env, caller: Caller): Promise<Response> {
  const owner = caller.accountId;
  const items = await env.DB.prepare("SELECT data FROM item WHERE account_id = ?1 ORDER BY updated_at")
    .bind(owner).all<{ data: string }>();
  const events = await env.DB.prepare("SELECT data FROM item_event WHERE account_id = ?1 ORDER BY rev")
    .bind(owner).all<{ data: string }>();
  const records = await env.DB.prepare("SELECT kind, data FROM record WHERE account_id = ?1 ORDER BY updated_at")
    .bind(owner).all<{ kind: string; data: string }>();
  return Response.json({
    exportedAt: new Date().toISOString(),
    items: items.results.map((row) => JSON.parse(row.data)),
    events: events.results.map((row) => JSON.parse(row.data)),
    records: records.results.map((row) => ({ kind: row.kind, data: JSON.parse(row.data) })),
    shares: await pullShares(env, owner, 0),
  });
}

// MARK: - Helpers

function text(body: string): Response {
  return new Response(body, { headers: { "content-type": "text/plain; charset=utf-8" } });
}

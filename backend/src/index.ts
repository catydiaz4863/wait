// wait. backend: a private sync server for one person's data.
//
//   GET  /            → hello
//   GET  /health      → {"app":"wait.","ok":true}             (no auth)
//   POST /v1/sync     → push changes, pull everything newer     (auth)
//   GET  /v1/export   → every item and event as JSON            (auth)
//   POST /v1/capture  → what I typed → clean items, via Claude  (auth; see capture.ts)
//   POST /v1/transcribe → a voice note → text, via Workers AI   (auth; see transcribe.ts)
//
// Auth: `Authorization: Bearer <API_TOKEN>`, where API_TOKEN is a Worker secret.

import { capture, type CaptureEnv } from "./capture";
import { transcribe, type TranscribeEnv } from "./transcribe";

export interface Env extends CaptureEnv, TranscribeEnv {
  DB: D1Database;
  API_TOKEN: string;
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
};

const RECORD_KINDS = new Set(["list", "listEntry", "memory", "habit", "habitCheck"]);

const MAX_ITEMS_PER_SYNC = 500;

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);

    if (url.pathname === "/") {
      return text("wait. backend is running. Try /health\n");
    }
    if (url.pathname === "/health") {
      return Response.json({ app: "wait.", ok: true });
    }

    if (url.pathname.startsWith("/v1/")) {
      if (!(await isAuthorized(request, env))) {
        return Response.json({ error: "unauthorized" }, { status: 401 });
      }
      try {
        if (url.pathname === "/v1/sync" && request.method === "POST") {
          return await sync(request, env);
        }
        if (url.pathname === "/v1/export" && request.method === "GET") {
          return await exportAll(env);
        }
        if (url.pathname === "/v1/capture" && request.method === "POST") {
          return await capture(request, env);
        }
        if (url.pathname === "/v1/transcribe" && request.method === "POST") {
          return await transcribe(request, env);
        }
      } catch (error) {
        console.error("wait. backend error", error);
        return Response.json({ error: "server_error" }, { status: 500 });
      }
    }

    return new Response("Not found", { status: 404 });
  },
} satisfies ExportedHandler<Env>;

// MARK: - Sync

async function sync(request: Request, env: Env): Promise<Response> {
  let body: SyncRequest;
  try {
    body = parseSyncRequest(await request.json());
  } catch (error) {
    return Response.json({ error: "bad_request", detail: String(error) }, { status: 400 });
  }

  const current = (await env.DB.prepare("SELECT value FROM meta WHERE key = 'rev'").first<number>("value")) ?? 0;
  let cursor = current;

  if (body.items.length > 0 || body.events.length > 0 || body.records.length > 0) {
    const rev = current + 1;
    const statements: D1PreparedStatement[] = [];

    for (const push of body.items) {
      // Last write wins: only replace the stored copy if this one is newer.
      statements.push(
        env.DB.prepare(
          `INSERT INTO item (id, data, updated_at, deleted_at, rev) VALUES (?1, ?2, ?3, ?4, ?5)
           ON CONFLICT (id) DO UPDATE SET
             data = excluded.data, updated_at = excluded.updated_at,
             deleted_at = excluded.deleted_at, rev = excluded.rev
           WHERE excluded.updated_at > item.updated_at`,
        ).bind(push.id, JSON.stringify(push.item), push.updatedAt, push.deletedAt, rev),
      );
    }
    for (const push of body.events) {
      // Events are append-only history.
      statements.push(
        env.DB.prepare(
          "INSERT INTO item_event (id, item_id, data, rev) VALUES (?1, ?2, ?3, ?4) ON CONFLICT (id) DO NOTHING",
        ).bind(push.id, push.itemId, JSON.stringify(push.event), rev),
      );
    }
    for (const push of body.records) {
      statements.push(
        env.DB.prepare(
          `INSERT INTO record (kind, id, data, updated_at, deleted_at, rev) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
           ON CONFLICT (kind, id) DO UPDATE SET
             data = excluded.data, updated_at = excluded.updated_at,
             deleted_at = excluded.deleted_at, rev = excluded.rev
           WHERE excluded.updated_at > record.updated_at`,
        ).bind(push.kind, push.id, JSON.stringify(push.data), push.updatedAt, push.deletedAt, rev),
      );
    }
    statements.push(
      env.DB.prepare(
        "INSERT INTO meta (key, value) VALUES ('rev', ?1) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
      ).bind(rev),
    );

    await env.DB.batch(statements); // one transaction
    cursor = rev;
  }

  const items = await env.DB.prepare("SELECT data FROM item WHERE rev > ?1 ORDER BY rev").bind(body.since).all<{ data: string }>();
  const events = await env.DB.prepare("SELECT data FROM item_event WHERE rev > ?1 ORDER BY rev").bind(body.since).all<{ data: string }>();
  const records = await env.DB.prepare("SELECT kind, data FROM record WHERE rev > ?1 ORDER BY rev")
    .bind(body.since)
    .all<{ kind: string; data: string }>();

  return Response.json({
    cursor,
    items: items.results.map((row) => JSON.parse(row.data)),
    events: events.results.map((row) => JSON.parse(row.data)),
    records: records.results.map((row) => ({ kind: row.kind, data: JSON.parse(row.data) })),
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
  return { since, items: items as ItemPush[], events: events as EventPush[], records: records as RecordPush[] };
}

// MARK: - Export

async function exportAll(env: Env): Promise<Response> {
  const items = await env.DB.prepare("SELECT data FROM item ORDER BY updated_at").all<{ data: string }>();
  const events = await env.DB.prepare("SELECT data FROM item_event ORDER BY rev").all<{ data: string }>();
  const records = await env.DB.prepare("SELECT kind, data FROM record ORDER BY updated_at").all<{ kind: string; data: string }>();
  return Response.json({
    exportedAt: new Date().toISOString(),
    items: items.results.map((row) => JSON.parse(row.data)),
    events: events.results.map((row) => JSON.parse(row.data)),
    records: records.results.map((row) => ({ kind: row.kind, data: JSON.parse(row.data) })),
  });
}

// MARK: - Helpers

async function isAuthorized(request: Request, env: Env): Promise<boolean> {
  const expected = env.API_TOKEN;
  if (!expected || expected.length < 32) return false; // not configured: refuse everything
  const header = request.headers.get("Authorization") ?? "";
  const given = header.startsWith("Bearer ") ? header.slice("Bearer ".length) : "";

  // Compare digests so the timing doesn't reveal the token, whatever its length.
  const encoder = new TextEncoder();
  const [a, b] = await Promise.all([
    crypto.subtle.digest("SHA-256", encoder.encode(given)),
    crypto.subtle.digest("SHA-256", encoder.encode(expected)),
  ]);
  return crypto.subtle.timingSafeEqual(a, b);
}

function text(body: string): Response {
  return new Response(body, { headers: { "content-type": "text/plain; charset=utf-8" } });
}

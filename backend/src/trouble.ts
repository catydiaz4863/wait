// Telling the owner when wait. is having trouble (X1, X3), at most once an hour each:
//
//   - the server itself hit an error (a request answered 500), counted as they happen;
//   - POST /v1/trouble { minutes, what } (auth): a phone couldn't reach wait. for a while
//     and says so once it can again ("Couldn't back up for 26 hours").
//
// If the whole server is down, nothing here can run: the phones' reports arrive once it's
// back, so the owner still hears how long it lasted.

import { sendPush, type PushEnv, type PushSender } from "./push";
import { ownerId } from "./owner";

export interface TroubleEnv extends PushEnv {
  DB: D1Database;
}

const HOUR = 3_600_000;

/** True once an hour for this key (kept in meta as ms since 1970). */
async function due(env: TroubleEnv, key: string, now: number): Promise<boolean> {
  const result = await env.DB.prepare(
    `INSERT INTO meta (key, value) VALUES (?1, ?2)
     ON CONFLICT (key) DO UPDATE SET value = excluded.value WHERE meta.value < ?3`,
  ).bind(key, now, now - HOUR).run();
  return (result.meta?.changes ?? 0) > 0;
}

/** A request failed on the server. Never throws. */
export async function serverError(env: TroubleEnv, where: string, push: PushSender = sendPush, now = Date.now()): Promise<void> {
  try {
    if (!(await due(env, "trouble.server", now))) return;
    const owner = await ownerId(env);
    if (!owner) return;
    await push(env, [owner], {
      title: "⚠️ wait.'s server hit an error",
      body: `Something failed (${where.slice(0, 60)}). Check the logs: npx wrangler tail. Next alert in an hour at the earliest.`,
      activity: false,
    });
  } catch (error) {
    console.error("wait. trouble alert failed", error);
  }
}

/** POST /v1/trouble: a phone couldn't reach wait. for a while. */
export async function reportTrouble(
  request: Request, env: TroubleEnv, _accountId: string, push: PushSender = sendPush, now = Date.now(),
): Promise<Response> {
  let body: { minutes?: unknown; what?: unknown };
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const minutes = typeof body.minutes === "number" && Number.isFinite(body.minutes) ? Math.round(body.minutes) : 0;
  const what = body.what === "backup" ? "back up" : "reach wait.";
  if (minutes < 30 || minutes > 60 * 24 * 60) return Response.json({ ok: true });
  const owner = await ownerId(env);
  if (owner && (await due(env, "trouble.phones", now))) {
    const long = minutes >= 120 ? `${Math.round(minutes / 60)} hours` : `${minutes} minutes`;
    await push(env, [owner], {
      title: "⚠️ Someone couldn't use wait.",
      body: `A phone couldn't ${what} for ${long}. It's working again now.`,
      activity: false,
    });
  }
  return Response.json({ ok: true });
}

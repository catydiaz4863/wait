// "A new wait. is ready": testers on an older TestFlight build get a small pop-up.
//
//   POST /v1/app/build  {build, testFlight} → {latest, link?}   (auth)
//        The app asks when it opens. A TestFlight build newer than any seen so far
//        becomes the newest, unless it's the owner's phone (the owner often has a build
//        before testers can get it). So a tester running it is what makes it count, and
//        there's nothing to set per release.
//   GET  /v1/app/notice → {latest, sentFor, waiting, canPush}       (auth, owner only)
//   POST /v1/app/notice {build} → {sent, latest}                     (auth, owner only)
//        One push, once per build, to phones on older builds, including builds 12 and
//        older that have no pop-up. The owner's own build counts as out from here on.
//
// Nothing about the person is kept: only the newest build number, and on each phone's
// push address the build it runs.

import { buildNumber, canPush, sendToPhones, type PushEnv, type PushMessage, type PushPhone } from "./push";

export interface UpdatesEnv extends PushEnv {
  /** Optional: the TestFlight public link (https://testflight.apple.com/join/…), which opens
   *  wait.'s own page in TestFlight. Set with `wrangler secret put TESTFLIGHT_LINK`. */
  TESTFLIGHT_LINK?: string;
}

export const NOTICE: PushMessage = {
  title: "A new wait. is ready",
  body: "Open TestFlight and tap Update. You can turn on Automatic Updates there too.",
  // Builds 12 and older just open the app; newer ones open TestFlight.
  opens: "testflight",
};

const LATEST = "latest_build";
const SENT_FOR = "update_notice_build";

export async function reportBuild(request: Request, env: UpdatesEnv, accountId: string): Promise<Response> {
  const body = (await readJson(request)) as { build?: unknown; testFlight?: unknown } | null;
  const build = buildNumber(body?.build);
  if (build && body?.testFlight === true && accountId !== (await ownerId(env))) {
    await raiseLatest(env, build);
  }
  const latest = await meta(env, LATEST);
  return Response.json({ latest, ...(testFlightLink(env) ? { link: testFlightLink(env) } : {}) });
}

export async function noticeStatus(env: UpdatesEnv, accountId: string): Promise<Response> {
  if (accountId !== (await ownerId(env))) return Response.json({ error: "not_found" }, { status: 404 });
  const latest = await meta(env, LATEST);
  return Response.json({
    latest,
    sentFor: await meta(env, SENT_FOR),
    waiting: latest ? (await olderPhones(env, latest)).length : 0,
    canPush: canPush(env),
  });
}

export async function sendNotice(request: Request, env: UpdatesEnv, accountId: string): Promise<Response> {
  if (accountId !== (await ownerId(env))) return Response.json({ error: "not_found" }, { status: 404 });
  const body = (await readJson(request)) as { build?: unknown } | null;
  const build = buildNumber(body?.build);
  if (build) await raiseLatest(env, build);
  const latest = await meta(env, LATEST);
  if (!latest) return Response.json({ error: "no_build" }, { status: 409 });
  if (!canPush(env)) return Response.json({ error: "no_push" }, { status: 409 });
  if (((await meta(env, SENT_FOR)) ?? 0) >= latest) return Response.json({ error: "already_sent", latest }, { status: 409 });
  // Mark it first, so a second tap can't send it twice; put it back if Apple's key fails.
  const before = await meta(env, SENT_FOR);
  await setMeta(env, SENT_FOR, latest);
  const phones = await olderPhones(env, latest);
  try {
    await sendToPhones(env, phones, NOTICE);
  } catch (error) {
    await setMeta(env, SENT_FOR, before ?? 0);
    console.error("wait. update notice failed", error instanceof Error ? error.message : "unknown");
    return Response.json({ error: "push_failed" }, { status: 502 });
  }
  return Response.json({ sent: phones.length, latest });
}

/** Phones from TestFlight (not Xcode) on an older build, or one too old to say. */
async function olderPhones(env: UpdatesEnv, latest: number): Promise<PushPhone[]> {
  const rows = await env.DB.prepare(
    "SELECT token, sandbox FROM push_token WHERE sandbox = 0 AND (build IS NULL OR build < ?1)",
  ).bind(latest).all<PushPhone>();
  return rows.results;
}

function testFlightLink(env: UpdatesEnv): string | null {
  const link = env.TESTFLIGHT_LINK?.trim();
  return link && link.startsWith("https://testflight.apple.com/") ? link : null;
}

async function raiseLatest(env: UpdatesEnv, build: number): Promise<void> {
  await env.DB.prepare(
    "INSERT INTO meta (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = MAX(value, excluded.value)",
  ).bind(LATEST, build).run();
}

async function meta(env: UpdatesEnv, key: string): Promise<number | null> {
  return env.DB.prepare("SELECT value FROM meta WHERE key = ?1").bind(key).first<number>("value");
}

async function setMeta(env: UpdatesEnv, key: string, value: number): Promise<void> {
  await env.DB.prepare(
    "INSERT INTO meta (key, value) VALUES (?1, ?2) ON CONFLICT (key) DO UPDATE SET value = excluded.value",
  ).bind(key, value).run();
}

async function ownerId(env: UpdatesEnv): Promise<string | null> {
  return env.DB.prepare("SELECT id FROM account ORDER BY created_at, id LIMIT 1").first<string>("id");
}

async function readJson(request: Request): Promise<unknown> {
  try {
    return await request.json();
  } catch {
    return null;
  }
}

// Chat replies that keep going after I leave the app, then a push when they're done.
//
//   POST /v1/capture + header X-Wait-Reply-Id: <id>  → the same reply as before, but run
//        by a ReplyRunner. Waits for it like before; if it takes very long: 202 {status: "working"}
//   GET  /v1/capture/reply/<id>       → {status: "working"} | {status: "done", code, reply}
//   POST /v1/capture/reply/<id>/away  {away: true | false} → I left the app (or came back):
//        push me when it's done
//
// Why: Cloudflare cancels a Worker about 30 seconds after the phone disconnects, and iOS
// drops the phone's connection soon after the app leaves the screen, so a long reply
// used to die with it. A Durable Object's alarm runs for up to 15 minutes whoever is
// connected, so the reply finishes, waits here for an hour, and the phone picks it up
// when it's back (its changes are applied on the phone, which still knows what "i3" was).
//
// Setup (once): the REPLIES binding in wrangler.jsonc (see README, "Replies in the
// background"). Without it, /v1/capture works exactly as before.

import { DurableObject } from "cloudflare:workers";
import { captureReply, type CaptureEnv, type CaptureReply } from "./capture";
import { clip, sendPush, type PushSender } from "./push";

export interface RepliesEnv extends CaptureEnv {
  REPLIES?: DurableObjectNamespace<ReplyRunner>;
}

/** What the phone reads back. `reply` is exactly what POST /v1/capture would have answered. */
export type ReplyStatus = { status: "working" } | { status: "done"; code: number; reply: Record<string, unknown> };

/** The app's id for one message: a UUID, or close to one. */
export const REPLY_ID = /^[A-Za-z0-9-]{8,64}$/;
/** How long a finished reply waits to be picked up. */
export const KEEP_MS = 60 * 60_000;
/** How long POST /v1/capture holds on before saying "still working" (the phone then asks again). */
const HOLD_MS = 4 * 60_000;
/** Storage values may be 2 MB; images make a message bigger, so it's kept in pieces. */
const PIECE = 500_000;

type Job = { accountId: string; replyId: string; viewAs: string | null; pieces: number };
type Saved = { code: number; reply: Record<string, unknown> };

/** One chat message, from arriving to being picked up. Named "<account>:<reply id>",
 *  so nobody else can ask for it. */
export class ReplyRunner extends DurableObject<RepliesEnv> {
  private waiters: (() => void)[] = [];
  /** Replaced in tests. */
  push: PushSender = sendPush;

  /** The message arrives. Sending the same id again (a retry) doesn't start a second reply. */
  async start(accountId: string, replyId: string, body: string, viewAs: string | null): Promise<void> {
    if (await this.ctx.storage.get("job")) return;
    const pieces = Math.max(1, Math.ceil(body.length / PIECE));
    const entries: Record<string, unknown> = {};
    for (let i = 0; i < pieces; i++) entries[`piece:${i}`] = body.slice(i * PIECE, (i + 1) * PIECE);
    // put() takes up to 128 pairs at a time; a message is a handful of pieces.
    await this.ctx.storage.put(entries);
    await this.ctx.storage.put("job", { accountId, replyId, viewAs, pieces } satisfies Job);
    await this.ctx.storage.setAlarm(Date.now());
  }

  /** Waits up to `ms` for the reply. Null: still working. */
  async wait(ms: number = HOLD_MS): Promise<string | null> {
    const saved = await this.waitFor(ms);
    return saved ? JSON.stringify(saved) : null;
  }

  private async waitFor(ms: number): Promise<Saved | null> {
    const deadline = Date.now() + ms;
    for (;;) {
      const saved = await this.ctx.storage.get<Saved>("result");
      if (saved) return saved;
      const left = deadline - Date.now();
      if (left <= 0) return null;
      // Woken as soon as the alarm saves it; checks storage now and then in case
      // the reply was saved by another copy of this object (after a restart).
      await new Promise<void>((resolve) => {
        const timer = setTimeout(resolve, Math.min(left, 2000));
        this.waiters.push(() => { clearTimeout(timer); resolve(); });
      });
    }
  }

  /** What the phone sees when it comes back. Picking up a finished reply means no push is needed. */
  async status(): Promise<string | null> {
    const saved = await this.ctx.storage.get<Saved>("result");
    if (saved) {
      await this.ctx.storage.put("pickedUp", true);
      return JSON.stringify({ status: "done", ...saved } satisfies ReplyStatus);
    }
    return (await this.ctx.storage.get("job")) ? JSON.stringify({ status: "working" } satisfies ReplyStatus) : null;
  }

  /** I left the app (away) or came back. Left after it finished, without seeing it: push now. */
  async setAway(away: boolean): Promise<boolean> {
    if (!(await this.ctx.storage.get("job"))) return false;
    await this.ctx.storage.put("away", away);
    if (away && (await this.ctx.storage.get("result")) && !(await this.ctx.storage.get("pickedUp"))) {
      await this.tell();
    }
    return true;
  }

  /** Runs the reply (once), then, an hour later, forgets everything. */
  async alarm(): Promise<void> {
    const storage = this.ctx.storage;
    if (await storage.get("result")) {
      await storage.deleteAll();
      return;
    }
    const job = await storage.get<Job>("job");
    if (!job) return;
    const keys = Array.from({ length: job.pieces }, (_, i) => `piece:${i}`);
    const pieces = await storage.get<string>(keys);
    const body = keys.map((key) => pieces.get(key) ?? "").join("");

    let reply: CaptureReply;
    try {
      reply = await captureReply(JSON.parse(body), this.env, job.accountId, { viewAs: job.viewAs });
    } catch (error) {
      // Not retried: a second try would be a second AI call, paid for again.
      console.error("wait. reply failed", error);
      reply = error instanceof SyntaxError
        ? { status: 400, body: { error: "bad_request" } }
        : { status: 500, body: { error: "server_error" } };
    }
    // The message itself isn't kept once it's answered.
    await storage.delete(keys);
    await storage.put("result", { code: reply.status, reply: reply.body } satisfies Saved);
    for (const wake of this.waiters.splice(0)) wake();
    if (await storage.get("away")) await this.tell();
    await storage.setAlarm(Date.now() + KEEP_MS);
  }

  /** "wait. replied", once, to my phones. */
  private async tell(): Promise<void> {
    if (await this.ctx.storage.get("told")) return;
    const job = await this.ctx.storage.get<Job>("job");
    const saved = await this.ctx.storage.get<Saved>("result");
    if (!job || !saved) return;
    await this.ctx.storage.put("told", true);
    await this.push(this.env, [job.accountId], { ...replyPush(saved), source: "chat", replyId: job.replyId });
  }
}

/** What the push says. Only talk goes in it (an answer or a question): changes are made
 *  on the phone when it opens, so "Added brunch" would be early. */
export function replyPush(saved: Saved): { title: string; body: string } {
  if (saved.code !== 200) return { title: "wait. couldn't finish that", body: "Tap to try again." };
  const said = [saved.reply.question, saved.reply.answer].find((text) => typeof text === "string" && text.trim() !== "");
  return { title: "wait. replied", body: typeof said === "string" ? clip(said, 180) : "Tap to see it." };
}

/** The runner for this account's message. */
function runner(env: RepliesEnv, accountId: string, replyId: string) {
  const namespace = env.REPLIES!;
  return namespace.get(namespace.idFromName(`${accountId}:${replyId}`));
}

/** POST /v1/capture with a reply id. Null: no runner set up, use the usual way. */
export async function captureInBackground(
  request: Request, env: RepliesEnv, accountId: string,
): Promise<Response | null> {
  const replyId = request.headers.get("X-Wait-Reply-Id");
  if (!env.REPLIES || !replyId) return null;
  if (!REPLY_ID.test(replyId)) return Response.json({ error: "bad_request" }, { status: 400 });
  const body = await request.text();
  const stub = runner(env, accountId, replyId);
  await stub.start(accountId, replyId, body, request.headers.get("X-Wait-View-As"));
  const text = await stub.wait(HOLD_MS);
  if (!text) return Response.json({ status: "working" }, { status: 202 });
  const saved = JSON.parse(text) as Saved;
  return Response.json(saved.reply, { status: saved.code });
}

/** GET /v1/capture/reply/<id> and POST /v1/capture/reply/<id>/away. Null: not one of these. */
export async function replyRoute(
  request: Request, env: RepliesEnv, accountId: string, path: string,
): Promise<Response | null> {
  const match = /^\/v1\/capture\/reply\/([^/]+)(\/away)?$/.exec(path);
  if (!match) return null;
  if (!env.REPLIES) return Response.json({ error: "not_found" }, { status: 404 });
  const [, replyId, away] = match;
  if (!REPLY_ID.test(replyId)) return Response.json({ error: "bad_request" }, { status: 400 });
  const stub = runner(env, accountId, replyId);
  if (!away && request.method === "GET") {
    const status = await stub.status();
    return status
      ? new Response(status, { headers: { "content-type": "application/json" } })
      : Response.json({ error: "not_found" }, { status: 404 });
  }
  if (away && request.method === "POST") {
    let body: { away?: unknown };
    try {
      body = await request.json();
    } catch {
      return Response.json({ error: "bad_request" }, { status: 400 });
    }
    const known = await stub.setAway(body.away !== false);
    return known ? Response.json({ ok: true }) : Response.json({ error: "not_found" }, { status: 404 });
  }
  return null;
}

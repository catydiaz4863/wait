// Crash and hang reports, from Apple's MetricKit on the phone.
//
//   POST /v1/crashes {kind: "crash"|"hang", diagnostic} → kept 30 days      (auth)
//   GET  /v1/crashes → the latest 50, summaries only, for the owner          (auth)
//
// The app sends them only when "Send crash reports" is on (it is by default). Reports
// aren't linked to anyone: no account id is stored with them, only a per-phone
// count for the day to stop floods. Apple's addresses aren't readable on their own:
// to see the code lines, match them with the build's dSYM in Xcode.

export interface CrashEnv {
  DB: D1Database;
}

const MAX_A_DAY = 10;
const MAX_BODY = 60_000;
const KEEP_DAYS = 30;

type Meta = Record<string, unknown>;

export async function saveCrash(request: Request, env: CrashEnv, accountId: string, now = new Date()): Promise<Response> {
  let body: { kind?: unknown; diagnostic?: unknown };
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  const kind = body.kind;
  const diagnostic = body.diagnostic;
  if ((kind !== "crash" && kind !== "hang") || typeof diagnostic !== "object" || diagnostic === null) {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }

  const day = now.toISOString().slice(0, 10);
  const used = (await env.DB.prepare("SELECT n FROM crash_use WHERE account_id = ?1 AND day = ?2")
    .bind(accountId, day).first<number>("n")) ?? 0;
  if (used >= MAX_A_DAY) return Response.json({ error: "too_many" }, { status: 429 });

  const meta = ((diagnostic as { diagnosticMetaData?: unknown }).diagnosticMetaData ?? {}) as Meta;
  let text = JSON.stringify(diagnostic);
  if (text.length > MAX_BODY) text = text.slice(0, MAX_BODY);
  const cutoff = new Date(now.getTime() - KEEP_DAYS * 86400_000).toISOString();
  const yesterday = new Date(now.getTime() - 86400_000).toISOString().slice(0, 10);

  await env.DB.batch([
    env.DB.prepare(
      `INSERT INTO crash_report (id, created_at, kind, app_version, os_version, device, summary, body)
       VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)`,
    ).bind(
      crypto.randomUUID(), now.toISOString(), kind,
      short(meta.appVersion && meta.appBuildVersion ? `${meta.appVersion} (${meta.appBuildVersion})` : meta.appVersion),
      short(meta.osVersion), short(meta.deviceType), summary(kind, meta), text,
    ),
    env.DB.prepare(
      "INSERT INTO crash_use (account_id, day, n) VALUES (?1, ?2, 1) ON CONFLICT (account_id, day) DO UPDATE SET n = n + 1",
    ).bind(accountId, day),
    env.DB.prepare("DELETE FROM crash_report WHERE created_at < ?1").bind(cutoff),
    env.DB.prepare("DELETE FROM crash_use WHERE day < ?1").bind(yesterday),
  ]);
  return Response.json({ ok: true });
}

export async function listCrashes(env: CrashEnv, accountId: string): Promise<Response> {
  const owner = await env.DB.prepare("SELECT id FROM account ORDER BY created_at, id LIMIT 1").first<string>("id");
  if (accountId !== owner) return Response.json({ error: "not_found" }, { status: 404 });
  const rows = await env.DB.prepare(
    "SELECT id, created_at, kind, app_version, os_version, device, summary FROM crash_report ORDER BY created_at DESC LIMIT 50",
  ).all<{ id: string; created_at: string; kind: string; app_version: string | null; os_version: string | null; device: string | null; summary: string }>();
  return Response.json({
    crashes: rows.results.map((row) => ({
      id: row.id, createdAt: row.created_at, kind: row.kind, appVersion: row.app_version,
      osVersion: row.os_version, device: row.device, summary: row.summary,
    })),
  });
}

/** "EXC_BAD_ACCESS (SIGSEGV)", "Hang 3.2 s"… */
export function summary(kind: string, meta: Meta): string {
  if (kind === "hang") {
    return short(`Hang ${typeof meta.hangDuration === "string" ? meta.hangDuration : ""}`.trim()) ?? "Hang";
  }
  const exception = typeof meta.exceptionType === "number" ? EXCEPTIONS[meta.exceptionType] ?? `exception ${meta.exceptionType}` : null;
  const signal = typeof meta.signal === "number" ? SIGNALS[meta.signal] ?? `signal ${meta.signal}` : null;
  const reason = typeof meta.terminationReason === "string" ? meta.terminationReason : null;
  const parts = [exception, signal && `(${signal})`, reason].filter(Boolean).join(" ");
  return short(parts || "Crash") ?? "Crash";
}

const EXCEPTIONS: Record<number, string> = {
  1: "EXC_BAD_ACCESS", 2: "EXC_BAD_INSTRUCTION", 3: "EXC_ARITHMETIC", 5: "EXC_SOFTWARE", 6: "EXC_BREAKPOINT", 10: "EXC_CRASH", 11: "EXC_RESOURCE", 12: "EXC_GUARD",
};
const SIGNALS: Record<number, string> = { 4: "SIGILL", 5: "SIGTRAP", 6: "SIGABRT", 8: "SIGFPE", 9: "SIGKILL", 10: "SIGBUS", 11: "SIGSEGV" };

function short(value: unknown): string | null {
  return typeof value === "string" && value.length > 0 ? value.slice(0, 200) : null;
}

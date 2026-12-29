// Public pages for the App Store listing (no auth):
//
//   GET /privacy → the privacy policy, in plain words
//   GET /support → contact us: hours, a form, and quick answers
//   POST /support → the contact form: saved in support_message, and the owner gets a push
//   GET /        → the home page, a plain file: public/index.html (styles: public/site.css)
//   POST /waitlist → the home page's Android "Notify me" box (an email, kept until Android ships)
//
// The support email is a secret the owner sets, so it's never in the repo:
//   npx wrangler secret put SUPPORT_EMAIL
// Without it, the pages say the email is on its way.
//
// Read the contact form's messages in the app (the owner only): Settings › Developer ›
// Support messages. That's GET /v1/support/messages and POST /v1/support/read { id } (auth).
//
// "We got it" emails (Y1): whoever writes in gets an automatic reply, sent through Resend
// (resend.com, free for 3,000 emails a month) once these two secrets are set:
//   npx wrangler secret put RESEND_API_KEY
//   npx wrangler secret put SUPPORT_FROM      (an address on a domain verified in Resend)
// Without them the message is still saved and the owner still gets a push.
//
// The other pages (/features, /pricing) are plain files in public/.
//
// Keep /privacy in step with ios/Wait/PrivacyInfo.xcprivacy and docs/APP_STORE.md.

import { sendPush, type PushEnv, type PushSender } from "./push";
import { ownerId } from "./owner";

export interface PagesEnv {
  SUPPORT_EMAIL?: string;
  /** Resend's API key, for the automatic "we got it" email (Y1). */
  RESEND_API_KEY?: string;
  /** The address that email comes from, on a domain verified in Resend. */
  SUPPORT_FROM?: string;
}

const UPDATED = "December 29, 2026";
const HOURS = "Monday to Friday, 9 AM to 5 PM Central";
const TOPICS = ["A question", "Something's broken", "An idea", "My account", "Something else"];

export function privacyPage(env: PagesEnv): Response {
  return page("Privacy", `
<h1 class="d">wait. privacy policy</h1>
<p class="muted">Last updated ${UPDATED}</p>

<p>wait. is a planner that helps you remember plans and to-dos. It keeps only what it needs to work. No ads, no tracking, no selling your data. Ever.</p>

<h2>What we keep</h2>
<ul>
<li><b>Your account:</b> an id from Sign in with Apple. If Apple sends us your email, we don't save it.</li>
<li><b>Your stuff:</b> plans, to-dos, lists, habits, work or school hours, and what wait. remembers about you, so it's backed up and on all your devices.</li>
<li><b>Gone means gone:</b> anything you delete is erased for good from your phone and our server about a week later (the week lets your other devices and friends' phones hear about it). Things you check off a list leave the next day, unless you set that list to keep what's done.</li>
<li><b>Friends (optional):</b> the name friends see, your friend code, your picture if you add one, what you choose to share with them, and your free time if you turn that on (only busy or free, never what the plan is).</li>
<li><b>Shared plans (optional):</b> a plan you make or are invited to, its questions and options, who's on it, their votes and RSVPs. Someone who only has the link gives a first name, and we keep it with a code, their votes and RSVP. It's all deleted 2 weeks after the plan is cancelled, or 90 days after it last changed.</li>
<li><b>Notifications:</b> push tokens, so nudges from friends and lock-screen cards can reach you.</li>
<li><b>Usage counts:</b> how much you used the AI each day, to keep costs fair.</li>
<li><b>Crash reports:</b> if the app crashes or freezes, Apple's report of what broke (no account, no content), kept 30 days. Turn it off in Settings → Help.</li>
<li><b>Reports:</b> if you report someone, what you sent and their name and picture at that moment, so we can look into it.</li>
<li><b>Android waitlist (optional):</b> if you leave your email on our website, we keep it only to tell you when wait. is on Android, then delete it. To be taken off sooner, email us.</li>
<li><b>Messages to support (optional):</b> if you use the contact form on our website, we keep your name, email and message only to answer you, then delete them. Our email service (Resend) gets your email address and message only to send you a copy saying we got it.</li>
</ul>

<h2>What we don't keep</h2>
<ul>
<li><b>Your calendar.</b> wait. reads it on your phone and never changes it. Events are never saved on our servers. Who's invited is never shown or sent anywhere.</li>
<li><b>What you say to the chat.</b> Your messages, pictures and voice notes are used to answer you, then thrown away. Voice notes are turned into text, then deleted.</li>
<li><b>Where you go.</b> wait. only knows places you tag yourself. No location history.</li>
</ul>

<h2>The AI chat (only if you say yes)</h2>
<p>wait.'s chat uses Claude, an AI made by Anthropic. Nothing is sent until you say yes, in setup or in Settings → Chat &amp; AI. When you use it, it sees what you send, plus your plans, to-dos, lists, habits and hours, what wait. remembers about you, your friends' names, and, only if you allow it, calendar event names and times for the next two weeks. Anthropic doesn't use it to train AI and only keeps it briefly for safety checks. Tap the lock in the chat to keep a message on your phone.</p>

<h2>Who else helps run wait.</h2>
<ul>
<li><b>Cloudflare</b> hosts our servers and turns voice notes into text.</li>
<li><b>Anthropic</b> runs the AI chat (see above).</li>
<li><b>Google</b> powers place search: it gets what you type and, if you allow location, your rough area (about 1 km), so results are nearby. Not saved by us.</li>
<li><b>Apple</b> handles sign-in and delivers notifications.</li>
</ul>
<p>They only get what they need to do that job. We don't share your data with anyone else, unless the law makes us.</p>

<h2>Your choices</h2>
<ul>
<li>See what wait. remembers, and delete any of it: Settings → What wait. knows.</li>
<li>Export everything: Settings → Backup &amp; your data.</li>
<li>Turn off the AI chat, free-time sharing, your picture or showing your vibe at any time.</li>
<li><b>Delete your account</b> in Settings (tap your account at the top). Everything goes with it: your stuff, shares, picture, free time and reports.</li>
</ul>

<h2>Kids</h2>
<p>wait. isn't made for children under 13, and we don't knowingly keep their data.</p>

<h2>Changes</h2>
<p>If this policy changes in a way that matters, we'll tell you in the app first.</p>

<h2>Questions</h2>
<p>${contact(env)}</p>
`);
}

export function supportPage(env: PagesEnv, form: { error?: string; values?: Record<string, string> } = {}): Response {
  const v = (name: string) => escape(form.values?.[name] ?? "");
  const options = TOPICS.map((t) => `<option${form.values?.topic === t ? " selected" : ""}>${escape(t)}</option>`).join("");
  const response = page("Support", `
<h1 class="d">Contact us</h1>
<p>Stuck, found a bug, or have an idea? We'd love to hear it.</p>
<div class="hours">
<div><b>Hours</b><span>${HOURS}</span></div>
<div><b>Reply time</b><span>Within 48 hours</span></div>
</div>
${form.error ? `<p class="form-error" role="alert">${escape(form.error)}</p>` : ""}
<form class="contact" method="post" action="/support">
<div class="two-up">
<label>First name<input name="first_name" autocomplete="given-name" maxlength="60" required value="${v("first_name")}"></label>
<label>Last name<input name="last_name" autocomplete="family-name" maxlength="60" required value="${v("last_name")}"></label>
</div>
<label>Email<input name="email" type="email" autocomplete="email" maxlength="254" required value="${v("email")}"></label>
<label>What's it about?<select name="topic">${options}</select></label>
<label>Your message<textarea name="message" rows="6" maxlength="4000" required>${v("message")}</textarea></label>
<label class="hidden" aria-hidden="true">Leave this empty<input name="website" tabindex="-1" autocomplete="off"></label>
<button class="btn btn-dark" type="submit">Send</button>
</form>
${emailLine(env)}

<h2>Quick answers</h2>
<h3>The chat isn't sorting things for me</h3>
<p>Check Settings → Chat &amp; AI is on. If it is, check your connection and try again.</p>
<h3>My calendar isn't showing</h3>
<p>Settings → Calendars, then pick which calendars to show. If wait. can't see any, allow it in the iPhone Settings app → wait. → Calendars.</p>
<h3>I'm not getting reminders</h3>
<p>Settings → Notifications → Send a test. If nothing arrives, allow notifications in the iPhone Settings app → wait. → Notifications.</p>
<h3>Someone is bothering me</h3>
<p>Open their page and tap Report or Block. They aren't told. We look at reports within a few days.</p>
<h3>How do I delete my account?</h3>
<p>Settings → tap your account at the top → Delete my account. Everything goes with it.</p>
`);
  if (!form.error) return response;
  return new Response(response.body, {
    status: 400,
    headers: { ...Object.fromEntries(response.headers), "cache-control": "no-store" },
  });
}

/** POST /support: the contact form. Saved for the owner to read, and a push to the owner's phone. */
export async function sendSupportMessage(
  request: Request, env: PagesEnv & PushEnv, push: PushSender = sendPush, fetcher: typeof fetch = fetch,
): Promise<Response> {
  let form: FormData;
  try {
    form = await request.formData();
  } catch {
    return supportPage(env, { error: "Something went wrong. Please try again." });
  }
  const field = (name: string) => String(form.get(name) ?? "").trim();
  const values = {
    first_name: field("first_name").slice(0, 60),
    last_name: field("last_name").slice(0, 60),
    email: field("email").toLowerCase(),
    topic: TOPICS.includes(field("topic")) ? field("topic") : TOPICS[TOPICS.length - 1],
    message: field("message").slice(0, 4000),
  };
  // A hidden field people never see: bots fill it in. Act like it worked.
  if (field("website")) return sentPage();
  if (!values.first_name || !values.last_name) return supportPage(env, { error: "Please add your first and last name.", values });
  if (values.email.length > 254 || !EMAIL.test(values.email)) return supportPage(env, { error: "That email doesn't look right. Check it for a typo.", values });
  if (!values.message) return supportPage(env, { error: "Please write a message.", values });

  const now = new Date();
  const since = new Date(now.getTime() - 24 * 60 * 60 * 1000).toISOString();
  const recent = await env.DB.prepare("SELECT COUNT(*) AS n FROM support_message WHERE email = ? AND created_at > ?")
    .bind(values.email, since).first<number>("n");
  if ((recent ?? 0) >= 5) return supportPage(env, { error: "We already have a few messages from you today. We'll answer those first.", values });

  await env.DB.prepare(
    "INSERT INTO support_message (first_name, last_name, email, topic, message, created_at) VALUES (?, ?, ?, ?, ?, ?)",
  ).bind(values.first_name, values.last_name, values.email, values.topic, values.message, now.toISOString()).run();

  const owner = await ownerId(env);
  if (owner) {
    try {
      await push(env, [owner], { title: `Support: ${values.topic}`, body: `${values.first_name} wrote in. Check the support messages.` });
    } catch {
      // The message is saved either way.
    }
  }
  const emailed = await sendReceipt(env, values, fetcher);
  return sentPage(emailed);
}

/** The automatic "we got it" email (Y1). False when it isn't set up or didn't go. Never throws. */
export async function sendReceipt(
  env: PagesEnv, to: { first_name: string; email: string; topic: string; message: string }, fetcher: typeof fetch = fetch,
): Promise<boolean> {
  const from = env.SUPPORT_FROM?.trim();
  if (!env.RESEND_API_KEY || !from || !EMAIL.test(from)) return false;
  const replyTo = env.SUPPORT_EMAIL?.trim();
  const quoted = to.message.split("\n").map((line) => `> ${line}`).join("\n");
  try {
    const response = await fetcher("https://api.resend.com/emails", {
      method: "POST",
      headers: { authorization: `Bearer ${env.RESEND_API_KEY}`, "content-type": "application/json" },
      body: JSON.stringify({
        from: `wait. <${from}>`,
        to: [to.email],
        ...(replyTo && EMAIL.test(replyTo) ? { reply_to: replyTo } : {}),
        subject: "We got your message",
        text: `Hi ${to.first_name},\n\nThanks for writing to wait. We got your message about "${to.topic}" and we'll write back within 48 hours, usually sooner. Our hours are ${HOURS}.\n\nYou don't need to do anything else. If you want to add something, just reply to this email.\n\nwait.\n\nWhat you sent:\n${quoted}`,
      }),
    });
    return response.ok;
  } catch {
    return false;
  }
}

// MARK: - Reading them in the app (the owner only)

type SupportRow = {
  id: number; first_name: string; last_name: string; email: string; topic: string; message: string;
  created_at: string; read_at: string | null;
};

/** GET /v1/support/messages: the latest 100, newest first. Anyone but the owner gets a 404. */
export async function listSupportMessages(env: { DB: D1Database }, accountId: string): Promise<Response> {
  if (accountId !== (await ownerId(env))) return Response.json({ error: "not_found" }, { status: 404 });
  const rows = await env.DB.prepare(
    `SELECT id, first_name, last_name, email, topic, message, created_at, read_at
     FROM support_message ORDER BY id DESC LIMIT 100`,
  ).all<SupportRow>();
  return Response.json({
    messages: rows.results.map((row) => ({
      id: row.id, name: `${row.first_name} ${row.last_name}`.trim(), email: row.email, topic: row.topic,
      message: row.message, createdAt: row.created_at, read: row.read_at !== null,
    })),
  });
}

/** POST /v1/support/read { id }: the owner opened it. */
export async function readSupportMessage(request: Request, env: { DB: D1Database }, accountId: string): Promise<Response> {
  if (accountId !== (await ownerId(env))) return Response.json({ error: "not_found" }, { status: 404 });
  let body: { id?: unknown };
  try {
    body = await request.json();
  } catch {
    return Response.json({ error: "bad_request" }, { status: 400 });
  }
  if (typeof body.id !== "number" || !Number.isInteger(body.id)) return Response.json({ error: "bad_request" }, { status: 400 });
  await env.DB.prepare("UPDATE support_message SET read_at = ?2 WHERE id = ?1 AND read_at IS NULL")
    .bind(body.id, new Date().toISOString()).run();
  return Response.json({ ok: true });
}

function sentPage(emailed = false): Response {
  const response = page("Message sent", `
<h1 class="d">Thanks, we got it.</h1>
<p>We'll write back within 48 hours, usually sooner. Our hours are ${HOURS}.</p>
${emailed ? "<p>We sent you an email to say so. If it isn't there, check your spam folder.</p>" : ""}
<p><a href="/">Back to wait.</a></p>`);
  return new Response(response.body, { headers: { ...Object.fromEntries(response.headers), "cache-control": "no-store" } });
}

function emailLine(env: PagesEnv): string {
  const email = env.SUPPORT_EMAIL?.trim();
  if (!email || !/^[^\s@<>"]+@[^\s@<>"]+\.[^\s@<>"]+$/.test(email)) return "";
  const safe = escape(email);
  return `<p class="muted">Prefer email? Write to <a href="mailto:${safe}">${safe}</a>.</p>`;
}

function contact(env: PagesEnv): string {
  const email = env.SUPPORT_EMAIL?.trim();
  if (email && /^[^\s@<>"]+@[^\s@<>"]+\.[^\s@<>"]+$/.test(email)) {
    const safe = escape(email);
    return `Email us at <a href="mailto:${safe}">${safe}</a>. We usually answer within a day or two.`;
  }
  return "Our support email is on its way. Check back here soon.";
}

function escape(value: string): string {
  return value.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);
}

function page(title: string, body: string): Response {
  const html = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>wait. · ${title}</title>
<link rel="icon" type="image/png" href="/favicon.png">
<link rel="stylesheet" href="/site.css">
<script src="/site.js" defer></script>
</head>
<body>
<header class="text-head"><div class="wrap"><nav class="nav" aria-label="Main"><a class="logo" href="/">wait.</a>
<div class="links"><a href="/features">Features</a><a href="/pricing">Pricing</a><a href="/support">Support</a><a class="btn btn-dark" href="/#get">Join the beta</a></div></nav></div></header>
<main class="text">
${body.trim()}
</main>
<div class="wrap"><footer>
<a class="logo" href="/">wait.</a>
<nav aria-label="Footer"><a href="/features">Features</a><a href="/pricing">Pricing</a><a href="/support">Support</a><a href="/privacy">Privacy policy</a><span>© 2026 wait.</span></nav>
</footer></div>
</body>
</html>
`;
  return new Response(html, {
    headers: {
      "content-type": "text/html; charset=utf-8",
      "cache-control": "public, max-age=3600",
      "content-security-policy": "default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self'; form-action 'self'; frame-ancestors 'none'",
      "x-content-type-options": "nosniff",
    },
  });
}

// The Android "Notify me" box on the home page posts a plain form here (no script on
// the page). Emails sit in android_waitlist until Android ships, then the table is
// emptied. To read it: npx wrangler d1 execute wait-db --remote --command "SELECT email FROM android_waitlist"
const EMAIL = /^[^\s@<>"']{1,64}@[^\s@<>"']+\.[^\s@<>"']{2,}$/;

export async function joinWaitlist(request: Request, db: D1Database): Promise<Response> {
  let form: FormData;
  try {
    form = await request.formData();
  } catch {
    return waitlistPage(false);
  }
  // A hidden field people never see: bots fill it in. Act like it worked.
  if (String(form.get("website") ?? "").trim()) return waitlistPage(true);
  const email = String(form.get("email") ?? "").trim().toLowerCase();
  if (email.length > 254 || !EMAIL.test(email)) return waitlistPage(false);
  await db
    .prepare("INSERT OR IGNORE INTO android_waitlist (email, created_at) VALUES (?, ?)")
    .bind(email, new Date().toISOString())
    .run();
  return waitlistPage(true);
}

function waitlistPage(ok: boolean): Response {
  const response = ok
    ? page("You're on the list", `
<h1 class="d">You're on the list.</h1>
<p>We'll email you once, the day wait. is on Android. Until then, nothing.</p>
<p><a href="/">Back to wait.</a></p>`)
    : page("Check your email", `
<h1 class="d">That email doesn't look right.</h1>
<p>Check it for a typo and try again.</p>
<p><a href="/#android">Back to the form</a></p>`);
  return new Response(response.body, {
    status: ok ? 200 : 400,
    headers: { ...Object.fromEntries(response.headers), "cache-control": "no-store" },
  });
}

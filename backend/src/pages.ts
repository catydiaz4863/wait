// Public pages for the App Store listing (no auth):
//
//   GET /privacy → the privacy policy, in plain words
//   GET /support → how to get help
//   GET /        → the home page, a plain file: public/index.html (styles: public/site.css)
//   POST /waitlist → the home page's Android "Notify me" box (an email, kept until Android ships)
//
// The support email is a secret the owner sets, so it's never in the repo:
//   npx wrangler secret put SUPPORT_EMAIL
// Without it, the pages say the email is on its way.
//
// Keep /privacy in step with ios/Wait/PrivacyInfo.xcprivacy and docs/APP_STORE.md.

export interface PagesEnv {
  SUPPORT_EMAIL?: string;
}

const UPDATED = "December 26, 2026";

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

export function supportPage(env: PagesEnv): Response {
  return page("Support", `
<h1 class="d">wait. support</h1>
<p>Stuck, found a bug, or have an idea? We'd love to hear it.</p>
<p>${contact(env)}</p>

<h2>Quick answers</h2>
<h3>The chat isn't sorting things for me</h3>
<p>Check Settings → Chat &amp; AI is on. If it is, check your connection and try again.</p>
<h3>My calendar isn't showing</h3>
<p>Settings → Calendars, then pick which calendars to show. If wait. can't see any, allow it in the iPhone Settings app → wait. → Calendars.</p>
<h3>I'm not getting reminders</h3>
<p>Settings → Notifications → Send a test. If nothing arrives, allow notifications in the iPhone Settings app → wait. → Notifications.</p>
<h3>Someone is bothering me</h3>
<p>Open their page and tap Report or Block. They aren't told. We look at reports within a day.</p>
<h3>How do I delete my account?</h3>
<p>Settings → tap your account at the top → Delete my account. Everything goes with it.</p>

`);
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
</head>
<body>
<header class="text-head"><div class="wrap"><nav class="nav" aria-label="Main"><a class="logo" href="/">wait.</a>
<div class="links"><a href="/pricing">Pricing</a><a href="/support">Support</a><a href="/privacy">Privacy</a><a class="btn btn-dark" href="/#get">Join the beta</a></div></nav></div></header>
<main class="text">
${body.trim()}
</main>
</body>
</html>
`;
  return new Response(html, {
    headers: {
      "content-type": "text/html; charset=utf-8",
      "cache-control": "public, max-age=3600",
      "content-security-policy": "default-src 'none'; style-src 'self'; img-src 'self'; frame-ancestors 'none'",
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

// The page a guest opens from the group chat: GET /p/<token> (mocks 34.7 and 34.8).
// No account, no app. They vote with a first name and get a code; once it's
// decided they see the details and can RSVP. Who's going stays a blurred count.
// Not searchable, not cached, and nothing on it runs from anywhere else.
//
// The page talks to the JSON routes in plans.ts (/v1/link/<token>…). The browser
// keeps the guest's secret in localStorage, so coming back finds their vote.

const TOKEN = /^[A-Za-z0-9_-]{16,40}$/;

export function guestPage(token: string): Response | null {
  if (!TOKEN.test(token)) return null;
  const nonce = btoa(String.fromCharCode(...crypto.getRandomValues(new Uint8Array(16))));
  const html = `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow">
<title>wait.</title>
<style>
  :root { --bg:#FDF5F4; --card:#fff; --soft:#FAEBEB; --text:#4D2F35; --sub:#7F666B; --pri:#9D5F6B; --line:#E8DDDD; }
  * { box-sizing: border-box; }
  body { margin: 0; background: var(--bg); color: var(--text); font: 16px/1.4 -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
  main { max-width: 440px; margin: 0 auto; padding: 28px 16px 48px; display: flex; flex-direction: column; gap: 12px; }
  h1 { font-size: 24px; font-weight: 800; margin: 0; text-align: center; }
  .sub { color: var(--sub); font-size: 14px; }
  .center { text-align: center; }
  .card { background: var(--card); border-radius: 18px; padding: 14px; display: flex; flex-direction: column; gap: 10px; }
  .lbl { font-size: 12px; font-weight: 700; letter-spacing: .5px; color: var(--sub); }
  .q { font-weight: 700; margin-top: 4px; }
  .opt { display: flex; align-items: center; gap: 12px; width: 100%; padding: 13px 14px; border-radius: 14px; border: 1px solid var(--line);
         background: var(--card); font: inherit; color: inherit; text-align: left; cursor: pointer; }
  .opt .ck { width: 22px; height: 22px; border-radius: 11px; border: 2px solid var(--line); flex: none; display: flex; align-items: center;
             justify-content: center; color: #fff; font-size: 13px; font-weight: 800; }
  .opt.on { border: 2px solid var(--pri); background: var(--soft); }
  .opt.on .ck { background: var(--pri); border-color: var(--pri); }
  input { width: 100%; height: 46px; border-radius: 14px; border: 1px solid var(--line); background: var(--card); padding: 0 14px; font: inherit; color: inherit; }
  .big { width: 100%; height: 50px; border-radius: 25px; border: 0; background: var(--pri); color: #fff; font: inherit; font-weight: 700; cursor: pointer; }
  .big:disabled { opacity: .5; }
  .pills { display: flex; gap: 6px; }
  .pill { flex: 1; height: 42px; border-radius: 21px; border: 0; background: var(--soft); font: inherit; font-weight: 600; color: inherit; cursor: pointer; }
  .pill.on { background: var(--pri); color: #fff; }
  .code { display: flex; align-items: center; gap: 8px; }
  .code b { letter-spacing: 1px; }
  .small { height: 32px; padding: 0 12px; border-radius: 16px; border: 1px solid var(--line); background: var(--card); font: inherit; font-size: 14px; cursor: pointer; color: inherit; }
  .spark { background: linear-gradient(135deg, #FFF1F4, #fff); }
  .faces { display: flex; gap: 8px; filter: blur(5px); }
  .face { width: 36px; height: 36px; border-radius: 18px; }
  .link { background: none; border: 0; color: var(--pri); font: inherit; font-size: 14px; cursor: pointer; text-decoration: underline; }
  .err { color: #B3261E; font-size: 14px; }
</style>
</head>
<body>
<main id="app"><p class="sub center">Loading…</p></main>
<script nonce="${nonce}">
(() => {
  const token = ${JSON.stringify(token)};
  const key = "wait-guest-" + token;
  const app = document.getElementById("app");
  let secret = localStorage.getItem(key) || "";
  let data = null;
  let picks = {};
  let message = "";
  let showCode = false;
  const COLORS = ["#F6B26B", "#7FB3E0", "#E58A9A", "#7CC49A", "#B9A3E3", "#F2D06B"];

  const el = (tag, attrs = {}, ...kids) => {
    const node = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs)) {
      if (k === "onclick") node.addEventListener("click", v);
      else if (k === "text") node.textContent = v;
      else node.setAttribute(k, v);
    }
    for (const kid of kids) if (kid) node.append(kid);
    return node;
  };

  async function api(path, body) {
    const res = await fetch("/v1/link/" + token + path, body === undefined
      ? { headers: secret ? { "x-guest-secret": secret } : {} }
      : { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify(body) });
    const json = await res.json().catch(() => ({}));
    return { ok: res.ok, status: res.status, json };
  }

  async function load() {
    const r = await api("");
    if (!r.ok) return gone();
    data = r.json;
    picks = {};
    for (const q of data.questions) picks[q.idx] = new Set((data.me && data.me.votes[q.idx]) || []);
    render();
  }

  function keep(json) {
    if (json.secret) { secret = json.secret; localStorage.setItem(key, secret); }
    if (json.plan) data = json.plan;
  }

  function gone() {
    app.replaceChildren(el("h1", { text: "This link isn't working anymore" }),
      el("p", { class: "sub center", text: "Ask the person who sent it for a new one." }));
  }

  function title() {
    return el("h1", { text: data.emoji ? data.title + " " + data.emoji : data.title });
  }

  function codeCard() {
    if (!data.me) return null;
    const copy = el("button", { class: "small", text: "Copy", onclick: async () => {
      try { await navigator.clipboard.writeText(data.me.code); copy.textContent = "Copied"; } catch {}
    } });
    return el("div", { class: "card spark" },
      el("b", { text: "🎉 Your vote counts" }),
      el("div", { class: "code" }, el("span", { class: "sub", style: "flex:1", text: "Your code, to come back later:" }),
        el("b", { text: data.me.code }), copy),
      el("div", { class: "sub", text: "You won't see results or get the plan. Get wait. for that." }));
  }

  function nameField(id) {
    return data.me ? null : el("input", { id, placeholder: "Your first name", maxlength: "30", autocomplete: "given-name" });
  }

  function codeLink() {
    if (data.me) return null;
    if (!showCode) return el("div", { class: "center" }, el("button", { class: "link", text: "Voted on another phone? Use your code", onclick: () => { showCode = true; render(); } }));
    const input = el("input", { placeholder: "Your code, like JEN-4821", maxlength: "12" });
    return el("div", { class: "card" }, input, el("button", { class: "big", text: "That's me", onclick: async () => {
      const r = await api("/me", { code: input.value });
      if (!r.ok) { message = r.status === 429 ? "Too many tries. Try again in an hour." : "That code didn't work."; render(); return; }
      keep(r.json); showCode = false; message = ""; await load();
    } }));
  }

  function voting() {
    const host = data.host;
    const one = data.questions.length === 1;
    const kids = [title(), el("div", { class: "sub center", text: one ? host + " is asking: " + data.questions[0].text.toLowerCase() : host + " is asking. Tap all that work." })];
    for (const q of data.questions) {
      if (!one) kids.push(el("div", { class: "q", text: q.text }));
      q.options.forEach((label, i) => {
        const on = picks[q.idx].has(i);
        kids.push(el("button", { class: "opt" + (on ? " on" : ""), onclick: () => {
          on ? picks[q.idx].delete(i) : picks[q.idx].add(i); render();
        } }, el("span", { class: "ck", text: on ? "✓" : "" }), el("span", { text: label })));
      });
    }
    kids.push(nameField("name"));
    kids.push(el("button", { class: "big", text: data.me ? "Update my vote" : "Vote", onclick: vote }));
    if (message) kids.push(el("div", { class: "err center", text: message }));
    kids.push(nudgeHost(), codeCard(), codeLink());
    app.replaceChildren(...kids.filter(Boolean));
  }

  async function vote() {
    const votes = {};
    for (const q of data.questions) votes[q.idx] = [...picks[q.idx]];
    if (Object.values(votes).every((v) => v.length === 0)) { message = "Tap the ones that work for you."; render(); return; }
    const name = document.getElementById("name");
    if (name && !name.value.trim()) { message = "Add your first name."; render(); return; }
    const r = await api("/vote", { votes, secret: secret || undefined, name: name ? name.value : undefined });
    if (!r.ok) { message = r.status === 409 ? "Voting on this one just closed." : "That didn't go through. Try again."; await load(); return; }
    keep(r.json); message = ""; await load();
  }

  function decided() {
    const f = data.final || {};
    const when = [f.day && f.day.label, f.time && f.time.label].filter(Boolean).join(" · ");
    const details = el("div", { class: "card" });
    if (when) details.append(el("div", { text: "📅 " + when }));
    if (f.place) details.append(el("div", { text: "📍 " + f.place.label }));
    if (data.address) details.append(el("div", { text: "🏠 " + data.address }));
    else if (data.area) details.append(el("div", {}, el("span", { text: "📍 " + data.area + " " }),
      el("span", { class: "sub", text: "· " + data.host + " shares the address once " + data.host + " says yes" })));
    details.append(el("div", { class: "lbl", text: "GOING?" }));
    details.append(nameField("rsvpname") || "");
    const pills = el("div", { class: "pills" });
    for (const [value, label] of [["yes", "✅ Yes"], ["maybe", "🤔 Maybe"], ["no", "❌ No"]]) {
      pills.append(el("button", { class: "pill" + (data.me && data.me.rsvp === value ? " on" : ""), text: label, onclick: () => rsvp(value) }));
    }
    details.append(pills);
    if (message) details.append(el("div", { class: "err", text: message }));
    const faces = el("div", { class: "faces" });
    for (let i = 0; i < Math.min(data.going || 0, 6); i++) faces.append(el("div", { class: "face", style: "background:" + COLORS[i % COLORS.length] }));
    const going = el("div", { class: "card" }, el("div", { class: "lbl", text: "WHO'S GOING · " + (data.going || 0) }), faces);
    app.replaceChildren(...[title(), el("div", { class: "sub center", text: "From " + data.host + (data.mode === "rsvp" ? "" : " · decided by vote") }),
      details, going, el("div", { class: "sub center", text: "No notifications. If it changes, this link shows the latest." }), codeLink()].filter(Boolean));
  }

  async function rsvp(value) {
    const name = document.getElementById("rsvpname");
    if (name && !name.value.trim()) { message = "Add your first name."; render(); return; }
    const r = await api("/rsvp", { rsvp: value, secret: secret || undefined, name: name ? name.value : undefined });
    if (!r.ok) { message = "That didn't go through. Try again."; render(); return; }
    keep(r.json); message = ""; render();
  }

  // O4: waiting on the host? A guest can give them one 👋.
  function nudgeHost() {
    if (!data.me || !data.me.canNudgeHost) return null;
    return el("div", { class: "center" }, el("button", { class: "link", text: "👋 Nudge " + data.host + " to move it along", onclick: async () => {
      const r = await api("/nudge", { secret });
      if (r.ok) keep(r.json);
      message = r.ok || r.status === 429 ? "Nudged " + data.host + " 👋" : "That didn't go through. Try again.";
      if (data.me) data.me.canNudgeHost = false;
      render();
    } }));
  }

  function waiting() {
    app.replaceChildren(...[title(), el("p", { class: "sub center", text: data.host + " is picking what's next. Check back soon." }),
      nudgeHost(), message ? el("div", { class: "sub center", text: message }) : null, codeCard(), codeLink()].filter(Boolean));
  }

  function render() {
    if (data.state === "decided") return decided();
    if (data.state === "voting" && data.questions.length > 0) return voting();
    return waiting();
  }

  load().catch(gone);
})();
</script>
</body>
</html>
`;
  return new Response(html, {
    headers: {
      "content-type": "text/html; charset=utf-8",
      "cache-control": "no-store",
      "content-security-policy": `default-src 'none'; script-src 'nonce-${nonce}'; style-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`,
      "x-content-type-options": "nosniff",
      "referrer-policy": "no-referrer",
      "x-robots-tag": "noindex, nofollow",
    },
  });
}

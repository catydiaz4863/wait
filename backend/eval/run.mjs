// Runs eval/cases.json against a deployed (or local) backend's /v1/capture and scores it.
//
//   WAIT_URL=https://wait-backend.you.workers.dev WAIT_TOKEN=... node eval/run.mjs
//   ... node eval/run.mjs dishes-in-an-hour spotify     (only some cases)
//
// Each run costs real money (about 1-2¢ per case on the default model).
// Results are saved to eval/results/ (not committed).
//
// A case's "items" are the new things it should create. Cases about changes also
// have "existing" (my list, with refs) and "changes" ({ ref, type, ...fields }):
// every listed change must happen, and nothing else on the list may be touched.
// Cases can also have "images": paths (relative to eval/) of flyers or screenshots.

import { readFile, writeFile, mkdir } from "node:fs/promises";

const url = process.env.WAIT_URL?.replace(/\/+$/, "");
const token = process.env.WAIT_TOKEN;
if (!url || !token) {
  console.error("Set WAIT_URL and WAIT_TOKEN first.");
  process.exit(1);
}

const { cases: allCases } = JSON.parse(await readFile(new URL("./cases.json", import.meta.url), "utf8"));
const only = process.argv.slice(2);
const cases = only.length ? allCases.filter((c) => only.includes(c.id)) : allCases;

const FIELDS = ["kind", "importance", "firmness", "precision", "date", "time", "endDate", "endTime"];

function matches(want, got) {
  return Array.isArray(want) ? want.includes(got) : want === got;
}

/** Problems with one actual item against one expected item ([] = perfect). */
function problems(want, got) {
  const out = [];
  const title = got.title.toLowerCase();
  for (const word of want.titleHas ?? []) if (!title.includes(word)) out.push(`title missing "${word}"`);
  for (const word of want.titleNot ?? []) if (title.includes(word)) out.push(`title has "${word}"`);
  for (const field of FIELDS) {
    if (field in want && !matches(want[field], got[field])) {
      out.push(`${field}: got "${got[field]}", want ${JSON.stringify(want[field])}`);
    }
  }
  if (want.locationHas && !got.location.toLowerCase().includes(want.locationHas)) {
    out.push(`location: got "${got.location}", want "${want.locationHas}"`);
  }
  if (want.peopleHas && !got.people.some((name) => name.toLowerCase().includes(want.peopleHas))) {
    out.push(`people: got ${JSON.stringify(got.people)}, want "${want.peopleHas}"`);
  }
  if (want.noteHas && !got.note.toLowerCase().includes(want.noteHas)) {
    out.push(`note: got "${got.note}", want "${want.noteHas}"`);
  }
  if (want.minutesBetween) {
    const [low, high] = want.minutesBetween;
    if (!(got.minutes >= low && got.minutes <= high)) out.push(`minutes: got ${got.minutes}, want ${low}-${high}`);
  }
  if (want.waitingOnHas && !got.waitingOn.toLowerCase().includes(want.waitingOnHas)) {
    out.push(`waitingOn: got "${got.waitingOn}", want "${want.waitingOnHas}"`);
  }
  return out;
}

/** Pairs each expected item with the actual item that fits it best. */
function grade(testCase, items) {
  const issues = [];
  const extra = items.length - testCase.items.length;
  if (testCase.items.length === 0 && items.length > 0) issues.push(`expected nothing, got ${items.length} item(s)`);
  else if (extra > 0 && !testCase.allowExtraItems) issues.push(`${extra} extra item(s)`);

  const unused = [...items];
  for (const want of testCase.items) {
    let best = null;
    for (const got of unused) {
      const found = problems(want, got);
      if (!best || found.length < best.found.length) best = { got, found };
    }
    if (!best) {
      issues.push(`missing item (${(want.titleHas ?? []).join(" ") || want.kind})`);
      continue;
    }
    unused.splice(unused.indexOf(best.got), 1);
    issues.push(...best.found.map((p) => `"${best.got.title}": ${p}`));
  }
  return issues;
}

/** Checks updates / completes / drops against the expected changes. */
function gradeChanges(testCase, actions) {
  const issues = [];
  const wanted = testCase.changes ?? [];
  for (const want of wanted) {
    const got = actions.find((a) => a.ref === want.ref);
    if (!got) { issues.push(`${want.ref}: expected ${want.type}, got nothing`); continue; }
    if (!matches(want.type, got.type)) issues.push(`${want.ref}: got ${got.type}, want ${want.type}`);
    issues.push(...problems(want, got).map((p) => `${want.ref} "${got.title}": ${p}`));
  }
  for (const got of actions) {
    if (got.type !== "create" && !wanted.some((w) => w.ref === got.ref)) issues.push(`${got.ref}: unexpected ${got.type}`);
  }
  return issues;
}

const TYPES = { jpg: "image/jpeg", jpeg: "image/jpeg", png: "image/png", webp: "image/webp" };

async function loadImages(paths = []) {
  return Promise.all(paths.map(async (path) => ({
    mediaType: TYPES[path.split(".").pop().toLowerCase()] ?? "image/jpeg",
    data: (await readFile(new URL(`./${path}`, import.meta.url))).toString("base64"),
  })));
}

/** Checks list actions against "listChanges": [{ type, listRef | newListHas, textHas, entryRef, store }]. */
function gradeListChanges(testCase, actions = []) {
  const wanted = testCase.listChanges;
  if (!wanted) return [];
  const issues = [];
  const unused = [...actions];
  for (const want of wanted) {
    const index = unused.findIndex((got) =>
      got.type === want.type &&
      (!want.listRef || got.listRef === want.listRef) &&
      (!want.newListHas || got.newList.toLowerCase().includes(want.newListHas)) &&
      (!want.entryRef || got.entryRef === want.entryRef) &&
      (!want.textHas || got.text.toLowerCase().includes(want.textHas)) &&
      (!want.store || got.store.toLowerCase() === want.store.toLowerCase()));
    if (index < 0) issues.push(`missing list ${want.type}: ${JSON.stringify(want)}`);
    else unused.splice(index, 1);
  }
  if (unused.length && !testCase.allowExtraListChanges) issues.push(`extra list actions: ${JSON.stringify(unused.map((a) => [a.type, a.text || a.entryRef]))}`);
  return issues;
}

async function run(testCase) {
  const images = await loadImages(testCase.images);
  const started = Date.now();
  const response = await fetch(`${url}/v1/capture`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: JSON.stringify({ text: testCase.text, now: testCase.now, timeZone: testCase.timeZone, items: testCase.existing ?? [], images, history: testCase.history ?? [], lists: testCase.lists ?? [], memories: testCase.memories ?? [] }),
  });
  const body = await response.json();
  const seconds = (Date.now() - started) / 1000;
  if (!response.ok) return { id: testCase.id, ok: false, issues: [`HTTP ${response.status}: ${body.error}`], seconds, cost: 0 };
  const created = body.actions.filter((a) => a.type === "create");
  const issues = [...grade(testCase, created), ...gradeChanges(testCase, body.actions), ...gradeListChanges(testCase, body.listActions)];
  if (testCase.asks && !body.question) issues.push("expected a question");
  // "suggests": entry refs that must be suggested (any one of a nested list is fine); "suggestsNone": true.
  const suggested = (body.suggestions ?? []).map((s) => s.entryRef);
  for (const want of testCase.suggests ?? []) {
    const options = Array.isArray(want) ? want : [want];
    if (!options.some((ref) => suggested.includes(ref))) issues.push(`suggestions missing ${JSON.stringify(want)}: ${JSON.stringify(suggested)}`);
  }
  // "remembers": words that must be in something remembered; "forgets": refs. Remembering
  // anything in a case that doesn't expect it counts as a problem (it should be rare).
  const remembered = (body.remember ?? []).map((m) => m.text.toLowerCase());
  for (const word of testCase.remembers ?? []) {
    if (!remembered.some((text) => text.includes(word))) issues.push(`remember missing "${word}": ${JSON.stringify(remembered)}`);
  }
  if (!testCase.remembers && !testCase.allowRemember && remembered.length) issues.push(`unexpected remember: ${JSON.stringify(remembered)}`);
  for (const ref of testCase.forgets ?? []) if (!(body.forget ?? []).includes(ref)) issues.push(`forget missing ${ref}`);
  if (!testCase.forgets && (body.forget ?? []).length) issues.push(`unexpected forget: ${JSON.stringify(body.forget)}`);
  if (testCase.suggestsNone && suggested.length) issues.push(`unexpected suggestions: ${JSON.stringify(suggested)}`);
  if (testCase.answers) {
    const answer = (body.answer ?? "").toLowerCase();
    if (!answer) issues.push("expected an answer");
    for (const word of testCase.answers.has ?? []) {
      const options = Array.isArray(word) ? word : [word];
      if (!options.some((o) => answer.includes(o))) issues.push(`answer missing ${JSON.stringify(word)}: "${body.answer}"`);
    }
    const refs = body.answerRefs ?? [];
    for (const ref of testCase.answers.refs ?? []) if (!refs.includes(ref)) issues.push(`answerRefs missing ${ref}: ${JSON.stringify(refs)}`);
    for (const ref of refs) if (!(testCase.answers.refs ?? []).includes(ref) && !(testCase.answers.okRefs ?? []).includes(ref)) issues.push(`answerRefs has extra ${ref}`);
  } else if (body.answer) {
    issues.push(`unexpected answer: "${body.answer}"`);
  }
  return { id: testCase.id, ok: issues.length === 0, issues, actions: body.actions, summary: body.summary, question: body.question, answer: body.answer, listActions: body.listActions, suggestions: body.suggestions, remember: body.remember, forget: body.forget, seconds, cost: body.usage?.costUsd ?? 0, model: body.usage?.model };
}

// A few at a time, to stay friendly with rate limits.
const results = [];
for (let i = 0; i < cases.length; i += 4) {
  results.push(...(await Promise.all(cases.slice(i, i + 4).map(run))));
}

for (const result of results) {
  console.log(`${result.ok ? "✅" : "❌"} ${result.id}  (${result.seconds.toFixed(1)}s)`);
  for (const issue of result.issues) console.log(`     ${issue}`);
}
const passed = results.filter((r) => r.ok).length;
const cost = results.reduce((sum, r) => sum + r.cost, 0);
const seconds = results.map((r) => r.seconds).sort((a, b) => a - b);
console.log(`\n${passed}/${results.length} passed · $${cost.toFixed(3)} · median ${seconds[Math.floor(seconds.length / 2)]?.toFixed(1)}s · ${results.find((r) => r.model)?.model ?? "?"}`);

await mkdir(new URL("./results/", import.meta.url), { recursive: true });
const file = new URL(`./results/${new Date().toISOString().replace(/[:.]/g, "-")}.json`, import.meta.url);
await writeFile(file, JSON.stringify({ passed, total: results.length, cost, results }, null, 2));
console.log(`Saved ${file.pathname}`);

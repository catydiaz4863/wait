// Compares the speech-to-text engines on my own voice notes.
//
//   WAIT_URL=https://wait-backend.you.workers.dev WAIT_TOKEN=... node eval/voice.mjs ~/Desktop/voice-notes
//
// Put .m4a files in that folder (Voice Memos → Share → Save to Files, or AirDrop
// to the Mac). Next to each one you can put a .txt with exactly what I said;
// then each engine gets a word error rate (lower is better). Without it, just read
// the transcripts side by side.
// Costs well under a cent per minute of audio. Results go to eval/results/ (not committed).

import { readdir, readFile, writeFile, mkdir } from "node:fs/promises";
import { join, extname, basename } from "node:path";

const url = process.env.WAIT_URL?.replace(/\/+$/, "");
const token = process.env.WAIT_TOKEN;
const folder = process.argv[2];
if (!url || !token || !folder) {
  console.error("Usage: WAIT_URL=... WAIT_TOKEN=... node eval/voice.mjs <folder with .m4a files>");
  process.exit(1);
}

const TYPES = { ".m4a": "audio/mp4", ".mp4": "audio/mp4", ".mp3": "audio/mpeg", ".wav": "audio/wav", ".aac": "audio/aac" };
const ENGINES = ["nova", "whisper"];

const words = (text) =>
  text.toLowerCase().normalize("NFD").replace(/[̀-ͯ]/g, "").replace(/[^\p{L}\p{N}\s]/gu, " ").split(/\s+/).filter(Boolean);

/** Word error rate: word-level edit distance / words in the reference. */
function wer(reference, hypothesis) {
  const r = words(reference), h = words(hypothesis);
  const row = Array.from({ length: h.length + 1 }, (_, j) => j);
  for (let i = 1; i <= r.length; i++) {
    let previous = row[0];
    row[0] = i;
    for (let j = 1; j <= h.length; j++) {
      const saved = row[j];
      row[j] = Math.min(row[j] + 1, row[j - 1] + 1, previous + (r[i - 1] === h[j - 1] ? 0 : 1));
      previous = saved;
    }
  }
  return r.length ? row[h.length] / r.length : 0;
}

const files = (await readdir(folder)).filter((f) => TYPES[extname(f).toLowerCase()]).sort();
if (!files.length) {
  console.error(`No audio files in ${folder}`);
  process.exit(1);
}

const results = [];
const totals = Object.fromEntries(ENGINES.map((e) => [e, { wer: 0, scored: 0, seconds: 0 }]));
for (const file of files) {
  const audio = await readFile(join(folder, file));
  const reference = await readFile(join(folder, basename(file, extname(file)) + ".txt"), "utf8").catch(() => null);
  console.log(`\n🎙  ${file}`);
  if (reference) console.log(`   said:    ${reference.trim()}`);
  const row = { file, reference, engines: {} };
  for (const engine of ENGINES) {
    const response = await fetch(`${url}/v1/transcribe?engine=${engine}`, {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": TYPES[extname(file).toLowerCase()] },
      body: audio,
    });
    const body = await response.json();
    if (!response.ok || body.engine !== engine) {
      console.log(`   ${engine.padEnd(8)} ❌ ${body.error ?? `fell back to ${body.engine}`}`);
      row.engines[engine] = { error: body.error ?? "fell back" };
      continue;
    }
    const score = reference ? wer(reference, body.text) : null;
    if (score !== null) { totals[engine].wer += score; totals[engine].scored++; }
    totals[engine].seconds += body.seconds;
    console.log(`   ${engine.padEnd(8)} ${body.text}${score !== null ? `   (${Math.round(score * 100)}% wrong)` : ""}`);
    row.engines[engine] = { text: body.text, wer: score, seconds: body.seconds };
  }
  results.push(row);
}

console.log("\nSummary");
for (const engine of ENGINES) {
  const t = totals[engine];
  const rate = t.scored ? `${Math.round((t.wer / t.scored) * 100)}% words wrong on average` : "no .txt files to score against";
  console.log(`   ${engine.padEnd(8)} ${rate} · ${(t.seconds / files.length).toFixed(1)}s per note`);
}

await mkdir(new URL("./results/", import.meta.url), { recursive: true });
const out = new URL(`./results/voice-${new Date().toISOString().replace(/[:.]/g, "-")}.json`, import.meta.url);
await writeFile(out, JSON.stringify({ totals, results }, null, 2));
console.log(`Saved ${out.pathname}`);

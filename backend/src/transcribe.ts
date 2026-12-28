// POST /v1/transcribe: a voice note → text, using speech-to-text on Workers AI.
// The phone then sends that text to /v1/capture like anything I type.
//
//   in:  the audio file as the body (Content-Type: audio/mp4 for the app's .m4a),
//        optional ?engine=nova|whisper
//   out: { text, engine, seconds }
//   ?video=1: the sound of a video I saved (🎬 video to instructions). It must be
//   1:30 or shorter (read from the file itself), or it's refused with video_too_long.
//
// Two engines, both on my Cloudflare account (no extra API key):
//   whisper OpenAI Whisper large v3 turbo, primed with a Spanglish example so it
//           keeps both languages. Default. ≈ $0.0005 a minute.
//   nova    Deepgram Nova-3 with language "multi". ≈ $0.005 a minute. In practice
//           it dropped the Spanish from my Spanglish, so it's opt-in (and the fallback).
// eval/voice.mjs compares them on my own recordings.
//
// Needs the Workers AI binding in wrangler.jsonc: "ai": { "binding": "AI" }.
// The audio is never stored or logged.

export interface TranscribeEnv {
  AI?: Ai;
  /** Optional Worker var: "whisper" (default) or "nova". */
  VOICE_ENGINE?: string;
}

type Engine = "nova" | "whisper";

const MAX_BYTES = 10 * 1024 * 1024; // ≈ 40 minutes at the app's quality; notes are much shorter
const MIN_BYTES = 1000;
/** Videos can be up to 1:30; half a second of slack for rounding. */
export const MAX_VIDEO_SECONDS = 90.5;

export async function transcribe(request: Request, env: TranscribeEnv): Promise<Response> {
  if (!env.AI) {
    return Response.json({ error: "voice_not_configured" }, { status: 503 });
  }

  const length = Number(request.headers.get("Content-Length") ?? 0);
  if (length > MAX_BYTES) return Response.json({ error: "audio_too_long" }, { status: 413 });
  const audio = new Uint8Array(await request.arrayBuffer());
  if (audio.byteLength > MAX_BYTES) return Response.json({ error: "audio_too_long" }, { status: 413 });
  if (audio.byteLength < MIN_BYTES) return Response.json({ error: "audio_too_short" }, { status: 400 });

  const contentType = (request.headers.get("Content-Type") ?? "audio/mp4").split(";")[0].trim();
  const url = new URL(request.url);
  if (url.searchParams.get("video") === "1") {
    // The hard limit, checked here too and not only on the phone.
    const length = mp4Seconds(audio);
    if (length === null) return Response.json({ error: "video_unreadable" }, { status: 400 });
    if (length > MAX_VIDEO_SECONDS) return Response.json({ error: "video_too_long", seconds: Math.round(length) }, { status: 413 });
  }
  const asked = url.searchParams.get("engine") ?? env.VOICE_ENGINE ?? "whisper";
  // Friends' names, so "Hasbanny" is spelled right instead of "has bunny".
  const names = namesHint(url.searchParams.get("names"));
  const order: Engine[] = asked === "nova" ? ["nova", "whisper"] : ["whisper", "nova"];

  const started = Date.now();
  for (const engine of order) {
    try {
      const text = engine === "nova" ? await nova(env.AI, audio, contentType) : await whisper(env.AI, audio, names);
      return Response.json({ text: tidy(text), engine, seconds: (Date.now() - started) / 1000 });
    } catch (error) {
      console.error(`wait. transcribe: ${engine} failed`, String(error).slice(0, 200));
    }
  }
  return Response.json({ error: "transcribe_failed" }, { status: 502 });
}

async function nova(ai: Ai, audio: Uint8Array, contentType: string): Promise<string> {
  const output = await ai.run("@cf/deepgram/nova-3", {
    audio: { body: new Response(audio).body!, contentType },
    language: "multi", // English + Spanish in the same breath
    smart_format: true,
    punctuate: true,
    numerals: true,
    mip_opt_out: true, // keep my audio out of Deepgram's model improvement program
  });
  const text = output.results?.channels?.[0]?.alternatives?.[0]?.transcript;
  if (typeof text !== "string") throw new Error("nova: no transcript");
  return text;
}

async function whisper(ai: Ai, audio: Uint8Array, names = ""): Promise<string> {
  const output = await ai.run("@cf/openai/whisper-large-v3-turbo", {
    audio: base64(audio),
    task: "transcribe", // never translate: keep the Spanish in Spanish
    vad_filter: true,
    condition_on_previous_text: false, // avoids repeated-phrase loops
    // Whisper copies the style of its prompt. A prompt that itself switches languages
    // (with Spanish accents) keeps it from translating or dropping either one.
    initial_prompt: names ? `${SPANGLISH_PROMPT} ${names}` : SPANGLISH_PROMPT,
  });
  if (typeof output.text !== "string") throw new Error("whisper: no text");
  return withoutPromptEcho(output.text, names);
}

/** On silence Whisper sometimes "hears" its own prompt. Drop any sentence of it that shows up word for word. */
export function withoutPromptEcho(text: string, names = ""): string {
  let out = text;
  for (const sentence of [...SPANGLISH_PROMPT.split(/(?<=\.)\s+/), names].filter(Boolean)) {
    out = out.split(sentence.trim()).join(" ");
  }
  return out;
}

const SPANGLISH_PROMPT =
  "Okay so mañana tengo dentist a las tres, y después I need to call the landlord. " +
  "El brunch con Maya se movió para el domingo, so I'll pick up the cake el sábado. " +
  "Ah, y tengo que pagarle a Priya los cuarenta dólares.";

/** "Cat,Hasbanny" → "Friends: Cat, Hasbanny." (at most 30 short names), or "". */
export function namesHint(raw: string | null): string {
  if (!raw) return "";
  const names = raw.split(",")
    .map((name) => name.replace(/[^\p{L}\p{M}' .-]/gu, "").replace(/\s+/g, " ").trim())
    .filter((name) => name.length > 0 && name.length <= 30)
    .slice(0, 30);
  return names.length ? `Friends: ${names.join(", ")}.` : "";
}

/**
 * How long an .m4a / .mp4 file is, from its movie header ("mvhd"), or null when there
 * isn't one. Walks the top-level boxes to "moov", then its children.
 */
export function mp4Seconds(bytes: Uint8Array): number | null {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  const find = (start: number, end: number, type: string): [number, number] | null => {
    let at = start;
    while (at + 8 <= end) {
      let size = view.getUint32(at);
      let header = 8;
      const name = String.fromCharCode(bytes[at + 4], bytes[at + 5], bytes[at + 6], bytes[at + 7]);
      if (size === 1) {
        if (at + 16 > end) return null;
        size = Number(view.getBigUint64(at + 8));
        header = 16;
      } else if (size === 0) {
        size = end - at;
      }
      if (size < header || at + size > end) return null;
      if (name === type) return [at + header, at + size];
      at += size;
    }
    return null;
  };
  const moov = find(0, bytes.byteLength, "moov");
  if (!moov) return null;
  const mvhd = find(moov[0], moov[1], "mvhd");
  if (!mvhd) return null;
  const [body, end] = mvhd;
  const version = bytes[body];
  if (version === 1) {
    if (body + 32 > end) return null;
    const scale = view.getUint32(body + 20);
    const duration = Number(view.getBigUint64(body + 24));
    return scale > 0 ? duration / scale : null;
  }
  if (body + 20 > end) return null;
  const scale = view.getUint32(body + 12);
  const duration = view.getUint32(body + 16);
  return scale > 0 ? duration / scale : null;
}

function base64(bytes: Uint8Array): string {
  let binary = "";
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunk));
  }
  return btoa(binary);
}

function tidy(text: string): string {
  return text.replace(/\s+/g, " ").trim();
}

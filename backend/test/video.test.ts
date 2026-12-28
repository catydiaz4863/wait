// 🎬 Video to instructions: the 1:30 limit on the sound, and what Claude is told.
import { describe, expect, it } from "vitest";
import { MAX_VIDEO_SECONDS, mp4Seconds, transcribe } from "../src/transcribe";
import { parseCaptureRequest, userMessage, videoSection } from "../src/capture";

/** A tiny .m4a: ftyp, then moov with an mvhd that says `seconds` (timescale 44100). */
function m4a(seconds: number, { version = 0, moovLast = false } = {}): Uint8Array {
  const box = (type: string, body: Uint8Array) => {
    const out = new Uint8Array(8 + body.length);
    new DataView(out.buffer).setUint32(0, out.length);
    out.set([...type].map((c) => c.charCodeAt(0)), 4);
    out.set(body, 8);
    return out;
  };
  const scale = 44100;
  const mvhdBody = new Uint8Array(version === 1 ? 108 : 96);
  const v = new DataView(mvhdBody.buffer);
  mvhdBody[0] = version;
  if (version === 1) {
    v.setUint32(20, scale);
    v.setBigUint64(24, BigInt(Math.round(seconds * scale)));
  } else {
    v.setUint32(12, scale);
    v.setUint32(16, Math.round(seconds * scale));
  }
  const ftyp = box("ftyp", new TextEncoder().encode("M4A isomM4A "));
  const moov = box("moov", box("mvhd", mvhdBody));
  const mdat = box("mdat", new Uint8Array(2000));
  const parts = moovLast ? [ftyp, mdat, moov] : [ftyp, moov, mdat];
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const p of parts) { out.set(p, at); at += p.length; }
  return out;
}

describe("how long the sound is", () => {
  it("reads the movie header, wherever it is", () => {
    expect(mp4Seconds(m4a(52))).toBeCloseTo(52, 2);
    expect(mp4Seconds(m4a(89.9, { moovLast: true }))).toBeCloseTo(89.9, 2);
    expect(mp4Seconds(m4a(134, { version: 1 }))).toBeCloseTo(134, 2);
  });

  it("is null for anything that isn't an mp4", () => {
    expect(mp4Seconds(new Uint8Array(3000))).toBeNull();
    expect(mp4Seconds(new TextEncoder().encode("hello there, not a video at all"))).toBeNull();
  });
});

describe("the 1:30 limit on the server", () => {
  const env = { AI: { run: async () => ({ text: "uno, dos, tres" }) } as unknown as Ai };
  const post = (body: Uint8Array, query = "?video=1") =>
    transcribe(new Request(`https://w.test/v1/transcribe${query}`, { method: "POST", body, headers: { "Content-Type": "audio/mp4" } }), env);

  it("refuses a video's sound over 1:30", async () => {
    const response = await post(m4a(134));
    expect(response.status).toBe(413);
    expect(await response.json()).toEqual({ error: "video_too_long", seconds: 134 });
  });

  it("lets 1:30 through, with half a second for rounding", async () => {
    expect(MAX_VIDEO_SECONDS).toBe(90.5);
    expect((await post(m4a(90.3))).status).toBe(200);
    expect((await post(m4a(91))).status).toBe(413);
  });

  it("refuses a video's sound it can't measure", async () => {
    expect((await post(new Uint8Array(3000))).status).toBe(400);
  });

  it("leaves voice notes alone", async () => {
    expect((await post(m4a(300), "")).status).toBe(200);
  });
});

describe("a video in the chat", () => {
  const base = { text: "", now: "2026-12-28T10:00:00-06:00", timeZone: "America/Chicago", items: [] };
  const video = { seconds: 52.4, said: "Hoy vamos a hacer tinga, so first boil the chicken", onScreen: "TINGA DE POLLO\n1 lb pechuga" };

  it("needs no words when there's a video", () => {
    expect(parseCaptureRequest({ ...base, video }).video).toEqual(video);
    expect(() => parseCaptureRequest(base)).toThrow();
  });

  it("refuses one over 1:30", () => {
    expect(() => parseCaptureRequest({ ...base, video: { ...video, seconds: 134 } })).toThrow();
    expect(() => parseCaptureRequest({ ...base, video: { ...video, said: "x".repeat(7000) } })).toThrow();
  });

  it("tells Claude what's said and shown", () => {
    const message = userMessage({ ...base, video, images: [] });
    expect(message).toContain("They shared a video they saved (0:52)");
    expect(message).toContain("<said>\nHoy vamos a hacer tinga");
    expect(message).toContain("<on_screen>\nTINGA DE POLLO");
    expect(message).toContain("(nothing, just the video)");
    expect(videoSection({ seconds: 90, said: "", onScreen: "" }, 3)).toContain("(1:30)");
    expect(videoSection({ seconds: 90, said: "", onScreen: "" }, 3)).toContain("(no speech)");
    expect(videoSection({ seconds: 90, said: "", onScreen: "" }, 3)).toContain("are frames from it");
  });
});

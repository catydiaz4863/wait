// Place search through Google, so the key stays here and never ships in the app.
//
//   POST /v1/places/search  {query, session, lat?, lon?} → {results: [{id, name, address, meters}]}
//   POST /v1/places/details {id, session}               → {place: {name, address, latitude, longitude}}
//
// Kept inside Google's free tier: Autocomplete with a session token (free when the
// session ends in a Details call), and Details asks only for Essentials fields
// (address and location; never photos, ratings or hours). Each account gets a daily
// cap; past it, or with no key set, the phone quietly uses Apple Maps instead.

import { z } from "zod";

export interface PlacesEnv {
  DB: D1Database;
  /** Set by the owner with `wrangler secret put GOOGLE_PLACES_KEY`. Never in the repo. */
  GOOGLE_PLACES_KEY?: string;
  /** Google calls per account per UTC day (default 300). */
  PLACES_DAILY_LIMIT?: string;
}

const DEFAULT_DAILY_LIMIT = 300;
const AUTOCOMPLETE_URL = "https://places.googleapis.com/v1/places:autocomplete";
const DETAILS_URL = "https://places.googleapis.com/v1/places/";
/** Essentials only: these stay in the free tier. */
const DETAILS_FIELDS = "location,formattedAddress,shortFormattedAddress";

const Session = z.string().regex(/^[A-Za-z0-9-]{8,64}$/);

const SearchRequest = z.object({
  query: z.string().trim().min(2).max(120),
  session: Session,
  lat: z.number().min(-90).max(90).optional(),
  lon: z.number().min(-180).max(180).optional(),
});
export type SearchRequest = z.infer<typeof SearchRequest>;

const DetailsRequest = z.object({
  id: z.string().regex(/^[A-Za-z0-9_-]{4,300}$/),
  session: Session,
  name: z.string().max(200).optional(),
});

export type Suggestion = { id: string; name: string; address: string; meters: number | null };
export type FoundPlace = { name: string; address: string; latitude: number; longitude: number };

export function parseSearchRequest(body: unknown): SearchRequest {
  return SearchRequest.parse(body);
}

/** What Google's Autocomplete sends → up to 6 places (no query predictions). */
export function cleanSuggestions(raw: unknown): Suggestion[] {
  const suggestions = (raw as { suggestions?: unknown[] })?.suggestions;
  if (!Array.isArray(suggestions)) return [];
  const found: Suggestion[] = [];
  for (const entry of suggestions) {
    const prediction = (entry as { placePrediction?: Record<string, any> })?.placePrediction;
    if (!prediction || typeof prediction.placeId !== "string") continue;
    const name = String(prediction.structuredFormat?.mainText?.text ?? prediction.text?.text ?? "").trim();
    if (!name) continue;
    const address = String(prediction.structuredFormat?.secondaryText?.text ?? "").trim();
    const meters = typeof prediction.distanceMeters === "number" ? Math.round(prediction.distanceMeters) : null;
    found.push({ id: prediction.placeId, name: name.slice(0, 200), address: address.slice(0, 300), meters });
    if (found.length === 6) break;
  }
  return found;
}

/** What Google's Place Details sends → the place, or null without a location. */
export function cleanDetails(raw: unknown, name: string): FoundPlace | null {
  const place = raw as Record<string, any> | null;
  const latitude = place?.location?.latitude;
  const longitude = place?.location?.longitude;
  if (typeof latitude !== "number" || typeof longitude !== "number") return null;
  let address = String(place?.shortFormattedAddress ?? place?.formattedAddress ?? "").trim();
  // "Planet Fitness, 4500 S Lamar Blvd, Austin": the name is shown on its own already.
  if (name && address.toLowerCase().startsWith(name.toLowerCase() + ", ")) address = address.slice(name.length + 2);
  return { name: name.trim() || address, address, latitude, longitude };
}

export async function placesSearch(request: Request, env: PlacesEnv, accountId: string): Promise<Response> {
  let body: SearchRequest;
  try {
    body = parseSearchRequest(await request.json());
  } catch (error) {
    return Response.json({ error: "bad_request", detail: String(error) }, { status: 400 });
  }
  const stop = await guard(env, accountId);
  if (stop) return stop;

  const ask: Record<string, unknown> = { input: body.query, sessionToken: body.session };
  if (body.lat !== undefined && body.lon !== undefined) {
    const center = { latitude: body.lat, longitude: body.lon };
    ask.locationBias = { circle: { center, radius: 40000 } };
    ask.origin = center;
  }
  const answer = await fetch(AUTOCOMPLETE_URL, {
    method: "POST",
    headers: { "Content-Type": "application/json", "X-Goog-Api-Key": env.GOOGLE_PLACES_KEY! },
    body: JSON.stringify(ask),
  });
  if (!answer.ok) return googleSaidNo(answer);
  return Response.json({ results: cleanSuggestions(await answer.json()) });
}

export async function placeDetails(request: Request, env: PlacesEnv, accountId: string): Promise<Response> {
  let body: z.infer<typeof DetailsRequest>;
  try {
    body = DetailsRequest.parse(await request.json());
  } catch (error) {
    return Response.json({ error: "bad_request", detail: String(error) }, { status: 400 });
  }
  const stop = await guard(env, accountId);
  if (stop) return stop;

  const url = `${DETAILS_URL}${encodeURIComponent(body.id)}?sessionToken=${encodeURIComponent(body.session)}`;
  const answer = await fetch(url, {
    headers: { "X-Goog-Api-Key": env.GOOGLE_PLACES_KEY!, "X-Goog-FieldMask": DETAILS_FIELDS },
  });
  if (!answer.ok) return googleSaidNo(answer);
  const place = cleanDetails(await answer.json(), body.name ?? "");
  if (!place) return Response.json({ error: "no_place" }, { status: 404 });
  return Response.json({ place });
}

/** No key, or this account is past today's cap: the phone uses Apple. Counts the call. */
async function guard(env: PlacesEnv, accountId: string): Promise<Response | null> {
  if (!env.GOOGLE_PLACES_KEY) return Response.json({ error: "google_off" }, { status: 503 });
  const limit = Number(env.PLACES_DAILY_LIMIT ?? DEFAULT_DAILY_LIMIT);
  const today = new Date().toISOString().slice(0, 10);
  let used: number | null;
  try {
    used = await env.DB.prepare(
      `INSERT INTO place_use (account_id, day, calls) VALUES (?1, ?2, 1)
       ON CONFLICT (account_id, day) DO UPDATE SET calls = calls + 1
       RETURNING calls`,
    ).bind(accountId, today).first<number>("calls");
    // Only today's count is needed: the first call of a day clears older ones.
    if (used === 1) {
      await env.DB.prepare("DELETE FROM place_use WHERE account_id = ?1 AND day < ?2").bind(accountId, today).run();
    }
  } catch (error) {
    // e.g. the table isn't there yet: the phone uses Apple instead of failing each search.
    console.error("wait. places: counting failed", error);
    return Response.json({ error: "google_off" }, { status: 503 });
  }
  if ((used ?? 0) > limit) return Response.json({ error: "daily_limit" }, { status: 429 });
  return null;
}

async function googleSaidNo(answer: Response): Promise<Response> {
  console.error("wait. places: Google said", answer.status, (await answer.text()).slice(0, 300));
  // 429 = the hard daily quota set in Google Cloud: stop here, the phone uses Apple.
  return Response.json({ error: answer.status === 429 ? "google_quota" : "google_error" }, { status: 503 });
}

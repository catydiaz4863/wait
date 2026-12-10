// Google's answers → only what the phone needs, and only real places.
import { describe, expect, it } from "vitest";
import { cleanDetails, cleanSuggestions, parseSearchRequest } from "../src/places";

describe("place search", () => {
  it("keeps places with their distance and skips query predictions", () => {
    const found = cleanSuggestions({
      suggestions: [
        { placePrediction: { placeId: "abc123", distanceMeters: 1287.4,
          structuredFormat: { mainText: { text: "Planet Fitness" }, secondaryText: { text: "4500 S Lamar Blvd, Austin, TX" } } } },
        { queryPrediction: { text: { text: "planet fitness near me" } } },
        { placePrediction: { placeId: "def456", text: { text: "Planet Fitness Anderson" } } },
      ],
    });
    expect(found).toEqual([
      { id: "abc123", name: "Planet Fitness", address: "4500 S Lamar Blvd, Austin, TX", meters: 1287 },
      { id: "def456", name: "Planet Fitness Anderson", address: "", meters: null },
    ]);
    expect(cleanSuggestions({})).toEqual([]);
    expect(cleanSuggestions(null)).toEqual([]);
  });

  it("needs a location for a place, and drops the name from the address", () => {
    expect(cleanDetails({
      location: { latitude: 30.21, longitude: -97.79 },
      shortFormattedAddress: "Planet Fitness, 4500 S Lamar Blvd, Austin",
    }, "Planet Fitness")).toEqual({
      name: "Planet Fitness", address: "4500 S Lamar Blvd, Austin", latitude: 30.21, longitude: -97.79,
    });
    expect(cleanDetails({ formattedAddress: "1 Main St" }, "Home")).toBeNull();
  });

  it("only takes a sane search", () => {
    expect(parseSearchRequest({ query: " heb ", session: "3F2504E0-4F89-11D3" }).query).toBe("heb");
    expect(() => parseSearchRequest({ query: "h", session: "3F2504E0-4F89-11D3" })).toThrow();
    expect(() => parseSearchRequest({ query: "heb", session: "bad token!" })).toThrow();
  });
});

// ✨ Estimate the rest (59.5): only names go out; only sane guesses come back.
import { describe, expect, it } from "vitest";
import { cleanGuesses, parseEstimateRequest, userMessage } from "../src/estimate";

const body = parseEstimateRequest({
  things: [{ ref: "e1", text: "Ancho chiles", quantity: 2 }, { ref: "e2", text: "Tortillas" }, { ref: "e3", text: "Something nice" }],
});

describe("estimate", () => {
  it("sends only the names and how many", () => {
    expect(body.currency).toBe("USD");
    expect(userMessage(body)).toBe("Currency: USD\ne1: Ancho chiles ×2\ne2: Tortillas\ne3: Something nice");
  });

  it("refuses odd requests", () => {
    expect(() => parseEstimateRequest({ things: [] })).toThrow();
    expect(() => parseEstimateRequest({ things: [{ ref: "e1", text: "x" }], currency: "dollars" })).toThrow();
    expect(() => parseEstimateRequest({ things: Array.from({ length: 61 }, (_, i) => ({ ref: `e${i}`, text: "x" })) })).toThrow();
  });

  it("keeps only guesses for what was asked, once, in cents", () => {
    const raw = { guesses: [
      { ref: "e1", price: 4.5 }, { ref: "e1", price: 9 }, { ref: "e2", price: 3.999 },
      { ref: "zz", price: 2 }, { ref: "e3", price: 0 }, { ref: "e3", price: 99999 },
    ] };
    expect(cleanGuesses(raw, body)).toEqual([{ ref: "e1", cents: 450 }, { ref: "e2", cents: 400 }]);
    expect(cleanGuesses(null, body)).toEqual([]);
    expect(cleanGuesses({ guesses: "no" }, body)).toEqual([]);
  });
});

describe("a fallback when the AI declines", () => {
  it("is asked for on Opus and Sonnet, not Haiku", async () => {
    const { refusalFallback } = await import("../src/capture");
    expect(refusalFallback("claude-opus-5-5")).toEqual({ betas: ["server-side-fallback-2026-07-01"], fallbacks: "default" });
    expect(refusalFallback("claude-sonnet-5-6").fallbacks).toBe("default");
    expect(refusalFallback("claude-haiku-5-5")).toEqual({});
  });
});

// Voice: friends' names as a spelling hint.
import { describe, expect, it } from "vitest";
import { namesHint, withoutPromptEcho } from "../src/transcribe";

describe("names hint", () => {
  it("lists short names and drops anything odd", () => {
    expect(namesHint("Cat,Hasbanny, Ángel Ruiz")).toBe("Friends: Cat, Hasbanny, Ángel Ruiz.");
    expect(namesHint("Cat,<script>,{}")).toBe("Friends: Cat, script.");
    expect(namesHint("")).toBe("");
    expect(namesHint(null)).toBe("");
  });

  it("is never heard back as words", () => {
    expect(withoutPromptEcho("Friends: Cat, Hasbanny.", "Friends: Cat, Hasbanny.").trim()).toBe("");
    expect(withoutPromptEcho("Remind Hasbanny to call", "Friends: Cat, Hasbanny.")).toBe("Remind Hasbanny to call");
  });
});

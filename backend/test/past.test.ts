// Past plans: the phone sends only the matches, read only, and the chat says so when there are none.
import { describe as group, expect, it } from "vitest";
import { cleanActions, describePast, parseCaptureRequest, userMessage, type Action } from "../src/capture";
import { PAST_RULES } from "../src/past";

const base = { text: "where did sam and i go last month?", now: "2026-12-26T09:30:00-05:00", timeZone: "America/New_York", items: [] };
const dinner = {
  ref: "p1", title: "Dinner", kind: "plan", importance: "nice", firmness: "flexible", status: "done",
  precision: "exact", date: "2026-11-14", time: "19:30", endDate: "", endTime: "21:00", partOfDay: "",
  waitingOn: "", location: "Casa Mono, 52 Irving Pl", people: ["Sam"],
};

group("past plans", () => {
  it("are optional: an app that didn't search sends none, and the message has no section", () => {
    const body = parseCaptureRequest(base);
    expect(body.past).toBeUndefined();
    expect(userMessage(body)).not.toContain("Their past plans");
  });

  it("show in the message when the phone found some", () => {
    const body = parseCaptureRequest({ ...base, past: [dinner] });
    expect(body.past?.[0].ref).toBe("p1");
    expect(describePast(body.past![0])).toBe("p1 | plan | Dinner | Sat 2026-11-14 19:30-21:00 | nice | flexible | at Casa Mono, 52 Irving Pl | with Sam | done");
    expect(userMessage(body)).toContain("Their past plans (searched on their phone for this message):\np1 | plan | Dinner");
  });

  it("say plainly when the phone searched and nothing matched", () => {
    expect(userMessage(parseCaptureRequest({ ...base, past: [] }))).toContain("Their past plans (searched on their phone for this message):\n(nothing saved matched)");
    expect(PAST_RULES).toContain("Never guess or invent past plans");
  });

  it("only take p refs with a past status", () => {
    expect(() => parseCaptureRequest({ ...base, past: [{ ...dinner, ref: "i1" }] })).toThrow();
    expect(() => parseCaptureRequest({ ...base, past: [{ ...dinner, status: "open" }] })).toThrow();
    expect(() => parseCaptureRequest({ ...base, past: Array.from({ length: 21 }, (_, i) => ({ ...dinner, ref: `p${i + 1}` })) })).toThrow();
  });

  it("can't be changed: an update to a p ref is dropped, a copy is a new item", () => {
    const body = parseCaptureRequest({ ...base, past: [dinner] });
    const fields = { ...dinner, note: "", repeats: { every: 1, unit: "", weekdays: [], monthDay: 0, until: "" }, dueDate: "", dueTime: "", area: "personal", forFriend: "", sessions: 0, sessionMinutes: 0, wakeUp: false } as unknown as Action;
    const kept = cleanActions([{ ...fields, type: "complete", ref: "p1" }, { ...fields, type: "create", ref: "p1", date: "2027-01-01" }], body.items);
    expect(kept).toHaveLength(1);
    expect(kept[0].type).toBe("create");
    expect(kept[0].ref).toBe("");
  });
});

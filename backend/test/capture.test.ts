// The cleaners between Claude's answer and the phone: whatever the model sends,
// the phone only ever gets consistent items, real refs and sane dates.
import { describe as group, expect, it } from "vitest";
import {
  describeHabit,
  type Action,
  type ExistingItem,
  type ExistingList,
  type KnownHabit,
  cleanActions,
  cleanActionsWithIndex,
  cleanFriendNames,
  cleanChoices, keptChoices, cleanPoll,
  cleanDiscover,
  cleanHabitChecks,
  cleanScheduleActions,
  describeSchedule,
  parseScheduleLine,
  jsonPart,
  parseFindTime,
  parseHabitLine,
  cleanHabitActions,
  type ScheduleAction,
  type KnownSchedule,
  cleanListActions,
  describeList,
  type ListAction,
  cleanMemories,
  cleanRepeats,
  cleanSuggestions,
  cleanLinkActions,
  describe,
  normalize,
  parseCaptureRequest,
  userMessage,
  whereTheyAre,
  describeRepeats as describeRepeatsLine,
  parsePoll,
  parseRepeats,
  withAddOns,
} from "../src/capture";

const NEVER = { every: 1, unit: "" as const, weekdays: [], monthDay: 0, until: "" };

function action(fields: Partial<Action> = {}): Action {
  return {
    type: "create", ref: "", title: "Thing", kind: "task", importance: "nice", firmness: "flexible",
    precision: "none", date: "", time: "", endDate: "", endTime: "", partOfDay: "", waitingOn: "",
    location: "", people: [], note: "", minutes: 0, dueDate: "", dueTime: "", area: "personal", sessions: 0, wakeUp: false,
    forFriend: "", repeats: { ...NEVER },
    ...fields,
  };
}

function existing(fields: Partial<ExistingItem> = {}): ExistingItem {
  return {
    ref: "i1", title: "Brunch with Maya", kind: "plan", importance: "must", firmness: "locked", status: "open",
    precision: "exact", date: "2026-12-12", time: "11:00", endDate: "", endTime: "", partOfDay: "",
    waitingOn: "", location: "", people: [], repeats: { ...NEVER }, dueDate: "", dueTime: "", area: "personal",
    ...fields,
  };
}

group("normalize", () => {
  it("drops times that don't fit the precision", () => {
    const out = normalize(action({ precision: "exact", date: "2026-12-10", time: "", partOfDay: "evening" }));
    expect(out.precision).toBe("day");
    expect(out.partOfDay).toBe("");
  });

  it("makes anything without a real date undated", () => {
    const out = normalize(action({ precision: "exact", date: "next friday", time: "19:00" }));
    expect(out).toMatchObject({ precision: "none", date: "", time: "" });
  });

  it("turns a backwards range into a single day", () => {
    expect(normalize(action({ precision: "range", date: "2026-12-20", endDate: "2026-12-19" })).precision).toBe("day");
  });

  it("only plans keep firmness and only loops keep who they wait on", () => {
    const task = normalize(action({ firmness: "locked", waitingOn: "Priya" }));
    expect(task).toMatchObject({ firmness: "flexible", waitingOn: "" });
    const loop = normalize(action({ kind: "loop", waitingOn: "Priya" }));
    expect(loop.waitingOn).toBe("Priya");
  });

  it("keeps minutes for to-dos only, between 0 and 240", () => {
    expect(normalize(action({ minutes: 999 })).minutes).toBe(240);
    expect(normalize(action({ kind: "plan", minutes: 60 })).minutes).toBe(0);
  });

  it("trims and dedupes people", () => {
    expect(normalize(action({ people: [" Maya ", "Maya", "", "Leo"] })).people).toEqual(["Maya", "Leo"]);
  });

  group("deadlines", () => {
    it("keeps a due date and caps sessions at 4", () => {
      const out = normalize(action({ dueDate: "2026-12-13", dueTime: "23:59", sessions: 9, area: "school" }));
      expect(out).toMatchObject({ dueDate: "2026-12-13", dueTime: "23:59", sessions: 4, area: "school" });
    });

    it("keeps a wake-up only on a plan with an exact time", () => {
      expect(normalize(action({ kind: "plan", precision: "exact", date: "2026-12-12", time: "08:30", wakeUp: true })).wakeUp).toBe(true);
      expect(normalize(action({ kind: "task", precision: "exact", date: "2026-12-12", time: "08:30", wakeUp: true })).wakeUp).toBe(false);
      expect(normalize(action({ kind: "plan", precision: "day", date: "2026-12-12", wakeUp: true })).wakeUp).toBe(false);
    });

    it("has no sessions without a due date, and no due date on plans", () => {
      expect(normalize(action({ sessions: 3 })).sessions).toBe(0);
      const plan = normalize(action({ kind: "plan", dueDate: "2026-12-13", sessions: 2 }));
      expect(plan).toMatchObject({ dueDate: "", dueTime: "", sessions: 0 });
    });

    it("drops a bad due time but keeps the day", () => {
      expect(normalize(action({ dueDate: "2026-12-13", dueTime: "midnight" }))).toMatchObject({
        dueDate: "2026-12-13", dueTime: "",
      });
    });
  });
});

group("cleanRepeats", () => {
  it("needs a real first day", () => {
    expect(cleanRepeats({ every: 1, unit: "week", weekdays: [], monthDay: 0, until: "" }, "")).toEqual(NEVER);
  });

  it("keeps weekdays in order for weekly, and only for weekly", () => {
    const weekly = cleanRepeats({ every: 1, unit: "week", weekdays: ["thu", "tue"], monthDay: 5, until: "" }, "2026-12-08");
    expect(weekly).toMatchObject({ weekdays: ["tue", "thu"], monthDay: 0 });
    const monthly = cleanRepeats({ every: 1, unit: "month", weekdays: ["mon"], monthDay: 15, until: "" }, "2026-12-15");
    expect(monthly).toMatchObject({ weekdays: [], monthDay: 15 });
  });

  it("clamps every and ignores an end before the start", () => {
    const out = cleanRepeats({ every: 0, unit: "day", weekdays: [], monthDay: 0, until: "2026-01-01" }, "2026-12-08");
    expect(out).toMatchObject({ every: 1, until: "" });
  });
});

group("cleanActions", () => {
  it("drops changes to items I don't have, and a second change to the same one", () => {
    const actions = [
      action({ type: "update", ref: "i9" }),
      action({ type: "update", ref: "i1", title: "Brunch" }),
      action({ type: "drop", ref: "i1" }),
      action({ title: "New one" }),
    ];
    const out = cleanActionsWithIndex(actions, [existing()]);
    expect(out.actions.map((a) => a.title)).toEqual(["Brunch", "New one"]);
    expect(out.from).toEqual([1, 3]);
  });

  it("clears the ref on creates", () => {
    expect(cleanActions([action({ ref: "i1" })], [existing()])[0].ref).toBe("");
  });
});

group("describe", () => {
  it("is one line with what matters", () => {
    const line = describe(existing({ location: "Marlowe's", people: ["Maya"] }));
    expect(line).toBe("i1 | plan | Brunch with Maya | Sat 2026-12-12 11:00 | must | locked | at Marlowe's | with Maya");
  });

  it("shows due dates and non-personal areas", () => {
    const line = describe(existing({
      kind: "task", title: "Bio: quiz", precision: "none", date: "", time: "",
      dueDate: "2026-12-13", dueTime: "23:59", area: "school",
    }));
    expect(line).toContain("due 2026-12-13 23:59");
    expect(line).toContain("school");
  });
});

const lists: ExistingList[] = [
  { ref: "l1", name: "Groceries", kind: "shopping", fields: [], entries: [
    { ref: "e1", text: "Eggs", store: "", note: "", type: "", been: false, loved: false, details: "" },
  ] },
  { ref: "l2", name: "Restaurants to try", kind: "places", fields: [], entries: [
    { ref: "e2", text: "Marlowe's", store: "", note: "", type: "café", been: false, loved: true, details: "" },
  ] },
  { ref: "l3", name: "Holiday gifts", kind: "ideas", fields: ["price", "for who", "link", "stages: Idea, Bought, Given"], entries: [
    { ref: "e3", text: "Concert tickets", store: "", note: "", type: "", been: false, loved: false, details: "for Maya · Idea" },
  ] },
];

group("cleanListActions", () => {
  const list = (fields: Partial<ListAction>): ListAction => ({
    type: "add", listRef: "", newList: "", newListKind: "general", entryRef: "", text: "",
    store: "", note: "", price: 0, forWho: "", link: "", quantity: 0, tags: [], stage: "", fields: [],
    ingredients: [], steps: [], minutes: 0, serves: 0, addOns: "", ...fields,
  });

  it("adds to real lists, or makes a named new one", () => {
    const out = cleanListActions([
      list({ listRef: "l1", text: " Milk ", newList: "ignored" }),
      list({ listRef: "l7", text: "Gift", newList: "Gift ideas" }),
      list({ listRef: "l7", text: "Nowhere" }),
      list({ listRef: "l1", text: "  " }),
    ], lists);
    expect(out.map((a) => [a.listRef, a.newList, a.text])).toEqual([["l1", "", "Milk"], ["", "Gift ideas", "Gift"]]);
  });

  it("checks real entries once", () => {
    const out = cleanListActions([
      list({ type: "check", entryRef: "e1" }),
      list({ type: "remove", entryRef: "e1" }),
      list({ type: "check", entryRef: "e9" }),
    ], lists);
    expect(out.map((a) => a.type)).toEqual(["check"]);
  });

  it("fills add-ons within reason (60)", () => {
    const [candle] = cleanListActions([list({
      listRef: "l3", text: "Candle", price: 24.499, forWho: " Maya ", link: "etsy.com/x", quantity: 1,
      tags: ["#cozy", "cozy", " "], fields: [{ name: "Shop", value: " Etsy " }, { name: "", value: "x" }],
    })], lists);
    expect(candle).toMatchObject({ price: 24.5, forWho: "Maya", link: "", quantity: 0, tags: ["cozy"], fields: [{ name: "Shop", value: "Etsy" }] });
    const [tacos] = cleanListActions([list({
      listRef: "l3", text: "Birria", ingredients: ["3 lb chuck", "", "salt"], steps: ["Toast", "Braise"], minutes: 180.4, serves: -2, price: -5,
      link: "https://tiktok.com/@a/1",
    })], lists);
    expect(tacos).toMatchObject({ ingredients: ["3 lb chuck", "salt"], steps: ["Toast", "Braise"], minutes: 180, serves: 0, price: 0, link: "https://tiktok.com/@a/1" });
  });

  it("updates real entries once (60)", () => {
    const out = cleanListActions([
      list({ type: "update", entryRef: "e3", stage: "Bought", price: 90 }),
      list({ type: "update", entryRef: "e3", price: 1 }),
      list({ type: "update", entryRef: "e42", price: 1 }),
    ], lists);
    expect(out).toHaveLength(1);
    expect(out[0]).toMatchObject({ type: "update", entryRef: "e3", stage: "Bought", price: 90 });
  });

  it("shows each list's add-ons and what things hold (60)", () => {
    expect(describeList(lists[2])).toBe(
      "l3 Holiday gifts (ideas) [has: price; for who; link; stages: Idea, Bought, Given]: e3 Concert tickets {for Maya · Idea}");
    expect(describeList(lists[0])).toBe("l1 Groceries (shopping): e1 Eggs");
  });

  it("loving a place that isn't on a list adds it", () => {
    const out = cleanListActions([list({ type: "love", listRef: "l2", entryRef: "e99", text: "Ramen Kiko" })], lists);
    expect(out[0]).toMatchObject({ type: "love", entryRef: "", listRef: "l2", text: "Ramen Kiko" });
  });
});

group("cleanHabitChecks", () => {
  const habits: KnownHabit[] = [{ ref: "h1", name: "Gym", perWeek: 3, days: [], usual: "" }];

  it("keeps real habits on real, recent days, once each", () => {
    const out = cleanHabitChecks([
      { type: "check", habitRef: "h1", date: "2026-12-08" },
      { type: "check", habitRef: "h1", date: "2026-12-08" },
      { type: "check", habitRef: "h2", date: "2026-12-08" },
      { type: "check", habitRef: "h1", date: "2026-12-09" },   // tomorrow
      { type: "check", habitRef: "h1", date: "2026-02-30" },   // not a day
      { type: "check", habitRef: "h1", date: "2026-08-01" },   // too long ago
    ], habits, "2026-12-08");
    expect(out).toEqual([{ type: "check", habitRef: "h1", date: "2026-12-08" }]);
  });
});

group("cleanMemories", () => {
  it("skips what's already known and empty ones, and forgets only real refs", () => {
    const out = cleanMemories(
      [{ text: "  Maya is  their sister ", category: "people" }, { text: "Loves tacos", category: "likes" }, { text: " ", category: "other" }],
      ["m1", "m9"],
      [{ ref: "m1", text: "Old fact", category: "other" }, { ref: "m2", text: "loves tacos", category: "likes" }],
    );
    expect(out.remember).toEqual([{ text: "Maya is their sister", category: "people" }]);
    expect(out.forget).toEqual(["m1"]);
  });
});

group("suggestions and discover", () => {
  const cleaned = cleanActionsWithIndex([
    action({ type: "update", ref: "i9" }),                // dropped
    action({ kind: "plan", title: "Date night" }),        // kept as index 0
  ], [existing()]);

  it("re-points suggestions at the cleaned plan and needs a real place", () => {
    const out = cleanSuggestions([
      { action: 1, entryRef: "e2", reason: " cozy " },
      { action: 1, entryRef: "e1", reason: "eggs aren't a place" },
      { action: 0, entryRef: "e2", reason: "that action was dropped" },
    ], cleaned, lists);
    expect(out).toEqual([{ action: 0, entryRef: "e2", reason: "cozy" }]);
  });

  it("keeps a search, tied to its plan when there is one", () => {
    expect(cleanDiscover({ query: "  seafood   spot ", action: 1, reason: "r" }, cleaned))
      .toEqual({ query: "seafood spot", action: 0, reason: "r" });
    expect(cleanDiscover({ query: "tacos", action: 0, reason: "" }, cleaned)?.action).toBe(-1);
    expect(cleanDiscover({ query: " ", action: 1, reason: "" }, cleaned)).toBeNull();
  });
});

group("where the chat was opened", () => {
  const groceries = { ref: "l1", name: "Groceries", kind: "shopping", entries: [] } as unknown as ExistingList;
  const base = { text: "eggs", now: "2026-12-10T10:00:00-05:00", timeZone: "America/New_York", items: [] };

  it("points things at the list they're looking at", () => {
    expect(whereTheyAre({ kind: "list", list: "l1" }, [groceries])).toContain('list l1 "Groceries"');
    expect(userMessage({ ...base, lists: [groceries], screen: { kind: "list", list: "l1" } })).toContain('looking at their list l1 "Groceries"');
  });

  it("says nothing for Home, an unknown list, or the evening debrief", () => {
    expect(whereTheyAre({ kind: "home" }, [groceries])).toBe("");
    const recipes: ExistingList = { ref: "l2", name: "Recipes", kind: "general", fields: ["recipe (ingredients, steps, minutes, serves)"], entries: [
      { ref: "e5", text: "Caldo de res", store: "", note: "", type: "", been: false, loved: false, details: "" },
    ] };
    const hint = whereTheyAre({ kind: "list", list: "l2", entry: "e5" }, [groceries, recipes]);
    expect(hint).toContain('e5 "Caldo de res" on their list l2 "Recipes"');
    expect(hint).toContain("update (entryRef e5)");
    // 62.4: the open recipe's words go along, only when sent.
    expect(hint).not.toContain("Its recipe now");
    const withRecipe = whereTheyAre({ kind: "list", list: "l2", entry: "e5", ingredients: ["2 papas", "Sal al gusto"], steps: ["Hierve la carne."] }, [recipes]);
    expect(withRecipe).toContain('ingredients: "2 papas", "Sal al gusto".');
    expect(withRecipe).toContain('steps: 1) "Hierve la carne."');
    expect(withRecipe).toContain("whole new ingredients and steps");
    // An entry that isn't there: just the list.
    expect(whereTheyAre({ kind: "list", list: "l2", entry: "e99" }, [recipes])).toContain('list l2 "Recipes". Things to add');
    expect(whereTheyAre({ kind: "list", list: "l9" }, [groceries])).toBe("");
    expect(whereTheyAre(undefined, [groceries])).toBe("");
    expect(userMessage({ ...base, lists: [groceries], mode: "debrief", screen: { kind: "list", list: "l1" } })).not.toContain("looking at their list");
  });

  it("works for older apps that send no screen, and ignores one it doesn't know", () => {
    expect(parseCaptureRequest(base).screen).toBeUndefined();
    expect(parseCaptureRequest({ ...base, screen: { kind: "settings" } }).screen).toBeUndefined();
    expect(parseCaptureRequest({ ...base, screen: { kind: "habits" } }).screen).toEqual({ kind: "habits" });
  });

  it("knows which apps understand proposals (older ones send nothing)", () => {
    expect(parseCaptureRequest(base).features).toEqual([]);
    expect(parseCaptureRequest({ ...base, features: ["thinking"] }).features).toEqual(["thinking"]);
    expect(parseCaptureRequest({ ...base, features: "thinking" }).features).toEqual([]);
  });
});

group("work and school schedules", () => {
  const hospital: KnownSchedule = {
    ref: "s1", name: "Hospital", area: "work", kind: "changing", summary: "",
    days: [{ date: "2026-12-10", hours: ["07:00-19:00"] }, { date: "2026-12-11", hours: [] }],
  };
  const noRotation = { on: 0, off: 0, unit: "days", startDay: "", start: "", end: "" } as const;
  const action = (over: Partial<ScheduleAction>): ScheduleAction => ({
    type: "create", scheduleRef: "", name: "Work", area: "work", kind: "weekly",
    week: [], rotation: { ...noRotation }, shifts: [], offDays: [], ...over,
  });

  it("shows their hours for the coming days", () => {
    const text = describeSchedule(hospital);
    expect(text).toContain("s1 Hospital (work, changes week to week)");
    expect(text).toContain("Thu 12-10 07:00-19:00; Fri 12-11 off");
  });

  it("is optional for older apps", () => {
    const base = { text: "hi", now: "2026-12-10T10:00:00-05:00", timeZone: "America/New_York", items: [] };
    expect(parseCaptureRequest(base).schedules).toEqual([]);
    expect(parseCaptureRequest({ ...base, schedules: [hospital] }).schedules?.[0].name).toBe("Hospital");
  });

  it("keeps real hours and drops what can't be applied", () => {
    const kept = cleanScheduleActions([
      action({ week: [{ day: "mon", start: "09:00", end: "17:00" }, { day: "tue", start: "9am", end: "17:00" }] }),
      action({ week: [] }),
      action({ kind: "rotation", rotation: { on: 3, off: 3, unit: "months", startDay: "2026-12-01", start: "07:00", end: "19:00" } }),
      action({ type: "shifts", scheduleRef: "s1", shifts: [{ date: "2026-12-12", start: "19:00", end: "07:00" }], offDays: ["2026-12-24", "soon"] }),
      action({ type: "shifts", scheduleRef: "s9", shifts: [{ date: "2026-12-12", start: "07:00", end: "15:00" }] }),
    ], [hospital]);
    expect(kept).toHaveLength(3);
    expect(kept[0].week).toEqual([{ day: "mon", start: "09:00", end: "17:00" }]);
    expect(kept[1].rotation.on).toBe(3);
    expect(kept[2].offDays).toEqual(["2026-12-24"]);
  });
});

group("schedule output from the model", () => {
  it("reads one line per change into hours the phone can use", () => {
    const made = parseScheduleLine("create | name=Hospital | area=work | kind=changing | shifts=2026-12-12 19:00-07:00, soon | week=mon 9:00-17:00, funday 09:00-17:00");
    expect(made?.name).toBe("Hospital");
    expect(made?.kind).toBe("changing");
    expect(made?.shifts).toEqual([{ date: "2026-12-12", start: "19:00", end: "07:00" }]);
    expect(made?.week).toEqual([{ day: "mon", start: "09:00", end: "17:00" }]);
    expect(made?.rotation.on).toBe(0);
  });

  it("reads rotations, days off and refs, and skips nonsense", () => {
    const rotation = parseScheduleLine("create | name=Rig | kind=rotation | rotation=3 on 3 off months from 2026-12-01 6:00-18:00");
    expect(rotation?.rotation).toEqual({ on: 3, off: 3, unit: "months", startDay: "2026-12-01", start: "06:00", end: "18:00" });
    const off = parseScheduleLine("shifts | ref=s1 | off=2026-12-24, 2026-12-25");
    expect(off?.scheduleRef).toBe("s1");
    expect(off?.offDays).toEqual(["2026-12-24", "2026-12-25"]);
    expect(parseScheduleLine("hello there")).toBeNull();
  });
});

group("reading the reply", () => {
  it("finds the JSON even inside code fences", () => {
    expect(jsonPart('```json\n{"a": 1}\n```')).toBe('{"a": 1}');
    expect(jsonPart('{"a": {"b": 2}}')).toBe('{"a": {"b": 2}}');
  });
});

group("finding a time", () => {
  it("reads what to look for, kept to the next two weeks", () => {
    expect(parseFindTime("Groceries | 45 | 2026-12-10 | 2026-12-13 | Evening", "2026-12-10"))
      .toEqual({ title: "Groceries", minutes: 45, from: "2026-12-10", to: "2026-12-13", part: "evening", with: [], look: "" });
    expect(parseFindTime(" | x | 2026-12-01 | 2027-03-01 | ", "2026-12-10"))
      .toEqual({ title: "", minutes: 60, from: "2026-12-10", to: "2026-12-23", part: "", with: [], look: "" });
    expect(parseFindTime("", "2026-12-10")).toBeNull();
    expect(parseFindTime("Gym | 60 | soon | later", "2026-12-10")).toBeNull();
  });
  it("reads who it's with and whether it's about when they work", () => {
    expect(parseFindTime(" | 60 | 2026-12-12 | 2026-12-13 |  | the crew, Angel, Angel | ", "2026-12-10"))
      .toMatchObject({ with: ["the crew", "Angel"], look: "" });
    expect(parseFindTime(" | 60 | 2026-12-10 | 2026-12-13 |  | Angel | Work", "2026-12-10")).toMatchObject({ with: ["Angel"], look: "work" });
    expect(parseFindTime(" | 60 | 2026-12-10 | 2026-12-13 |  | Maya | maybe", "2026-12-10")).toMatchObject({ look: "" });
  });
});

group("making and changing habits", () => {
  const gym = { ref: "h1", name: "Gym", perWeek: 3, days: [], usual: "" };
  it("reads creates and updates", () => {
    expect(parseHabitLine("create | name=Read | emoji=📚 | perWeek=4")).toMatchObject({ type: "create", name: "Read", emoji: "📚", perWeek: 4, days: null, time: "" });
    expect(parseHabitLine("update | ref=h1 | time=6:00-7:30 | days=Mon, Wednesday, fri | place=Planet Fitness | calendar=yes"))
      .toMatchObject({ habitRef: "h1", time: "06:00-07:30", days: ["mon", "wed", "fri"], place: "Planet Fitness", calendar: "yes" });
    expect(parseHabitLine("update | ref=h1 | time=off | days=off")).toMatchObject({ time: "off", days: [] });
    expect(parseHabitLine("delete | ref=h1")).toBeNull();
  });

  it("keeps real changes only", () => {
    const kept = cleanHabitActions([
      parseHabitLine("create | name=Read"),
      parseHabitLine("create | name=gym"),  // already a habit
      parseHabitLine("update | ref=h9 | perWeek=2"),
      parseHabitLine("update | ref=h1 | perWeek=4"),
    ], [gym]);
    expect(kept.map((a) => a.name || a.habitRef)).toEqual(["Read", "h1"]);
    expect(kept[0].perWeek).toBe(3);
  });

  it("tells the model the usual time when there is one", () => {
    expect(describeHabit({ ...gym, usual: "Mon, Wed 6 PM – 7 PM · Planet Fitness" })).toContain("usually Mon, Wed 6 PM");
  });
});

group("thinking it through", () => {
  it("keeps up to 3 short, different choices", () => {
    expect(cleanChoices([" Both ", "Just study", "both", "", "Saturday instead", "A fourth one"])).toEqual([
      "Both", "Just study", "Saturday instead",
    ]);
    expect(cleanChoices(["x".repeat(41)])).toEqual([]);
  });

  it("keeps taps for an answer that offers something, not next to changes", () => {
    const offTopic = { thinking: false, answer: "I don't follow the news 🙂 Want a reminder?", actions: [], choices: ["⏰ Remind me tonight", "No thanks"] };
    expect(keptChoices(offTopic)).toEqual(["⏰ Remind me tonight", "No thanks"]);
    expect(keptChoices({ ...offTopic, answer: "" })).toEqual([]);
    expect(keptChoices({ ...offTopic, actions: [{}] })).toEqual([]);
    expect(keptChoices({ ...offTopic, actions: [{}], thinking: true })).toEqual(["⏰ Remind me tonight", "No thanks"]);
  });
});

group("a friend's to-do", () => {
  it("is a plain new task for them, with nothing of ours on it", () => {
    const [out] = cleanActions([action({
      title: "Call the landlord", forFriend: "  Angel ", kind: "plan", people: ["Angel"], wakeUp: true,
      precision: "exact", date: "2026-12-15", time: "17:00",
      repeats: { every: 1, unit: "week", weekdays: [], monthDay: 0, until: "" },
    })], []);
    expect(out).toMatchObject({
      forFriend: "Angel", kind: "task", people: [], wakeUp: false, precision: "exact", date: "2026-12-15", time: "17:00",
    });
    expect(out.repeats.unit).toBe("");
  });

  it("only on new things", () => {
    const [out] = cleanActions([action({ type: "update", ref: "i1", forFriend: "Angel" })], [
      { ref: "i1", title: "Thing" } as never,
    ]);
    expect(out.forFriend).toBe("");
  });
});

group("friends' names", () => {
  it("are cleaned, not refused", () => {
    expect(cleanFriendNames(["Cat", " Hasbanny ", "Cat", "", 7, "x".repeat(41), "<b>Leo</b>"])).toEqual(["Cat", "Hasbanny", "bLeo/b"]);
    expect(cleanFriendNames("Cat")).toEqual([]);
    expect(cleanFriendNames(undefined)).toEqual([]);
  });

  it("go in the message so the spelling is right", () => {
    const base = { text: "remind kat to call the landlord", now: "2026-12-13T10:00", timeZone: "America/Chicago", items: [] };
    expect(userMessage({ ...base, friends: ["Cat", "Hasbanny"] })).toContain("Their friends on wait. (how they're spelled): Cat, Hasbanny");
    expect(userMessage(base)).not.toContain("friends on wait.");
  });
});


group("shared plan offers (34.24)", () => {
  const posada = {
    title: " Posada ", emoji: "🎄",
    questions: [
      { kind: "day", text: "Which day?", options: [
        { label: "Sat 19", value: "2026-12-19" }, { label: "Sun 20", value: "2026-12-20" }, { label: "Bad", value: "soon" },
        { label: "Sat 19", value: "2026-12-19" },
      ] },
      { kind: "time", text: "", options: [{ label: "9 AM", value: "09:00" }, { label: "10 AM", value: "10:00" }] },
      { kind: "place", text: "Where?", options: [{ label: "Marlowe's", value: "" }] },
      { kind: "vibes", text: "Vibe?", options: [{ label: "a", value: "" }, { label: "b", value: "" }] },
    ],
  };

  it("keeps good questions with 2+ options, for apps that know plans", () => {
    expect(cleanPoll(posada, ["thinking", "polls"])).toEqual({
      title: "Posada", emoji: "🎄",
      questions: [
        { kind: "day", text: "Which day?", options: [{ label: "Sat 19", value: "2026-12-19" }, { label: "Sun 20", value: "2026-12-20" }] },
        { kind: "time", text: "What time?", options: [{ label: "9 AM", value: "09:00" }, { label: "10 AM", value: "10:00" }] },
      ],
    });
  });

  it("offers nothing to older apps, with no title, or with nothing to vote on", () => {
    expect(cleanPoll(posada, ["thinking"])).toBeNull();
    expect(cleanPoll({ ...posada, title: "" }, ["polls"])).toBeNull();
    expect(cleanPoll({ ...posada, questions: [posada.questions[2]] }, ["polls"])).toBeNull();
  });
});

group("one-line answers (a smaller answer format)", () => {
  it("reads repeats the way the schedule writes them", () => {
    for (const rule of [
      { every: 1, unit: "week" as const, weekdays: ["tue" as const, "thu" as const], monthDay: 0, until: "2027-05-08" },
      { every: 2, unit: "week" as const, weekdays: [], monthDay: 0, until: "" },
      { every: 1, unit: "month" as const, weekdays: [], monthDay: 15, until: "" },
      { every: 1, unit: "day" as const, weekdays: [], monthDay: 0, until: "" },
    ]) {
      expect(parseRepeats(describeRepeatsLine(rule))).toEqual(rule);
    }
    expect(parseRepeats("every other week").every).toBe(2);
    expect(parseRepeats("Every Week on Mon, Wed, Fri").weekdays).toEqual(["mon", "wed", "fri"]);
    expect(parseRepeats("").unit).toBe("");
    expect(parseRepeats("sometimes").unit).toBe("");
  });

  it("reads a poll", () => {
    const poll = parsePoll("🌮 Taco night | day: Which day? = Sat 19 (2026-12-19); Sun 20 (2026-12-20) | place: Where? = Marlowe's; Home");
    expect(poll.title).toBe("Taco night");
    expect(poll.emoji).toBe("🌮");
    expect(poll.questions).toEqual([
      { kind: "day", text: "Which day?", options: [{ label: "Sat 19", value: "2026-12-19" }, { label: "Sun 20", value: "2026-12-20" }] },
      { kind: "place", text: "Where?", options: [{ label: "Marlowe's", value: "" }, { label: "Home", value: "" }] },
    ]);
    expect(parsePoll("").title).toBe("");
  });

  it("reads list add-ons into their fields", () => {
    const base = {
      type: "add" as const, listRef: "l3", newList: "", newListKind: "general" as const, entryRef: "", text: "Candle",
      store: "", note: "", price: 0, forWho: "", link: "", quantity: 0, tags: [], stage: "", fields: [],
      ingredients: [], steps: [], minutes: 0, serves: 0,
    };
    const out = withAddOns({ ...base, addOns: "price: $24.50 | for: Maya | link: https://etsy.com/x?a=1 | how many: 2 | tags: cozy, gift | stage: Idea | serves: 6 | Author: Ann Patchett" });
    expect(out).toMatchObject({
      price: 24.5, forWho: "Maya", link: "https://etsy.com/x?a=1", quantity: 2, tags: ["cozy", "gift"], stage: "Idea", serves: 6,
      fields: [{ name: "Author", value: "Ann Patchett" }],
    });
    // Already filled (an older answer format) wins; nothing to read changes nothing.
    expect(withAddOns({ ...base, price: 10, addOns: "price: 24" }).price).toBe(10);
    expect(withAddOns({ ...base, addOns: "" })).toEqual({ ...base, addOns: "" });
  });
});

group("linked", () => {
  const cleaned = cleanActionsWithIndex([
    action({ type: "update", ref: "i9" }),              // dropped: no such item
    action({ kind: "plan", title: "Mom's birthday brunch" }), // a0 once cleaned
    action({ title: "Order the cake" }),                  // a1
    action({ title: "Remind Angel", forFriend: "Angel" }), // a2, a friend's: never linked
  ], [existing()]);
  const body = {
    items: [existing(), existing({ ref: "i2", title: "Party" })],
    lists,
    habits: [{ ref: "h1", name: "Call Mom" } as unknown as KnownHabit],
    declinedLinks: ["i2 i1"],
  };

  it("re-points action refs and keeps only real refs", () => {
    expect(cleanLinkActions([
      "link a2 a1",       // the cake for the brunch
      "link l1 to a1",    // a list
      "link h1 > a1",     // a habit
      "link a3 a1",       // the friend's to-do
      "link a0 a1",       // dropped action
      "link i7 a1",       // no such item
      "link a1 a1",       // itself
      "link a1 a2",       // the same pair again
      "nonsense",
    ], cleaned, body)).toEqual([
      { type: "link", a: "a1", b: "a0" },
      { type: "link", a: "l1", b: "a0" },
      { type: "link", a: "h1", b: "a0" },
    ]);
  });

  it("unlinks only existing things, and never asks about a pair they said No to", () => {
    expect(cleanLinkActions(["unlink a1 i1", "unlink l1 i1", "ask i1 i2", "ask a1 i2"], cleaned, body)).toEqual([
      { type: "unlink", a: "l1", b: "i1" },
      { type: "ask", a: "a0", b: "i2" },
    ]);
  });

  it("shows what's linked to an item", () => {
    expect(describe(existing({ linked: ["l1", "i2"] }))).toContain("linked: l1, i2");
    expect(describe(existing())).not.toContain("linked");
  });

  it("reads the pairs said No to, and an old app's request without them", () => {
    const base = { text: "hi", now: "2026-12-10T10:00:00-05:00", timeZone: "America/New_York", items: [] };
    expect(parseCaptureRequest({ ...base, declinedLinks: ["i1 i2"] }).declinedLinks).toEqual(["i1 i2"]);
    expect(parseCaptureRequest(base).declinedLinks).toEqual([]);
    expect(userMessage({ ...parseCaptureRequest(base), declinedLinks: ["i1 i2"] })).toContain("never ask about them again: i1 i2");
  });
});

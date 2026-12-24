/// <reference types="node" />
// Which model should the chat use? Sends the same fake messages through the real chat
// with each model and prints what each costs, how long it took, and whether it got it
// right. Only fake test data, never anyone's real lists.
//
// Run from backend/ (costs about $1 of AI for all models together):
//   ANTHROPIC_API_KEY=… npx tsx scripts/model-check.ts
//   ANTHROPIC_API_KEY=… npx tsx scripts/model-check.ts claude-haiku-5-5   (just one)
import { capture, type ExistingItem, type ExistingList } from "../src/capture";
import { makeD1 } from "../test/d1";

const MODELS = process.argv.slice(2).length
  ? process.argv.slice(2)
  : ["claude-opus-5-5", "claude-sonnet-5-6", "claude-haiku-5-5"];

const NOW = "2026-12-10T09:00:00-05:00"; // a Thursday
const ZONE = "America/New_York";

type Reply = {
  actions: { type: string; ref: string; title: string; date: string; time: string; dueDate: string }[];
  listActions: { type: string; listRef: string; entryRef: string; text: string; price: number; forWho: string; ingredients: string[] }[];
  answer: string;
  summary: string;
  question: string;
  usage?: { model: string; costUsd: number };
  error?: string;
};

function item(ref: string, title: string, date: string, time: string): ExistingItem {
  return {
    ref, title, kind: "plan", importance: "nice", firmness: "flexible", status: "open",
    precision: time ? "exact" : "day", date, time, endDate: "", endTime: "", partOfDay: "",
    waitingOn: "", location: "", people: [], repeats: { every: 1, unit: "", weekdays: [], monthDay: 0, until: "" },
    dueDate: "", dueTime: "", area: "personal",
  };
}

function entry(ref: string, text: string, details = "") {
  return { ref, text, store: "", note: "", type: "", been: false, loved: false, details };
}

const groceries: ExistingList = { ref: "l1", name: "Groceries", kind: "shopping", entries: [entry("e1", "Eggs"), entry("e2", "Tortillas")], fields: [] };
const gifts: ExistingList = { ref: "l2", name: "Gift ideas", kind: "ideas", entries: [], fields: ["price", "for who"] };
const recipes: ExistingList = {
  ref: "l3", name: "Recetas", kind: "general", fields: ["recipe (ingredients, steps, minutes, serves)"],
  entries: [entry("e3", "Caldo de res", "3 ingredients")],
};
const dentist = item("i1", "Dentist", "2026-12-11", "15:00");

type Case = {
  name: string;
  text: string;
  items?: ExistingItem[];
  lists?: ExistingList[];
  screen?: Record<string, unknown>;
  check: (r: Reply) => string | null; // null = right, else what went wrong
};

const has = (r: Reply, type: string) => r.actions.filter((a) => a.type === type);

const CASES: Case[] = [
  {
    name: "one plan",
    text: "dentist tomorrow at 3",
    check: (r) => has(r, "create").some((a) => a.date === "2026-12-11" && a.time === "15:00") ? null : "no plan tomorrow at 3pm",
  },
  {
    name: "Spanglish, two plans",
    text: "mañana tengo gym a las 6am y luego cena con Ale a las 8",
    check: (r) => {
      const made = has(r, "create");
      if (made.length < 2) return `${made.length} plans, wanted 2`;
      return made.some((a) => a.time === "06:00") && made.some((a) => a.time === "20:00") ? null : "times are off";
    },
  },
  {
    name: "move a plan",
    text: "move the dentist to monday same time",
    items: [dentist],
    check: (r) => has(r, "update").some((a) => a.ref === "i1" && a.date === "2026-12-14" && a.time === "15:00") ? null : "dentist not moved to Monday at 3",
  },
  {
    name: "add to the open list",
    text: "milk, cilantro and 2 avocados",
    lists: [groceries],
    screen: { kind: "list", list: "l1" },
    check: (r) => {
      const added = r.listActions.filter((a) => a.type === "add" && a.listRef === "l1");
      return added.length === 3 && r.actions.length === 0 ? null : `${added.length} added, ${r.actions.length} plans made`;
    },
  },
  {
    name: "check off",
    text: "got the eggs",
    lists: [groceries],
    check: (r) => r.listActions.some((a) => a.type === "check" && a.entryRef === "e1") ? null : "eggs not checked off",
  },
  {
    name: "question only",
    text: "what do I have tomorrow?",
    items: [dentist],
    check: (r) => r.answer && r.actions.length === 0 && /dentist/i.test(r.answer) ? null : "didn't answer with the dentist",
  },
  {
    name: "a gift with add-ons",
    text: "maya would love this candle, $24 etsy",
    lists: [gifts],
    check: (r) => {
      const add = r.listActions.find((a) => a.type === "add" && a.listRef === "l2");
      if (!add) return "not added to Gift ideas";
      return add.price === 24 && /maya/i.test(add.forWho) && !/\$|maya/i.test(add.text) ? null : `price ${add.price}, for "${add.forWho}", text "${add.text}"`;
    },
  },
  {
    name: "a due date",
    text: "pay rent by the 1st, $1200",
    check: (r) => has(r, "create").some((a) => a.dueDate === "2027-01-01" || a.date === "2027-01-01") ? null : "not due Jan 1",
  },
  {
    name: "a busy week",
    text: "ugh this week: friday dr appt 10am, saturday turn in essay due 11:59pm, sunday shift 2-10, and pick up meds sometime",
    check: (r) => has(r, "create").length >= 4 ? null : `${has(r, "create").length} things, wanted 4`,
  },
  {
    name: "translate the open recipe",
    text: "can you make this recipe in english",
    lists: [recipes],
    screen: {
      kind: "list", list: "l3", entry: "e3",
      ingredients: ["2 chayotes medianos", "3 zanahorias", "Sal al gusto"],
      steps: ["Hierve la carne con agua y sal por 1 hora.", "Agrega las zanahorias."],
    },
    check: (r) => {
      const update = r.listActions.find((a) => a.type === "update" && a.entryRef === "e3");
      if (!update) return "recipe not updated";
      const words = update.ingredients.join(" ").toLowerCase();
      return update.ingredients.length === 3 && /carrot/.test(words) && /salt/.test(words) ? null : `got: ${update.ingredients.join(" | ")}`;
    },
  },
];

async function run(model: string, c: Case) {
  const env = {
    ANTHROPIC_API_KEY: process.env.ANTHROPIC_API_KEY,
    CAPTURE_MODEL: model,
    DB: makeD1(),
  } as unknown as Parameters<typeof capture>[1];
  const body = { text: c.text, now: NOW, timeZone: ZONE, items: c.items ?? [], lists: c.lists ?? [], screen: c.screen };
  const started = Date.now();
  const response = await capture(new Request("https://wait.test/v1/capture", { method: "POST", body: JSON.stringify(body) }), env, "test");
  const seconds = (Date.now() - started) / 1000;
  const reply = (await response.json()) as Reply;
  const problem = reply.error ? `error: ${reply.error}` : c.check(reply);
  return { seconds, cost: reply.usage?.costUsd ?? 0, problem };
}

async function main() {
  if (!process.env.ANTHROPIC_API_KEY) {
    console.error("Set ANTHROPIC_API_KEY first (paste it in the terminal, not in a chat).");
    process.exit(1);
  }

  const totals: { model: string; right: number; cost: number; seconds: number }[] = [];
  for (const model of MODELS) {
    console.log(`\n=== ${model}`);
    let right = 0, cost = 0, seconds = 0;
    for (const c of CASES) {
      const result = await run(model, c);
      cost += result.cost;
      seconds += result.seconds;
      if (!result.problem) right += 1;
      console.log(`${result.problem ? "✗" : "✓"} ${c.name.padEnd(26)} ${result.seconds.toFixed(1).padStart(5)}s  ${(result.cost * 100).toFixed(2).padStart(5)}¢  ${result.problem ?? ""}`);
    }
    totals.push({ model, right, cost, seconds });
  }

  console.log("\nmodel                right   avg ¢/message   avg seconds");
  for (const t of totals) {
    console.log(`${t.model.padEnd(20)} ${`${t.right}/${CASES.length}`.padStart(5)}   ${((t.cost / CASES.length) * 100).toFixed(2).padStart(13)}   ${(t.seconds / CASES.length).toFixed(1).padStart(11)}`);
  }
}

main();

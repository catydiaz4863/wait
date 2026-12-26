// Past plans for the chat: "like this morning's", "where did Sam and I go last month?".
//
// The phone searches its own history and sends only the few matches (refs "p1", "p2"…),
// and only when the message looks back. Things marked "Don't send to AI" never come.
// `past` missing: the phone didn't search. `past: []`: it searched and nothing matched.

/** How past plans work. Added to the system prompt, so it stays fixed and cacheable. */
export const PAST_RULES = `Past plans ("Their past plans" in the message, refs p1, p2…)
- Done, dropped or passed things the phone found for this message. They're only for reading: never update, complete or drop a p ref.
- Copying one ("another vet appointment like this morning's", "same as last time but Friday"): create a new item with the past plan's title, kind, importance, area, place, people and length, plus anything they changed. Put the past plan's ref in answerRefs.
- Questions about the past ("where did Sam and I go last month?", "when did I last get a haircut?"): answer from "Their past plans", most recent first; answerRefs = those refs.
- "Their past plans" says nothing matched, or isn't in the message, and they asked about the past or to copy one: say plainly you don't have it saved ("I don't have anything saved with Sam from last month."). Never guess or invent past plans. Offer to add it if they tell you.`;

/** A past item in one line: like "Their schedule", plus what happened to it. */
export function pastSection(lines: string[] | undefined): string {
  if (lines === undefined) return "";
  return `Their past plans (searched on their phone for this message):\n${lines.length ? lines.join("\n") : "(nothing saved matched)"}\n\n`;
}

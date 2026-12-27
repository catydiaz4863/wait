# wait. — Product Requirements (v0)

> *For everything you swore you'd remember.*

**Status:** Draft v0 · living document · Last updated 2026-12-05
**Owner / only user:** me
**How this doc evolves:** we discuss in chat, I update this file. Decisions get logged at the bottom.

---

## 1. The problem

I don't struggle to *organize* information. I struggle to **remember to look at it and keep it up to date.**

- I forget plans even when they're written down, because I don't proactively check.
- When someone asks "are you free on the 12th?", checking is tedious enough that I just guess.
- I forget to mark things done, update statuses, or follow up on loose ends.
- Manual data entry is tedious, so I stop doing it.
- I think out loud, often in Spanglish, not in structured forms.
- My plans are spontaneous and fuzzy ("Saturday, sometime in the afternoon"). I pivot constantly during the day.
- Past systems died because: too many separate apps, too much manual tracking, not customizable, paid subscriptions that didn't fit, and **notifications so useless I forgot the app existed.**

## 2. North star

> **"Did it happen?"**

I can pivot all day long. What matters is that at the end, I know **what got done, what didn't, and what happens to the leftovers**: what has to carry forward and what can be let go.

Every feature should be judged against that question.

## 3. Product principles

1. **Bring it to me.** Notifications, the lock screen, and widgets are the main interface. The app itself is secondary.
2. **One gesture.** Every notification can be answered without opening the app. Common actions take about 5 seconds or less.
3. **Capture is lossless and lazy.** Talk, type, or snap a photo. wait. does the structuring. The original input is always kept.
4. **Never invent.** Ambiguity is stored *as* ambiguity ("Saturday, afternoon-ish"). wait. asks only when it actually matters.
5. **Guess, then let me correct.** Defaults over questions. Corrections are one tap.
6. **Flexible by default, firm when it counts.** Most overlaps are fine and only *flagged*. But some things are **🔒 can't-miss** (a trip, a flight, a concert): anything that collides with those gets a clear warning, never a silent overlap.
7. **Never shame.** No red overdue counters, no broken streaks, no guilt backlog. Stale optional things quietly expire.
8. **Survives being ignored.** After a week away, I get a short "here's what's still live" summary, not a wall of overdue items.
9. **One app, not five.** Plans, tasks, bills, IOUs, and workouts live together, but as one simple model, not five feature silos.
10. **Deterministic first, AI where it earns it.** The LLM interprets language and images. Code handles dates, conflicts, scheduling, statuses, and reminders.

## 4. Core concept: everything is an **Item**

Plans, tasks, open loops, IOUs, bills, and workouts are all the same underlying thing with different defaults.

### 4.1 Item fields (conceptual)

| Field | Notes |
|---|---|
| `title` | Short, human. |
| `kind` | `plan` · `task` · `loop` (waiting on someone or something) · `money` · `recurring` (bills, subscriptions, workouts). Mostly inferred. |
| `firmness` | For plans: **`tentative`** (maybe) · **`flexible`** (default; can be moved or ditched) · **`🔒 locked`** (can't miss). Inferred by wait. (trips, flights, tickets, bookings → locked; a concert or wedding locks once I have tickets or say I can't miss it; a poster alone gets asked Going · Maybe · Just save it; "got the tickets" locks it); I correct with one tap on the plan's page (Locked · Flexible · Maybe). |
| `importance` | **`must`** (carries forward, escalates gently) vs **`nice`** (gets a couple of chances, then expires quietly). Inferred by wait.; I correct when needed. |
| `when` | See the time model (4.2). Optional. |
| `state` | `open` · `waiting` · `done` · `dropped`. "Waiting" includes blocked and waiting on someone. |
| `waiting_on` | Free text and/or a person ("Priya to confirm date"). |
| `next_check_at` | **The engine.** When wait. should bring this back to me. Every open item has one. |
| `recurrence` | For bills, subscriptions, workouts, and routines. |
| `people` | Links to people (friend, boyfriend, landlord…). |
| `amount` / `direction` | For money: "I owe" vs "owed to me". Amount optional. |
| `source` | The raw capture (voice transcript, text, image) it came from. Always kept. |
| `history` | Every state change, snooze, reschedule, cancel. Used for the done list and, later, pattern learning. |

### 4.2 Time model: fuzzy by design

Plans are often vague. Time has a **precision level**, and conflicts and availability respect it.

| Precision | Example |
|---|---|
| Exact | "Doctor Tue 11:00–11:30" |
| Part of day | "Saturday morning / afternoon / evening / night" |
| Day only | "Hanging out Saturday" (no time given) |
| Range of days | "A Sunday in January, TBD" |
| None | "Sometime soon" |

- **Conflicts are soft by default.** Brunch at 11 and a doctor's appointment at 11 can coexist. wait. shows a ⚠️ indicator and doesn't force a choice.
- **Conflicts with 🔒 locked plans are hard warnings.** wait. still saves the new item, but it tells me right away and asks one question: *"That's during your Mexico trip (Dec 20–27), you'll be away. Keep anyway · Move it · Drop it"*. This is the one case where wait. interrupts at capture time.
- **Multi-day locked plans (trips) cover the whole span.** Anything local during a trip conflicts, even without a specific time.
- **Fuzzy overlaps are flagged softly** ("You have something Saturday afternoon, time TBD").
- There are **no fixed work hours**. Plans can land anywhere, including weekday mornings.

### 4.3 People

A lightweight record per person: name, nicknames, relationship, and freeform notes. Used to resolve "my bf", "Priya", or "the landlord" in captures, and later for pattern insights.

## 5. Key experiences

### 5.1 Capture (voice · text · image)

- **Voice:** ramble in English, Spanish, or both. Transcription must handle code-switching well, aiming for the quality of ChatGPT's voice input.
- **Text:** a quick box. Paste a text message, type a brain dump.
- **Image:** a flyer, a screenshot of a text conversation, an appointment card. wait. reads it and proposes items.
- **Entry points (by phase):** in-app capture button → iOS Shortcut (Action Button / Back Tap / Siri / share sheet) → native share extension and widgets later.

**Extraction behavior:**
- One capture can produce several items (the landlord + photoshoot example).
- Clear, complete items are **saved automatically with undo**.
- Ambiguous items are saved as fuzzy, plus *one* lightweight follow-up when it matters ("Brunch Wed: what time?"), never an interrogation.
- References to existing items or people are linked ("Priya confirmed the photoshoot" updates the existing item, no duplicate).

### 5.2 Notifications: the main interface

Answered **directly from the notification** via long-press / expand action buttons. The app is not opened.

| Notification | Example | Actions |
|---|---|---|
| Check-in | "Call landlord about the house: did it happen?" | Done · Not today · Tomorrow · Drop it |
| Plan reminder | "Brunch w/ Maya, 11am · ⚠️ overlaps doctor" | Going · Cancelled · Snooze |
| Locked heads-up | "🔒 Concert Sat 8pm. Tickets? Ride?" (earlier lead time, e.g. day before + day of) | Ready · Remind me later |
| Money | "You still owe Priya $40" | Paid · Later |
| Recurring | "Gym today?" / "Rent due Fri. Paid?" | Yes · No · Skip |
| Subscription audit (every few months) | "Still paying for [service], or nah?" | Keep · Cancelled |
| Loop follow-up | "Still waiting on Priya for the photoshoot date?" | Got it · Still waiting · Drop |

Plus:
- **Morning brief** at **8:00 am** (one notification): today's plans, fuzzy plans, musts due.
- **End-of-day sweep** at **8:00 pm** (one notification): "7 done today ✨ · 2 left: rent (carrying over), closet (drop it?)". Close the day in one or two taps.

**Notification rules:**
- Content first, personality second. The info must be readable on the lock screen without opening.
- Every notification is actionable with one gesture.
- `must` items escalate gently, then cap. `nice` items follow **spaced resurfacing** (§5.5): weeks apart, never daily, then dropped.
- "Tomorrow" pushed repeatedly triggers a different question: "Keep, reschedule, or drop?"
- Batch where possible. No notification for something that can wait for the next brief.
- Quiet hours. I rarely use Focus modes, so wait. needs its own. Default **10:00 pm – 7:30 am** (assumption, adjustable).
- All times are editable in settings later; the defaults above are the v1 starting point.

### 5.3 The app (secondary surface)

One agenda screen, no navigation maze:
- **Today**, including fuzzy "sometime today" items
- **Next 7 days** (chronological, agenda style, not a month grid)
- **Open loops & money** (waiting on / owed)
- A **capture** button always within reach

### 5.4 Availability questions

"Am I free on the 12th?" · "What am I doing next Saturday?" · "Free Friday after 6?" · "When am I free next week?"

- Answered from wait.'s own items (including fuzzy and tentative plans), plus any imported phone calendars.
- Answers distinguish: 🔒 locked · confirmed · tentative · all-day · time unknown.
- A locked plan gives a clear no: *"Nope, you're in Mexico that week."*
- Example: *"Saturday: hanging out with [bf], time TBD. Morning's probably open."*

### 5.5 Leftovers & decay

- Unfinished `must` → carried to tomorrow, shown in the sweep.
- Unfinished `nice` → **spaced resurfacing**, like a flashcard deck:
  - It comes back at growing intervals, roughly **1 week → 2 weeks**, never daily.
  - Each "Not now" pushes it to the next, longer interval.
  - After **2 reminders**, one last question: *"Still want to [buy clothes]? Keep · Drop"*. No answer = dropped, quietly.
  - "Keep" restarts it at a longer interval.
  - Items with a natural timeframe ("this weekend", "before the trip") use that instead of fixed intervals.
  - **Learns over time:** if I keep pushing a type of item, its intervals widen; if I act on the first reminder, they stay short. Starts as simple rules, tuned from logged history.
- Coming back after days away → a "welcome back" triage of what's still live, not a backlog.

### 5.6 Done list (the reward that already fits)

- Every "done" is logged with a timestamp.
- The end-of-day sweep and a satisfying completion haptic make progress visible.
- **No streaks.** Any future reward system uses counts that never reset ("gym 3× this week"). Habits follow this: progress is by the week on any days, strength only dips a little after a slow week, and nothing ever goes back to 0.

## 6. Brand & tone

- **Name:** `wait.`, lowercase, with the period. Captures the "wait, did I…?" moment.
- **Personality:** conversational, concise, friendly, a little witty, never judgmental. Wit only in low-stakes moments (empty states, confirmations), never in conflicts, deadlines, or repeat snoozes.
- **Palette:**

| Role | Light | Dark |
|---|---|---|
| Background | Soft white `#FAF5F6` | Dark plum `#30252A` |
| Primary text | Dark plum `#30252A` (13.7:1) | Soft white |
| Accent / actions | Burgundy `#693747` (8.7:1 on soft white) | Dusty pink `#E9CED5` (10:1 on plum) |
| Brand surface | Dusty pink `#E9CED5` | – |
| Secondary accent | Muted rose `#B58B99`: **decorative only** in light mode (2.7:1 fails) | OK for secondary text (5:1) |

  - Burgundy on plum is 1.6:1, so it can't be the dark-mode accent.
  - Pink surfaces on soft white need a border or spacing to separate.
  - Semantic colors (conflict / done / attention) are still to be defined, and state is never conveyed by color alone.
- **Icon:** dusty pink background, bold rounded burgundy "wait." wordmark. Dark variant: plum background with a pink wordmark. Plus a tinted variant.
- **Type:** SF Pro / SF Rounded for UI (Dynamic Type support), a custom rounded face for the wordmark only.

## 7. Scope

### MVP (v1)

1. Capture: voice, text, **image** → extracted items with the raw source kept
2. Unified items with fuzzy time, must/nice, states, recurrence
3. Actionable notifications: check-ins, morning brief, end-of-day sweep
4. Agenda screen (today / 7 days / loops & money)
5. Availability questions in natural language
6. Conflict indicators: soft ⚠️ by default, hard warning for 🔒 locked plans
7. IOUs, recurring bills and subscriptions (optional amounts), yes/no workouts
8. Done list
9. Spend caps on all paid APIs

### Later

- Home screen and lock screen widgets (incl. interactive)
- Native share extension, Siri / App Intents
- Optional "add to Google Calendar" per plan (export only, never import)
- **Pattern insights** ("you've rescheduled the dentist 3 times", "Priya usually confirms last minute"). Computed deterministically from item history; the LLM only phrases them. History is logged from day one so this is possible later.
- Rewards beyond the done list
- Optional personal-profile import (e.g. a ChatGPT-written summary)
- Embeddings / semantic memory (only if structured records stop being enough)

### Non-goals

- Bank or card connections, budgeting, spending analytics
- Workout logging beyond yes/no
- Journaling, habit streaks, smart home
- Work calendar (separate Google account, explicitly excluded)
- Multi-user / App Store release (TestFlight for a friend is a maybe, later)
- Android

## 8. Constraints

- **Platform:** iPhone only. I have a Mac.
- **Budget:** target about $0–5/month in usage. Hard ceiling $20/month. The Apple Developer Program ($99/yr) is accepted once I use wait. daily; develop on a free account until then.
- **Cost safety:** provider-side spend limits plus wait.'s own daily usage cap.
- **Privacy:** wait. owns all data, independent of AI provider. I can view, edit, export, and delete anything.
- **AI sharing rules:**
  - **Default: everything can be sent to AI** for processing.
  - **Opt-out per capture:** saying or tapping "don't send to AI" / 🔒 Private keeps that capture on the phone. It's processed on-device (Apple's on-device speech and, where available, on-device AI) or saved as-is for me to fill in.
  - **Sensitive-content warning:** before sending, wait. checks **on the phone** for things like medical, legal, or ID documents and asks: *"This looks like medical info. Send to AI? · Keep private"*. The check must happen on-device; otherwise the data has already left.
  - Voice note: private mode must be chosen *before* recording, because cloud transcription already sends the audio.
- **Language:** English, Spanish, and mixed, both in and out.

## 9. Technical direction (preliminary, not decided)

| Area | Current thinking |
|---|---|
| Client | **Native Swift / SwiftUI** (decided). Notifications, widgets, share extension, Siri/App Intents, speech, and calendar access are all native iOS features; React Native would still need Swift for most of them. Local storage via SwiftData or SQLite. |
| Backend | **Cloudflare Workers (TypeScript)** (decided). Hides API keys, calls AI providers, runs the check-in scheduler via Cron Triggers, sends push via APNs. |
| Data | **Cloudflare D1** (SQLite) as source of truth, **R2** for captured images and audio, and a local copy on the phone for instant, offline reads. |
| Calendar | **wait. owns personal plans. No importing** from any calendar. Optional per-plan "add to Google Calendar" export later. |
| Transcription | Hosted Whisper-class / OpenAI speech-to-text, to be tested on my real Spanglish recordings. Free-tier alternatives compared. |
| LLM | Small, cheap model for extraction and Q&A, with structured outputs and a thin provider abstraction. Also does vision for images. Estimated under $1–2/month at my volume. Chosen by testing on my own examples. |
| Notifications | Local notifications (free account) first; server push via APNs once on the paid account. |

## 10. Risks & first experiments ("spikes")

1. **Notification action buttons work reliably when the app is closed.** The whole product depends on this. Prototype first, in both React Native and Swift if needed.
2. **Spanglish transcription quality.** Test 2–3 options on 10–20 real recordings.
3. **Extraction quality.** Build a small test set from real brain dumps, texts, and flyers, and score models on it.
4. **Notification fatigue.** Dogfood the cadence for a week before adding more types.

## 11. Open questions

- [ ] Semantic colors for conflict / done / attention (during design)
- [ ] Exact starting intervals for spaced resurfacing (tune while dogfooding)
- [ ] Confirm quiet hours default

## 12. Decision log

| Date | Decision |
|---|---|
| 2026-12-05 | Name **wait.**, palette and tone as in §6. |
| 2026-12-05 | North star: **"Did it happen?"** |
| 2026-12-05 | Unified Item model. Tasks, plans, loops, money, bills, and workouts are one concept. |
| 2026-12-05 | Notifications are the primary interface; actions are handled from the notification without opening the app. |
| 2026-12-05 | Time is fuzzy by design; conflicts are soft warnings, never blocking. |
| 2026-12-05 | Exception: **🔒 locked (can't-miss) plans.** Conflicts with them are hard warnings with a Keep / Move / Drop choice. Plans have firmness tentative / flexible / locked. |
| 2026-12-05 | **wait. owns personal plans.** Google Calendar is optional export only; the work calendar is excluded. |
| 2026-12-05 | Capture includes images (flyers, screenshots). |
| 2026-12-05 | No streaks. Done list now; any reward system later uses counts that never reset. |
| 2026-12-05 | Money = IOUs and recurring bills, amounts optional, no bank connections. Workouts = yes/no. |
| 2026-12-05 | iPhone only. Free Apple account during development, $99/yr once used daily. |
| 2026-12-05 | Backend on **Cloudflare** (Workers + D1 + R2 + Cron Triggers). |
| 2026-12-05 | Client in **native Swift / SwiftUI**. |
| 2026-12-05 | Morning brief 8:00 am, end-of-day sweep 8:00 pm; editable later. |
| 2026-12-05 | `nice` items use spaced resurfacing (weeks apart, 2 reminders + final keep/drop), learning over time. |
| 2026-12-05 | Everything may go to AI by default; per-capture private mode; on-device warning for sensitive content. |
| 2026-12-05 | No calendar imports in v1 (or planned). Google Calendar export only, later. |
| 2026-12-05 | **M1 spike passed:** notification actions work from the lock screen and with the app closed. Notification-first design confirmed. |
| 2026-12-05 | Leftover rules v1: musts carry forward with a "Still on?" after 3 days; missed nice-to-haves become undated and resurface at 1 wk → 2 wk → final Keep/Drop at 12:30 (no answer = dropped after 2 days); waiting-on every 3 days; money weekly. "Learning" intervals deferred. |
| 2026-12-05 | Rewards v1: rolling "done in the last 7 days" count (never resets to zero), shown in the agenda and sweep. |
| 2026-12-05 | wait. guesses (importance, kind, time), I correct. Pattern learning later, built on logged history. |
| 2026-12-05 | Sync v1: the phone owns the data; the Worker + D1 is a backup and sync server. Items travel as JSON with a server revision cursor; the newest edit wins (by updatedAt); deletes are soft. Auth is one secret token. Spend guard moves to M4. |
| 2026-12-05 | Timed to-dos ("dishes in an hour") ping right at their time with ✓ Done · ⏰ 15 min · Tomorrow, even in quiet hours, because I picked the time. Plans keep the heads-up before + "Did it happen?" after. Times like "in 20 min", "at 3", "a las 8 de la noche", "mañana" are read on the phone as I type. |
| 2026-12-05 | AI capture v1: the phone sends the text to my Worker, which asks Claude (claude-opus-5-5, low effort, structured JSON) for items; saved right away with Undo. Spend cap $0.50/day in D1. "Don't send to AI" and an on-device sensitive-text nudge. Times come back as local date + time strings; the phone builds the dates. |
| 2026-12-05 | Capture can change things too: the phone also sends up to 80 open items (short refs like i3, titles and times, never notes; items captured with "Don't send to AI" are never sent). Claude returns create / update / complete / drop actions plus a one-line summary; unknown refs are ignored; when it can't tell which item I mean it asks instead of guessing. Saved right away; Undo restores the exact earlier versions. |
| 2026-12-05 | Voice v1: the app records a small .m4a (mono AAC, 16 kHz, max 3 min) and the Worker writes it down with Workers AI: Deepgram Nova-3 in "multi" mode (English/Spanish code-switching) by default, Whisper large v3 turbo as fallback; no extra key, about half a cent a minute. The text then goes through the same capture as typing, sent right away unless it looks private. Recordings are deleted after upload, never stored on the server. Voice is off for "Don't send to AI" captures. Apple's on-device recognizer was skipped: it takes one language at a time, which is bad for Spanglish. |
| 2026-12-05 | Voice: Whisper by default instead of Nova-3. On my phone, Nova-3's "multi" mode kept the English and dropped the Spanish. Whisper gets a Spanglish prompt (it copies the prompt's style, so it keeps both languages instead of picking one). Settings → Voice switches engines for comparing. |
| 2026-12-05 | Images v1: up to 3 images per capture (Photos picker or camera), shrunk on the phone to ≤1568 px JPEG (also strips location metadata), sent with the text to the same Claude call; not stored anywhere, so no R2 for now. Off for "Don't send to AI". The Share-menu extension comes separately: it needs an App Group, and if the free account can't sign one it would break the whole build. |
| 2026-12-05 | Item details: `location` and `people` (names) become real fields (migration v5), filled by capture and editable; contact details stay in the note, one labeled line each, and the editor turns phones, emails, links and the place into tap targets. People are plain names for now; linking them to iPhone Contacts and a per-person page come later. |
| 2026-12-05 | Ask wait. v1 lives in the same box as capture (one place for everything, typed or spoken). The capture call also returns `answer` + `answerRefs`; the app shows the answer with the referenced items as they are now, so I can check it against my real list. Changed from "AI parses, code computes": Claude already sees my list for updates, and matching by meaning ("doc appt" → "Dr. Patel checkup") needs it. Code-computed free/busy can come back if answers turn out unreliable (eval has question cases). |
| 2026-12-05 | Capture becomes a chat: bubbles instead of a form, item cards with date tiles and tags (New / Moved / Done), Undo per reply, a message bar (🔒 private, 📷, 🎤 that becomes ➤ when there's text). The chat lives in memory while the app runs (fresh after 2 quiet hours) and the last 4 turns go to the backend as `history`, so follow-ups and answers to wait.'s questions work. Home's bar moved out of the list to a pinned bottom bar, and the sheet gets its start mode via `sheet(item:)`, fixing mic/photo taps that opened the typing view. |
| 2026-12-05 | Lists replace the To-dos tab (tabs: Home · Calendar · Lists; the Brain tab idea is dropped, learning happens in the backend). Lists and entries are their own tables (migration v6), synced through a generic `record` table on the Worker (kind + id + JSON, newest edit wins). The capture call also gets my lists with open entries (refs l1/e1, names, stores; never notes or checked-off things) and returns `listActions` (add / check / remove, or add to a new list); unknown refs are dropped and a "new" list with a name I already have is reused. Plans with a time stay plans, not list entries. Lists are just mine (no sharing) for now. |
| 2026-12-05 | Everything with a time goes on the schedule. The phone, not Claude, picks free times (code is reliable at free/busy): Slotting looks at plans and timed to-dos, plans for a part of the day, and locked trips; to-dos land on the first free quarter hour in their day or part of day (9:00-21:30 when unsaid), sized by Claude's `minutes` estimate (default 30). It runs on new to-dos and ones a message moved, plus a "Find times" button on Home for the old ones; both undoable. Plans keep their vagueness. Undated maybes are the Someday pile. Waking hours are fixed for now; memory (step 4) can learn them. |
| 2026-12-05 | Lists meet plans. Place suggestions come from Claude (matching "brunch with Maya" to "Sunday in Brooklyn: brunch, Maya recommended" needs meaning), so place-list entry notes are now sent too (other lists still send no notes); the reply returns `suggestions` (plan action index + entry ref + reason) and the app shows them with "Go here", never setting the place itself. Errands, packing and "How was it?" are matched on the phone by whole words (store names, list names, trip words, place names), so they cost nothing and work offline. Packing nudge: 7 PM the evening before. "Loved it" makes a Favorites places list the first time. |
| 2026-12-05 | Memory v1: short facts about me (routine, people, likes, other) in a `memory` table (migration v7), synced as `record` kind "memory". Up to 80, newest first, go to Claude with each message ("What you know about them"); Claude returns `remember` (new lasting facts, written about me) and `forget` (refs), applied with the rest of the capture and undoable. Health, money, religion, politics, sexuality and immigration are never remembered unless I ask. Learning can be turned off (forgetting still works). My day's hours: set in Settings, else learned from when I checked things off in the last 45 days (10th-90th percentile, ±30 min, needs 10+), else 9 AM-9:30 PM; Slotting uses them for to-dos without a part of day. |
| 2026-12-05 | Calendar views: Month, Week, 3 Day and Agenda in a segmented picker, the last one used remembered. Layout is pure logic (CalendarLayout: timed blocks in minutes, overlap columns per cluster, all-day strip for day / part-of-day / range things; plans default to 1 h, to-dos 30 min, blocks at least 20 min tall). Tapping an empty spot opens the editor as a plan at that half hour (`.newAt`). The Calendar stays a side tab; Home is still the main screen. |
| 2026-12-05 | Minimum iOS raised from 17 to 18: the calendar timeline needs to read and set the exact scroll position (`ScrollPosition`, `onScrollGeometryChange`) so pinching zooms around the fingers. During a pinch both scrolls are frozen and the days stay put. |
| 2026-12-05 | Home polish: the top of Home is pure logic (Today: greeting, summary, progress, timeline, up next, countdown). Progress counts what's done today against everything on today (done + still open), hidden on an empty day. "Up next" only shows timed things in the next 12 hours, so it never nags about tomorrow. A thing counts as over at its end, else 1 h (plans) / 30 min (to-dos) after it starts, else at its part of day's end; over things fade and lose their errand lines. |
| 2026-12-05 | Color themes: Rose (the original look), Sage, Blue and Paper, each with a higher-contrast version, picked in Settings → Look and remembered on the phone. "More contrast" or iOS's Increase Contrast uses the high palette. Each theme is designed for light mode; dark mode is made from it (its text color becomes the background, cards are lifted 8% toward white, the soft accent becomes the accent). Theme tokens read an @Observable setting, so views redraw as soon as it changes. |
| 2026-12-05 | Look: Light / Dark / Like my phone, Light by default (the made-up dark versions felt all one color). More contrast in light mode also lifts the soft colors toward white (background 60%, cards/banners 55%, chips 70%) so the deep accent and dark text stand out. |
| 2026-12-06 | Appearance replaces the first theme picker: Rose & Matcha (default), Olive & Honey, Blueberry Milk, Paper & Clay, each with three signature colors, × Regular / High contrast. Light only (the Light/Dark choice is gone; the app and status bar are always light). Semantic tokens + fixed status colors; the complementary color is used only for calm highlights so it never reads as done, urgent or a conflict. Swipe Done is the success color, Drop the error color, Must/Can't miss the urgent color, Maybe a dashed tentative pill. Palette adjustments for contrast are listed in ios/README.md → Appearance. |
| 2026-12-06 | Dark mode is back for every theme: Appearance → Light / Dark / Auto (Auto follows the phone, the default). Each theme's dark version is derived from its own colors (deepened text color as the page, soft color as the primary, deep color for to-do tints, complementary as a dim highlight with light text), checked to the same AA / AAA targets as light. Status colors have dark-mode versions. |
| 2026-12-06 | Patterns are pure logic over ItemEvents (Logic/Patterns.swift), shown one at a time on Home, decisions before good news. A move counts only when I made it: "rescheduled" events except wait.'s own ("auto", "picked a time", "undo"); editing an item's day or time now logs "rescheduled" instead of "edited". Good news only appears when it's actually good (best weekday needs 12+ done in 4 weeks and a clear lead; a week only when it's up and 5+). Dismissals are stored by an id that changes with the situation (moved again, new week). |
| 2026-12-06 | Siri via App Intents in the app target (no extension, no App Group needed): "Add to wait." (renamed from "Tell wait.", which Siri routes to Messages) runs the normal capture in the background and speaks the summary / answer / question, and adds the exchange to the chat so Undo is one tap away; private-looking text or a failed call falls back to a local quick add (QuickGuess, like the editor) so the thought is never lost. "Talk to wait." opens the app into voice capture through AppRouter. |
| 2026-12-06 | Siri / Shortcuts / Action Button capture removed. Siri kept routing the phrases to Reminders and Messages, and "wait" is too common a word for it to recognize as an app name, so it didn't work for me. Capture stays in the app (type, talk, photo). |
| 2026-12-06 | "Get your shit together" (Logic/PickThree.swift) is deterministic and on-device: no AI cost, instant, works offline. Candidates: my own open to-dos and money, today / overdue / undated (not plans, not waiting-on, not later). Score: overdue 40+, due today 30, has-to-happen 50, money 10, quick win 8 (30 on low energy), waiting 2+ weeks up to 12. Length is guessed from words (messages/payments ~10 min, chores/errands ~60, else ~30) until items store a real estimate. Time defaults to until my next plan minus 15 min, capped at 3 h; the picks fill that time without overrunning it. Asking about energy is optional on purpose: when I'm overwhelmed, a form is the last thing I need. |
| 2026-12-06 | Heads up (Logic/RealityCheck.swift) runs on the phone after a capture is applied and live in the editor; deterministic so it can't invent conflicts, and free. Overlap needs at least one plan (two flexible to-dos overlapping is fine); plans with no end last 1 h, to-dos 30 min (same as Today). "Packed" = 6+ things that day or 75%+ of my waking hours (Rhythm) booked with timed things. Moves reuse Patterns' count (my moves only). Order: overlap, trip, moves, packed; at most 2. Shown in the chat reply and editor only, never as a notification. |
| 2026-12-06 | Moving something again is always allowed. From my third move of the same thing (swipe or editor; not the chat, which already says it in Heads up), wait. asks once per move: Move it / Drop it / Leave it. "Ask before I move something again" (Settings → Nudges, on by default) controls it. |
| 2026-12-06 | Habits (Logic/Habits.swift) are not items: a goal of N times a week on any days. Strength is a weekly moving average of (days done ÷ goal, capped at 1): a week moves it 25% of the way up toward how it went, or 10% down; the week in progress and the week I started only ever help. Stages at 0.15 / 0.4 / 0.65 / 0.85 (⭐ takes about 7 good weeks, a missed week from 🌳 stays 🌳). "Weeks on track" looks at the last 8 weeks and is hidden while it's 0. One check-in per habit and day (id = habit + day), undo = soft delete, synced as `habit` / `habitCheck` records. Managed in a Habits tab (with my wins); logged from Home (first 5); no notifications. |
| 2026-12-07 | Habits from the chat: the capture request carries `habits` (ref h1…, name, goal, days done in the last 14 days) and the reply can carry `habitChecks` (check / uncheck, habit ref, local date). The backend keeps only real refs and real dates from 60 days ago to today; the phone checks again and skips days already in that state, so Undo restores exactly what was there. The chat can't create habits. |
| 2026-12-07 | Test mode is a second SQLite file, not a flag on rows: nothing test-only can leak into real data, sync, or notifications. Sync and notification re-planning are skipped while it's on (real reminders already scheduled stay); the chat is cleared on every switch. Erasing real data soft-deletes (deletedAt + needsSync) so the backup doesn't restore it on the next pull; erasing test data hard-deletes. |
| 2026-12-07 | Repeats (Logic/Repeats.swift) spawn, they don't project into the database: an item carries a `repeatRule` (JSON: every, unit, weekdays, monthDay, until) and a `seriesId`; only the next one exists. Done or dropped makes the next one, on a day after both its own day and today (once per series); reopening removes later open ones. Missed nice ones catch up in maintenance; musts stay overdue. The calendar draws read-only copies (id "item~time") a year ahead. The chat sends and receives `repeats` (unit "" = none); drop with unit "" ends the series. |
| 2026-12-07 | Location comes in levels the user picks (Settings → Location): Off, Search places (MapKit search; "While using" only to sort by nearby, asked on the first search), My places (next: region monitoring of tagged places only, "Always", nothing logged about where I go). A picked place is stored as `place` JSON (name, address, lat/lon) on items and list entries next to the plain `location` text; typing over it, or the chat moving the item elsewhere, drops it. Coordinates never go to the AI. |
| 2026-12-07 | My places use CLLocationManager region monitoring (120 m circles, max 20, started from AppDelegate so background relaunches get the events), only at the My places level with "Always". On arrival, nudges are scheduled as local notifications (habit ask after 20 min, store list after 3 min, ids `visit.<place>.<kind>`, outside the planner's `wait.` prefix) and removed on exit, so passing by never notifies. Auto-log decides on exit (stayed ≥ 20 min, not yet logged) and posts "logged" with Undo. Only the current arrival time is stored. Tagged places live in UserDefaults, not the DB: never synced. |
| 2026-12-07 | The evening debrief reuses /v1/capture with `mode: "debrief"` (up to 12,000 characters, 5-minute recordings): the prompt treats it as a talk-through, not requests (complete what they did, move only what they say, never drop unasked, learn likes and routines with the same privacy rules, no question). It isn't added to the chat history and nothing of the transcript is stored; only the resulting changes and memories (with Undo). Offered 6 PM–3 AM until done or "Not tonight" (UserDefaults `debriefDay`). |
| 2026-12-07 | Taste comes from what's already there, not a separate profile: likes memories, place kinds (MapKit `pointOfInterestCategory` in plain words, stored in the `place` JSON; nil = not looked up, "" = Maps doesn't say) and `listEntry.lovedAt` (v12; loved implies done/been). Places lists send been places too (up to 30 per list, loved first) with `type`/`been`/`loved`. New list action `love`. Suggestions: up to 3 per plan, fit time of day first, then tastes and who it's with; reasons never invent facts about a place. |
| 2026-12-07 | Nearby discovery uses MKLocalSearch on the phone (free, no ratings). The capture output has `discover: { query, action, reason }`: the AI only writes the search words from what was asked plus tastes, time of day and who it's with; the phone searches a ~12 km region around a fresh location fix, drops places already on any list (same name or same spot) and shows up to 6 nearest. Ratings are a Reviews button that opens Google Maps; Google Places (API key on the backend) is deferred. |
| 2026-12-07 | Patterns learn only from the schedule (option 1 of 2): `Routines` reads done items and past plans from the last 120 days (repeating ones excluded) for then-usually pairs (same day, within 5 hours, 3+ times and 60%+ of the first), regulars (3+ times, steady 1/2/4-week gaps) and usual days (3+ times, 75%+ same weekday). Activities come from title words (English/Spanish) or the place kind. Shown as `learned` insights; kept ones become routine memories the chat uses. No visit history is stored. |
| 2026-12-07 | Deadlines are a field, not a kind: `item.dueAt` (with `area` and `sessionFor`, migration v13). An undated item with a due date goes to "Due soon" (today once it is due today); Slotting never slots it. Work sessions are ordinary exact-time musts titled "Work on: …", linked by `sessionFor`, booked by `Deadlines.sessions` (days before the due day, every other day when there is room, at most 4, at most 2 weeks out). Closing, dropping or deleting the deadline drops its open sessions. The chat returns `dueDate`/`dueTime`/`area`/`sessions` (minutes = session length); no due time means 11:59 PM. Areas are personal (nil), school, work: a filter on Home, not a mode. Future deadlines are not resurfaced; they get an evening-before and morning-of reminder. |
| 2026-12-08 | Stores belong to lists (`itemList.stores`, JSON names, migration v14, synced with the list), not to entries: no "usually from", no restricting an item to one store. A tagged place matches a list store by simplified name (equal or prefix, against my name for it, its store name or the Maps name) and brings up every open entry on that list. Old entries with a store still match their store. My places are never added automatically; a list store that isn't tagged shows "Add to My places". |
| 2026-12-08 | No modes. Areas (General, School, Work) are opt-in (UserDefaults `areasOn`, off by default) and only hide or show UI; data is tagged either way. A Profile ("You") page holds the personal settings. Classes come from the chat or screenshots as repeating locked plans; deadlines are titled "Class: thing" so `Effort` can group them by class. A class is "running long" with 2+ rough deadlines (late, or sessions moved 2+ times) that are at least half of its last 120 days; the offer saves a memory, and memories with the class name and a hard word give it +1 session (chat) and a 2-days-before nudge (phone). |
| 2026-12-17 | Find times is gone from Home (no "N to-dos don't have a time yet" card, no Pick a few or You decide). It only reshuffled things already on my list and made me wonder what moved. A to-do with a day or part of day stays that way; for an exact time I set it or ask the chat. New to-dos from the chat still get a free time picked when they need one. |
| 2026-12-26 | Stages are the whole system on a staged list (55.6): no check circles and nothing crossed out. Each stage has a look (`shows`: show, fold or hide), an optional emoji and color ("RRGGBB"), and a name, emoji or both, never neither. `finished` stays, kept equal to look ≠ show so older builds still fold what's done, and saving stages moves things' done-ness to match. Show stages are sections, each Fold stage folds at the bottom, Hide stages only show through search or the "N hidden" line. On recipes and places a "+1" (55.8) counts times done (`timesDone`, `lastDoneAt`, migration v33) and leaves the stage alone, except the first time from the first stage. Ready sets gain emoji, Recipes and Places. |
| 2026-12-26 | Nothing sits between Add and a list's things (66). Rows / Grid is one icon in the search bar, on every list but a diary without pictures; the sliders next to it open View & filter: Show as, Sort (Usual, Top rated, Most votes, Most made/been, Newest, as the list allows), Only show (pick-one and yes/no fields, tags) and what grid cards show (Picture, Preview, Details, remembered per list on this phone as `listCardHide.<id>`). While something is on, the sliders fill in with a count and a thin row of chips sits under search, ✕ to take each off. Grid cards show the picture on top when there is one, else a big card with the name and a peek (a recipe's first 3 steps, else its ingredients, else the note). Staged lists get the grid too, with the stage in each card's corner. |

# wait. — Roadmap (v0)

**Companion to:** [`PRD.md`](./PRD.md) · Last updated 2026-12-05

**Ordering principle:** get the **"did it happen?" loop onto my phone as early as possible**, then make capture effortless, then add the rest. Each milestone ends with something I actually use, so I find out early what works.

Development happens on a **free Apple account** (app reinstalled from Xcode every 7 days). Move to the **$99/yr program** at Milestone 6, once I'm using it daily.

---

## M0 · Setup — ✅ app on my iPhone, Worker deployed
- Xcode project (SwiftUI), repo structure (`ios/`, `backend/`, `docs/`)
- Cloudflare account, empty Worker deployed
- Design tokens for the palette (light + dark)

**Done when:** a blank "wait." app runs on my iPhone.

## M1 · Spike: notification buttons — ✅ passed 2026-12-05

**Result:** all scenarios passed on a real iPhone, including actions from the lock screen and with the app fully closed. The notification-first design is confirmed.

- A local notification with **Done · Tomorrow · Drop** buttons
- Tapping a button **while the app is closed** updates stored data
- A notification with a text-reply action
- Check behavior on the lock screen, in banners, and in Notification Center

**Done when:** I can mark something done from the lock screen without the app opening, reliably, 10 times in a row.
**If it fails:** rethink the interaction before building anything else.

## M2 · Items + the daily loop (on-device only, no AI yet)

Built in three slices, each installed on the phone before the next:
- **Slice 1 — items + agenda** · ✅ running on my iPhone: item model, SQLite (GRDB), agenda screen, quick add with guessed chips, swipe actions
- **Slice 2 — the daily loop** · ✅ running on my iPhone: 8 am brief, 8 pm sweep, 1-hour heads-up + "did it happen?" for anything with an exact time, quiet hours 10 pm–7:30 am, answer from the notification
- **Slice 3 — leftovers + rewards** · 🟡 code ready: musts carry forward ("Still on?" after 3 days); missed nice-to-haves lose their date and come back in 1 week → 2 weeks → final Keep/Drop (unanswered = dropped); waiting-on every 3 days; money weekly; sweep buttons (Carry it all / Let the nice stuff go); rolling 7-day done count
- **Slice 4 — timed to-dos** · ✅ works on my phone: "in an hour", "in 20 min", "at 3", "tonight at 8", "a las 8 de la noche", "mañana" read as I type; a to-do with a time pings at that time (✓ Done · ⏰ 15 min · Tomorrow), even in quiet hours
- **Slice 5 — new look** · ✅ works on my phone: tabs (Home · Calendar · To-dos); Home = "Your day" with today's schedule + to-dos, upcoming plans on date tiles, "Waiting for an update" with pills; month calendar with dots; titles cleaned on save ("i gotta wash the dishes in an hour" → "Wash the dishes")

- Item model: kind, firmness (tentative / flexible / 🔒 locked), importance (must / nice), fuzzy time, state, `next_check_at`, history
- Quick add by typing (simple, structured)
- Agenda screen: Today · Next 7 days · Open loops & money
- Scheduler on the phone: check-ins, **8 am brief**, **8 pm sweep**, quiet hours
- Leftovers logic: musts carry forward; nice items use spaced resurfacing
- Done list + completion haptic

**Done when:** I use it for a week with manual entry, and the notifications feel helpful rather than annoying.

## M3 · Backend + sync ✅ passed 2026-12-05
- ✅ Worker + D1: items stored as JSON with a revision number (`backend/migrations/0001_init.sql`)
- ✅ Phone ↔ backend sync: the phone keeps the real copy (works offline), marks changes "needs sync", pushes them and pulls anything newer; the newest edit wins; deletes are soft so they sync
- ✅ Auth: one secret token (Worker secret `API_TOKEN`, Keychain on the phone)
- ✅ Settings screen (gear): cloud backup, export, notification lab
- ✅ Export all my data (JSON), from the app or `GET /v1/export`
- Spend guard moved to M4, where AI spending starts

**Done when:** I can delete and reinstall the app and my data comes back.

## M4 · AI capture 🟡 text + voice ✅ work on my phone (images next)
1. ✅ **Eval set first:** 20–30 real examples (brain dumps, pasted texts, Spanglish, flyers) with the expected items
2. ✅ **Text → items:** extraction with structured output; auto-save + undo; one follow-up question only when it matters; link to existing items and people
2b. ✅ **Change by talking:** "brunch moved to sunday so i'll get the cake saturday" updates, completes or drops what I already have (knock-on changes included); shows old → new; Undo puts it all back. Works on my phone
3. ✅ **Voice:** mic on Home → record → Workers AI (Whisper primed with Spanglish; Nova-3 dropped the Spanish, now opt-in in Settings) → the same capture as typing. Works on my phone, Spanglish included
4. ✅ **Images:** flyers and screenshots → items. 📷 on Home: photos/screenshots or the camera, up to 3, with an optional comment. Works on my phone. Next: wait. in the iPhone Share menu (needs an App Group; check whether my free account allows it)
4b. ✅ **Details like a calendar invite:** location (tap → Maps), people on each item (contacts linking later), and phone / email / links / price / codes in the note, tappable. Works on my phone
5. ✅ **Privacy:** private-capture mode + on-device sensitive-content warning
6. ✅ **Spend guard:** a daily AI budget enforced in the Worker, plus provider-side limits

**Done when:** a 30-second Spanglish ramble turns into the correct items most of the time, and wrong ones take one tap to fix.

## M5 · Ask wait.
- ✅ **Ask in the same box** ("am I free tonight?", "anything tomorrow?", "when's my next doc appt?"): one short answer plus the real items it's about (tap to open). Claude answers only from my list (the same context capture already sends), never invents. Works on my phone
- 🟡 **Chat UI:** the box is a chat now (my bubbles right, wait.'s left with item cards, message bar with 🔒 / 📷 / 🎤), remembers the last few turns so follow-ups work ("the work one"); Home's bar is pinned at the bottom and the mic/photo buttons open the right thing every time. Built; try it on my phone
- Conflict indicators: soft ⚠️, hard warnings for 🔒 locked plans (Keep · Move · Drop)
- Money: IOUs both directions, recurring bills/subscriptions, the "still paying for this?" audit
- Workouts: recurring yes/no

**Done when:** I stop opening anything else to check if I'm free.

## M5b · Lists, plans and memory (tabs: Home · Calendar · Lists · Habits)
1. 🟡 **Lists:** the Lists tab replaces To-dos (to-dos are still under Home's "N more to-dos" until step 2). Templates (Groceries, Restaurants to try, Packing, Trip, Gym, Gift ideas), shopping lists grouped by store, check off / clear, synced to the backup. The chat files things onto lists ("need milk and conditioner from Target", "want to try Blue Harbor someday" → Restaurants to try), checks them off ("got the eggs"), and makes a list when none fits; Undo covers it. Built; try it on my phone
2. 🟡 **Everything on the schedule:** to-dos with a day or "tonight" but no clock time get a real slot in my free time (around plans, on the quarter hour, sized by how long Claude thinks it takes), and the reply says "I picked a free time for Laundry". Must-dos with no date get a time in the next week; maybes stay in the Someday pile. Home: "N to-dos don't have a time yet → Find times" with Undo; "Upcoming" shows to-dos too. Built; try it on my phone
3. 🟡 **Lists meet plans:** a vague plan ("brunch with Maya Sunday") gets place suggestions from my lists with a "Go here" button; a plan or to-do at a store shows "🛒 While you're there: conditioner, eggs" on Home and in its notification; trips show my packing list and nudge me at 7 PM the evening before; after a plan at a to-try place, Home asks "How was it?" (Loved it → Favorites). Telling the chat "we went to X, loved it" does the same. Built; try it on my phone
4. 🟡 **Memory:** the chat remembers lasting facts I tell it ("Maya is my sister", "I work 9-5", "hate mornings") and forgets ones that changed; they go back to Claude as context and sync like lists. My day's hours are learned from when I check things off (or set by me) and used when wait. picks times. Settings → "What wait. knows about you": read, fix, delete, add, turn learning off, forget everything. Built; try it on my phone
5. 🟡 **Calendar views:** Month · Week · 3 Day · Agenda (remembered). Week and 3 Day are hour timelines that flow sideways day by day (snapping to day edges, about a year each way), with the date row pinned on top; pinch to fit the whole 24 hours on screen or spread them out (remembered), or tap the corner button; all-day strip, blocks side by side when they overlap, a red now-line, tap an empty half hour to add a plan there. Month swipes between months; Agenda lists the next 4 months by day. Built; try it on my phone
6. 🟡 **Home polish:** a greeting by time of day with "2 plans and 3 things to do", a ring showing "3 of 5 done" today, an "Up next" card with a countdown ("in 25 min") for the next timed thing in 12 hours, and Today as a timeline: a red now-line between what's over (faded) and what's coming. Built; try it on my phone
7. 🟡 **Patterns:** wait. notices things from my history, one gentle card at a time on Home: something I've moved 3+ times in 60 days (only my own moves, from the chat, the editor, swipes or notifications; not wait.'s automatic ones) with Pick a time / Let it go / Not now; my best weekday once there's enough to tell; a week that's up from the last. "Not now" hides it until it changes. Built; try it on my phone
8. ✅ **Get your shit together:** "Too much? Pick 3 for me" on Home (when there are 3+ things I could do now) opens a sheet that says why I'm there ("Your whole list can wait. I picked 3 things that fit your time.") and shows one thing at a time: a big "Right now · 1 of 3" card with why it was picked, "I did it" and "Skip this one"; the other two under "Then", finished ones under "Done" (tap to undo), step dots, and a clear finish ("You did it." → Pick 3 more / I'm good). Candidates: my open to-dos that are overdue, for today (even if wait. slotted them later today), undated, or in the next week ("Coming up", only when there is room). Picks fit the time until my next plan (minus 15 min to get ready), most important first but starting with a quick win. Time and energy are tucked under "Not right? Change time or energy". Runs on the phone, no AI. Works on my phone
9. 🟡 **Heads up (reality checks):** when I add or move something, the chat reply (and the editor, live under When, before saving) adds at most 2 calm lines: it overlaps another plan ("“Coffee” overlaps “Dentist” (3:00–4:00 PM)"), it's during a trip, I've moved it 3+ times, or the day is packed (6+ things, or 75%+ of my waking hours booked). Facts only, never a block; no notifications; on the phone, no AI. When I move something myself (Tomorrow swipe, editor) that I've already moved twice, a pop-up asks: Move it / Drop it / Leave it; Settings → Nudges turns it on or off. Built; try it on my phone
10. ✅ **Habits (part 1):** a **Habits tab** for managing them: my wins (check-ins this week, goals met, all time, how many are 🌳/⭐), every habit with its week and stage, one-tap starters (Gym 3×, Water the plants daily…), add / edit / delete. **Home** is for logging only: a row of up to 5 habit chips; tap when I did it today, tap again to undo; hold for "How it's going". Each habit has a goal of N times a week on any days (7 = every day). Its screen shows this week (tap a day to log or undo), a strength stage 🌱 Just starting → 🌿 Building → 🪴 Getting there → 🌳 Part of your routine → ⭐ It's a habit (celebrated once), "On track 5 of the last 8 weeks · 3 in a row" (never says 0), an all-time count that never resets, and "Log another day". No notifications, not on the calendar. Synced as records. Works on my phone.
11. 🟡 **Habits part 2: log from the chat.** "went to the gym", "fui al gym ayer", "watered the plants monday and tuesday" log those days; "I didn't actually go" takes it off. The reply says "🏋️ Gym logged for today · 2 of 3 this week", with Undo. The chat sees my habits and the days done in the last 2 weeks, so it can answer "how many times did I go to the gym this week?". It never logs future days or anything older than 60 days, and if a Gym plan is on today it completes that too. Needs a backend deploy. Built; try it on my phone.
11b. 🟡 **Habits part 3: habit or plan?** The chat makes habits too ("I want to read more", "I need to water my plants more often", "gym 3 times a week") and tells them apart from plans ("movies with Jenny Friday"); when it can't tell ("go to the gym"), it asks which, explaining the difference. After making one it may ask one optional follow-up about when and where. Habits can have a usual time, usual days and a usual place (in the chat or the editor's "Usually" section): remembered, not booked, so the chat understands "after the gym". "Show on my calendar" (off by default) puts the usual time on the calendar as a soft band and makes it count as busy. A one-off session ("gym 5–6 today") is a plan; finishing it logs the habit. Undo covers it all. Needs a backend deploy. Built; try it on my phone.
12. 🟡 **Test mode and starting fresh:** Settings → Test mode switches to a separate database on the phone (wait-test.sqlite) with a "TEST MODE" label on top. Test data never syncs and never schedules notifications, so my real plans keep their backup and reminders; turning it off brings them back. In test mode: "Add sample stuff" (a realistic week: plans, overdue and today's to-dos, a trip, money, waiting on Leo, a to-do already moved twice, lists, habits with history, memories) and "Erase test data" (gone for good). In real mode: "Erase all my data…" (asks twice) soft-deletes everything so the next sync clears the backup too. Built; try it on my phone.
13. ✅ **Calmer Settings and a built-in backend:** Settings keeps everyday things on top (memory, Appearance, Nudges, Voice); Backup & your data, Test mode and Developer are one tap deeper under More. Erasing sits at the bottom of its page and asks twice; changing a hand-entered connection is folded away. The backend address and token can be built into the app from `ios/Config/Backend.xcconfig` (not in git), and then Settings shows no fields at all. Works on my phone.
14. 🟡 **Repeating things:** in the editor, Repeat: every day, every weekday, weekly on some days, every 2 weeks, monthly, yearly. Only the next one is a real item (a ↻ next to it); finishing or skipping it brings the one after, Undo takes that back, deleting stops the series. A missed nice-to-have quietly moves to its next day; a must waits for me. The calendar shows the coming ones (tap opens the series). From the chat: "therapy every other thursday at 5", "rent on the 1st every month", "skip trash this week" (the next one still comes), "I cancelled Spotify" (ends it). Needs a backend deploy. Built; try it on my phone.
15. 🟡 **Location, step 1: place search.** Settings → Location has three levels: Off, Search places (standard), My places (coming next: only places I tag, like the gym or my Target, never anywhere else). With search on, "Where?" in the editor and "Where is it?" on places-list entries suggest real places from Apple Maps as I type; picking one saves the name, address and exact spot (📍), and directions open right on it. "Go here" carries the spot to the plan. Also on habits ("Where?", ready for My places), the add bar of places lists (type a restaurant, tap it, it's added with its address), any list entry's "Where is it?", and a shopping entry's "Where from?" (picks the store). Places open in Apple Maps, Google Maps, or ask each time (Settings → Location). "Where?" opens a search screen with a map (pins for what it finds; tap one to see it, then Use), and pasting an Apple Maps or Google Maps link (short share links too, or the Paste button) drops that exact place on it. Location is only used while the app is open, to show nearby places first, and never leaves the phone. Built; try it on my phone.
16. 🟡 **Location, step 2: My places.** Settings → Location → My places (asks iOS for "Always"): I tag only the places I want, up to 20 (search, "I'm here now", or one tap from a habit's place or a store on my shopping list). Each can log a habit ("Ask me first": after 20 minutes there, "🏋️ At the gym? Log it ✓", skipped if already logged; or "Log it for me": logged when I leave after 20+ minutes, with Undo) and/or remind me what to buy (a few minutes in: "🛒 At FreshMart · Don't forget: eggs, tortillas", nothing if the list is empty; "Fresh-Mart" = "FreshMart"). Leaving before the nudge cancels it, so driving past never counts; Walmart, untagged, never notifies. The iPhone watches the circles (iOS region monitoring); wait. only hears arrived/left for tagged places, keeps no history, and my places stay on the phone. Built; try it on my phone.
17. 🟡 **Details first, calmer editor.** Tapping anything I have opens its details (title with Plan / 🔒 / Has to happen tags, when, repeat, waiting on, a small map with the place and directions, people, the note with its links) and Done / Tomorrow / Drop (Skip for repeats) or Bring it back; Edit switches to the form, and Cancel or Save go back to the details. The editor: title, then one row of small chips (Plan ▾ · Nice to have ▾ · Flexible ▾), When with Repeat inside it, Where & who, Note, Delete. Built; try it on my phone.
18. 🟡 **Map links in the chat.** "dinner here friday 8pm" + a Google Maps / Apple Maps link (short share links too) makes the plan at that exact place, with its map and Directions; "want to try this" + a link puts it on Restaurants to try with its address. The phone reads each link before sending (the AI sees "(at Blue Harbor, 123 Main St)" instead of the link, never coordinates) and attaches the place to what mentions it, or to the one thing made. No backend change. Built; try it on my phone.
19. 🟡 **Evening debrief: "How'd today go?"** From 6 PM, Home shows a card (and the evening notification gets "🎙 Talk about it"; tapping the notification opens it too). I talk for up to 5 minutes, or type: wait. marks done what I did, moves only what I say I'll do later, logs habits, checks off to-try places I went to, adds new things I still need to do, and learns lasting likes and routines ("Loves the chilaquiles at Marlowe's"), which show up in What wait. knows and can be deleted. Never drops anything I didn't say to, and never guilts. Shows what it took with Undo. The recording is deleted once it's written down; the words aren't saved, and it doesn't go into the chat. "Not tonight" hides it until tomorrow evening. Needs the backend redeployed. Built; try it on my phone.
20. 🟡 **Tastes and smarter suggestions.** Places picked from Apple Maps now know what they are (café, bar, bakery, restaurant…); places already on my lists get theirs looked up when I open the list. On a places list, swipe right (or the editor's toggle) for ♥ Loved it; checked-off places count as been, and "Clear" keeps the loved ones. The chat sees each place's kind, been and loved, plus my tastes from What wait. knows (and the debrief), and "we loved Marlowe's" hearts it (adding it to a list if it isn't on one). "Brunch with Maya Sunday, where should we go?" gets up to 3 picks that fit the time of day (cafés and bakeries for brunch, bars late at night), my likes and dislikes and who it's with, best first, with a personal reason ("you loved their brunch"). Asking about a plan I already have answers with picks. What wait. knows shows Places you loved. More sample data in test mode (places with kinds, loved and been, tastes, repeats, things done today, packing and gift lists). Needs the backend redeployed. Built; try it on my phone.
21. 🟡 **Find new places nearby (Apple Maps).** "Find a good seafood place near me", "somewhere new for brunch Sunday" or "date night with Sam Friday, anywhere new?" in the chat: wait. turns it (and my tastes, the time of day, who it's with) into an Apple Maps search, the phone searches around me and shows "New near you" (up to 6, nearest first, without places already on my lists): what it is, how far, the address, and Go here (sets the plan's place) · Save to try · Reviews (opens Google Maps, for ratings). Places lists also get a 🔍 button: Find new places, with quick ideas for the time of day and things I love. No ratings in wait. itself (Google Places later, if I miss them). My location never goes to the AI. Needs the backend redeployed. Built; try it on my phone.
22. 🟡 **Learning my patterns (from plans and the debrief, no tracking).** From done plans and to-dos (the debrief marks those too) over the last 4 months, Home's card can say: "After dinner with Sam, you usually go for drinks" (3+ times and most nights), "Brunch with Maya happens about every 2 weeks" (steady gaps; Make it repeat sets the next one on the calendar), or "Clean the apartment: usually Saturdays" (3+ times, almost always that day). Remember it saves it as a routine in What wait. knows; the chat then plans like I live (a to-do goes on its usual day; "Drinks after, like usual?" when I plan dinner). Not now hides it. Repeating things are skipped, and nothing about where I go is kept. Sample data has a few weeks of history to show all three. Needs the backend redeployed. Built; try it on my phone.
23. 🟡 **School and work: due dates, areas and work sessions.** A due date is separate from when I'll do something ("bio quiz due Sunday 11:59 PM", a homework portal screenshot, a work project due Friday); the gym, cooking or the plants never get one. Things with a due date sit in Home's "Due soon" with a countdown ("Due Sun 11:59 PM · in 4 days · 1 of 3 sessions"), and the chat books 1–4 work sessions in my free time on the days before (spread out, never the due night if there's another day). Finishing it drops the sessions left. Reminders: the evening before and the morning of. Everything has an area (Personal by default, School, Work); chips on Home show just one, no "modes". Classes and labs are repeating locked plans tagged School. Editor: area chip and a due date; details: sessions and "Plan work sessions". Needs the backend redeployed. Built; try it on my phone. Next: classes from screenshots, then learning which classes take more effort.
24. 🟡 **Stores on a list, not on items.** A shopping list has its stores (Groceries: Fresh-Mart, Costco, Target). At any of them that's in My places, a few minutes in: "🛒 At Costco · eggs, milk, paper towels +3": the whole list, because anything can be grabbed anywhere. Items are just items: no per-item store in the list or editor, and the chat no longer sets one ("paper towels from Costco" just adds paper towels). Stores are only added to My places when I tap "Add to My places" next to one. A plan at one of the stores ("Costco run") shows the whole list too. Built; try it on my phone.
25. 🟡 **Profile, School & work as an option, classes and hard classes.** A "You" page (person icon on Home) holds what wait. knows, your day's hours, and My places & location; Settings keeps the technical stuff. "Separate school & work" is off by default: no chips, tags or area picker until it's on (things are still tagged quietly). The chat reads class schedules and syllabi: each class a repeating can't-miss plan until the semester ends, each assignment a deadline ("Bio: Ch. 12 quiz"), each exam a plan plus a study deadline with sessions (up to 6 weeks at once). When a class's deadlines keep running late or their sessions keep getting pushed (2+ and half of them), Home offers "Bio tends to run long. Give it more time?"; once known (or said in chat/debrief), its deadlines get one more session and an extra nudge 2 days before. Needs the backend redeployed. Built; try it on my phone.
26. 🟡 **Wake-ups that make sure I'm really up.** For an important morning plan (a must or can't-miss plan before noon), the night before at 9 PM: "Doctor tomorrow at 8:30 · want me to wake you at 7:30?" (or "wake me up for this" in the chat, or the plan's details). A real alarm (iOS 26 AlarmKit) with its own sound, so it rings on silent and doesn't sound like my everyday alarm. Stopping it doesn't count: a check-in chat starts, with one-tap answers while I'm sleepy, then a word or two, then real answers that can't repeat. Every 3 minutes at first, then every 5 (less while my steps show I'm walking around). Miss one by 2 minutes and the alarm rings again, every 3 minutes. It says bye after the time I picked (20 min by default). Afterwards, "Did you make it?"; "Missed it" adds "Reschedule …" to my to-dos. Alarms and the chat stay on the phone. Settings → Test mode → "Practice a wake-up" tries it in a minute.
27. 🟡 **A swipe-through on first launch.** Seven short cards, each a feature with a picture made from the app's own pieces: what wait. is, just say it (type, talk, photo), your day (Done / Tomorrow / Drop it, habits), check-ins from the lock screen, lists & places, wake-ups, and make it yours (pick a palette right there; the icon follows). Skip any time; the notifications ask comes on the last card instead of at launch. Replay from Profile → How wait. works. The app icon follows the theme (one per palette, light and dark).

## M6 · Daily driver
- ✅ **Accounts:** Sign in with Apple after the swipe-through, then four one-tap questions (how you plan, what's on your plate, lists to start with, your day) that set reminders, quiet hours, Areas and starter lists. Each person has their own data and a $2/day AI limit; test tools only for the owner on TestFlight.
- Join the Apple Developer Program ($99/yr)
- Push notifications from the Worker (APNs), so check-ins can reflect fresh data even if the app hasn't run
- Install via TestFlight / long-lived build (no more 7-day reinstalls)
- Two weeks of dogfooding; tune intervals, copy, and timing

**Done when:** I've used it daily for two weeks and want to keep using it.

## Next up · From testing (notes, not started)
Found while Angel tested the first TestFlight build. Build these as one batch: the schedule feeds the rest.

1. ✅ **"General" → "Personal", plus "All".** General reads as "everything". Area filters become All / Personal / Work / School.
2. ✅ **Schedules for school and work (optional).** In setup, after picking School or Work: "Set up schedule now" or "Later" (then in Profile). Three kinds:
   - **Set:** e.g. Mon–Fri 9–5, weekends off.
   - **Changes week to week:** shifts, several jobs; add hours as they come, e.g. by telling the chat "I work Tue 2–10, Thu 9–5 this week".
   - **Rotation:** e.g. 3 months on / 3 off, or 4 days on / 3 off; set once, repeats.
   - Built: as many as you want, in You → Work & school hours, the setup step, or a one-time Home card. Presets (Mon–Fri, weekends, every day) or pick days; per-day hours; dated shifts and days off. Tell the chat or send it a screenshot and it adds them. No holidays, and no "are you working today?" question: changing shifts and rotations get "You're working today · 7 AM – 7 PM" at the morning brief, or the evening before when the shift starts earlier than that.
3. ✅ **Understand time words from the schedule.** "Remind me after school" → a real time (3:30 PM). Same for "after work", "before my shift".
4. ✅ **Follow-up questions only when it's unclear.** "After the gym" with no known gym time → "When do you usually get out of the gym?" The answer goes into What wait. knows about you, so it never asks twice. Clear requests never get a question.
5. ✅ **Overlaps are a heads-up, never a blocker.** Brunch at 11 during work → "Heads up: that's during work. Still on?" One tap and it's on anyway (I work from home, take brunch, make up the time later). Built: the chat reply says it (with Undo); the editor asks "You have Work then. Add it anyway?" (by the hour and in between; messy just gets the note). Picking free times goes around work hours.
6. **How firm things are follows "How do you plan?"** Habits stay off the schedule unless the person asks. When they do:

   | | 🗓 By the hour | ⚖️ In between | 🌊 Messy |
   |---|---|---|---|
   | Habit on the schedule (opt-in) | A set time (gym 6 PM daily) | A rough window ("evening") | "Sometime today": going counts |
   | Something overlaps | Clear heads-up: "That's your gym time, move it?" | Soft heads-up | Nothing |
   | Work / school hours | Blocks; overlaps flagged | A gentle note | Only to understand "after work" |

   Work and school hours: built (calendar bands for by the hour, faint for in between, hidden for messy). Habits on the schedule: not yet.

   Nothing is ever a hard block, even by the hour. Structured people get structure; messy people never get scolded.

### UI notes from testing
7. ✅ **Palettes without the icon pop-up.** iOS always shows an alert when an app changes its icon (it can't be turned off), so picking palettes in the swipe-through popped one up every tap. Palettes stop changing the icon; the icon gets its own picker in Settings. Browse palettes freely, no pop-ups.
8. ✅ **A short first look after setup.** Landing on Home with no guidance feels like "well, here's the app." Four quick pointers over the real screen: this is where you talk to wait., this is your day, here are your lists/habits, here's You. Done.
9. ✅ **The assistant is always there.** A round wait. button in the middle of the tab bar, on every tab: tap for the chat (type, talk, photo), hold to just talk with the words showing live. (Tried a chat bar on every screen first; the button is cleaner.) Opened from a list, it opens half-height over that list (like the evening debrief), so you can see the list while you talk, and it knows which list you're on. The full chat stays too. The point: the app's center is an assistant you talk, type or snap a photo to.
10. ✅ **"When am I free?"** Ask for options: "when can I do groceries without hitting work or the gym?" It suggests times from your schedule and plans instead of making you pick blind. When a reminder has no day, it offers choices ("Saturday morning or Sunday after work?"). Built: three tappable times in the chat; when wait. places a to-do itself, two other times to switch to with one tap.
11. **It decides what kind of thing it is.** Event (fixed time), to-do (sometime) or habit (keep count), from how you said it. Habits never go on the calendar by default; but "gym 5–6 today, dinner right after" puts just that one session on the calendar for today. Everything optional, nothing on for everyone.

## Later (not scheduled)
- Home screen / lock screen / **interactive** widgets
- Share extension (share a screenshot straight to wait.)
- Optional "add to Google Calendar" export
- Rewards beyond the done list
- Profile import (e.g. a ChatGPT-written summary)
- Finer settings for brief times, quiet hours, intervals (the setup questions cover the basics)

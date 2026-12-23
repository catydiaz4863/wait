# Product Marketing Context

**Document version:** v1 (draft, not yet reviewed by Cat)
**Last updated:** 2026-12-23

*Drafted from the repo's docs, app copy and code. Lines marked **CONFIRM** are guesses or open choices. **MISSING** means nothing in the repo answers it. Don't use either in public copy until Cat has settled them.*

## Product Overview
**One-liner:** wait. is an iPhone planner that comes to you: tell it things in your own words, and it brings each one back at the right moment and asks "did it happen?"
**What it does:** You type, talk or send a photo, in English, Spanish or both. wait. turns it into plans, to-dos, lists and reminders, each with Undo. Most reminders can be answered from the notification, without opening the app, and what didn't get done comes back later or is quietly let go.
**Product category:** Planner / to-do and reminders app. Shelf: "ADHD planner". **CONFIRM**
**Product type:** Consumer iPhone app (iOS 18+). No Android. People without the app can answer group plans in a browser.
**Business model:** MISSING. No price, subscription or in-app purchase exists in the app. AI use costs real money per person (capped at $2 a day per account), so "free forever" shouldn't be promised.
**Stage:** TestFlight, build 10. Not on the App Store yet.

## Target Audience
**Who:** People who don't plan, and forget to look at the planners they've tried, especially people with ADHD.
**Decision-maker:** The person using it. Friends arrive through shared plans, shared lists and occasion links.
**Primary use case:** Remembering and closing loose ends without having to check an app.
**Jobs to be done:**
- "Hold this for me before I forget it, however messy I say it."
- "Bring it back when I can do something about it."
- "Tell me what got done, what didn't, and what I can let go of."

**Use cases:**
- Rambling a few to-dos out loud and having them sorted
- Sending a flyer, a party invite or a screenshot of work shifts
- "When am I free this week?" answered around work and plans
- Feeling overwhelmed and getting up to 3 things to do now
- Finding a time with friends, or letting a group vote
- Getting up for an early plan you can't sleep through

**Secondary audiences (CONFIRM):** bilingual English/Spanish speakers, shift workers, students.

## Personas
Skipped: consumer app, one buyer.

## Problems & Pain Points
**Core problem:** Not organizing information, but remembering to look at it and keep it up to date.
**Why alternatives fall short:**
- They assume you'll open them, check them and update them
- Typing everything into forms is tedious, so people stop
- Plans, tasks, bills and habits are spread over too many apps
- Notifications are so useless you forget the app exists
- Subscriptions that didn't fit

**What it costs them:** Forgotten plans, guessed answers to "are you free on the 12th?", follow-ups that never happen.
**Emotional tension:** The "wait, did I…?" moment. Guilt from overdue counters, broken streaks and a backlog after a week away.

## Competitive Landscape
*The only alternative named in the repo is Apple Reminders. The other names are suggestions to research. **CONFIRM**, and make no public claims about them until someone checks.*

**Direct:** ADHD and visual planners (candidates: Tiimo, Structured). How they fall short: MISSING.
**Secondary:** To-do and calendar apps (Apple Reminders, Google Calendar; candidates: Todoist, TickTick). In Cat's experience, they rely on you to check and update them.
- One tester keeps her vitamins in Apple Reminders because the reminder stays until she does it. "Keep reminding me" was built in response.

**Indirect:** Memory, notes to self, texting a friend, screenshots nobody looks at again. They hold the information but never bring it back.
**For group plans:** The group chat (candidates: Partiful, Howbout).

## Differentiation
**Key differentiators:**
- Most reminders can be answered without opening the app
- One messy sentence, voice note or photo can become several plans and to-dos, with Undo
- Vague plans stay vague: "Saturday, sometime in the afternoon" is a valid time
- Mixed English and Spanish, spoken or typed
- Leftovers have an ending: musts carry forward, nice-to-haves get a couple of chances, then "keep or drop?"
- Friends can compare free time, vote on plans and share lists in the same app

**How we do it differently:** The notification is the main interface, and the app is the second place you go.
**Why that's better:** It still works for someone who forgets to open it.
**Why customers choose us:** MISSING. Needs testers' own words.

## Objections
*Likely objections, inferred from the product. None are recorded from real users. **CONFIRM***

| Objection | Response |
|-----------|----------|
| "I'll forget about this one too." | It's built for that. It comes to you, and after a week away you get a short "here's what's still live" instead of a wall of overdue things. |
| "I don't want an AI reading my life." | Nothing goes to the AI until you say yes. You can turn it off, or lock a single message so it stays on your phone. |
| "Will it spam me?" | You pick Demure, Dynamic or Loud, set quiet hours, and can change each kind of notification. |

**Anti-persona:**
- People who enjoy planning and want full manual control
- Teams and project management
- Small businesses taking bookings (decided against, roadmap item 29)
- Anyone wanting bank connections, budgeting or detailed workout logs
- Android users
- Children under 13

## Switching Dynamics
**Push:** Forgot something important again, even though it was written down.
**Pull:** Say it like you'd tell a friend, and it handles the rest.
**Habit:** Apple Reminders and Calendar are already on the phone. wait. can show the iPhone calendar, so nobody has to move it.
**Anxiety:** "One more app I'll abandon." Privacy of plans and calendar.

## Customer Language
*From the founder's notes. Tester quotes: MISSING, and the most useful gap to fill.*

**How they describe the problem (Cat, `docs/PRD.md`):**
- "I don't struggle to organize information. I struggle to remember to look at it and keep it up to date."
- "I forget plans even when they're written down, because I don't proactively check."
- "Notifications so useless I forgot the app existed."
- "Checking is tedious enough that I just guess."

**How they describe us:**
- MISSING

**Words to use:** plans, to-dos, loose ends, did it happen, tell it, talk, bring it back, let it go, keep or drop, by the week
**Words to avoid:** see "Never use" under Brand Voice
**Glossary:**
| Term | Meaning |
|------|---------|
| wait. | The app. Always lowercase, always with the period |
| The wait. button | Middle button: tap to type, hold to talk |
| Occasion | A group plan people can vote on and answer, even from a link |
| Circle | A private group of friends to invite in one tap |
| See with… | Your day beside friends' days, with shared free time lit up |
| Your wrap | The weekly and monthly look back |
| Vibe | The compliment the wrap gives you ("Social Butterfly") |
| Must happen | Carries forward until it's done |
| Can't miss | A plan that gets a clear warning if something collides with it |
| Stay with me | The wake-up option that keeps checking you're up |

## Brand Values
*Candidates taken from decisions already in the repo. **CONFIRM** each one.*

**1. We come to you.** You don't have to remember to open wait. for it to work.
*Costs us:* Time in the app. Most answers happen on the lock screen, so opens and minutes will look low.

**2. We never make you feel bad.** No red overdue counters, no streaks to lose, no guilt pile.
*Costs us:* Streaks, a common way for habit apps to pull people back.

**3. We don't make things up.** If you said "Saturday-ish", it stays Saturday-ish. If we can't tell what you meant, we ask.
*Costs us:* A neater calendar. Some plans stay fuzzy, and sometimes you get a question.

**4. You decide what leaves your phone.** The AI is off until you say yes. No ads, no tracking, no selling your data.
*Costs us:* Ad money and usage analytics. Anyone who picks "Not now" loses talking and photos.

**5. You can always undo it.** We guess so you don't fill in forms, and fixing it is one tap.
*Costs us:* MISSING. Ask Cat, or drop this one.

**Where each one is enforced:**
1. Main-interface decision, `docs/PRD.md` §3 and decision log (2026-12-05)
2. Habit strength never resets, `ios/Wait/Logic/Habits.swift`; "No streaks" in the PRD decision log. **At risk:** roadmap item 31 proposes "14 days in a row" and "your longest streak" cards in the wrap
3. "Never invent", `docs/PRD.md` §3; unclear references get a question (decision log, 2026-12-05)
4. Published privacy policy, `backend/src/pages.ts`; tracking set to false in `ios/Wait/PrivacyInfo.xcprivacy`
5. Undo on every chat change, `docs/OVERVIEW.md`

## Brand Voice
*Based on in-app copy. No performance data exists yet, so this describes how wait. sounds today.*

| Attribute | Means | Doesn't mean | Example line |
|-----------|-------|--------------|--------------|
| Like texting a friend | Short, casual, contractions, "you" | Slang in every line, or trying to be cool | "Hey 👋 What's on your mind? Type it, say it, or send a photo." |
| Kind about the mess | Treats missed things as normal | Cheerleading or therapy talk | "Close it any time. Nothing nags you after." |
| Plain | Says exactly what happens, in small words | Cold or technical | "Can't reach wait. right now. Try again in a bit, or add it yourself." |
| A little witty | One light line when stakes are low | Jokes about conflicts, deadlines or repeat snoozes | "Another shower? 👀 Nice try." |

**Tone by context:**
- Support: answer first, plain steps, no jokes
- Launch: show one messy sentence becoming plans, and skip the adjectives
- Errors: what happened, what to do next, and that nothing was lost
- Sales (App Store page, website): start with the "wait, did I…?" moment, then the product
- Social: Cat's own voice, first person, Spanglish welcome (**CONFIRM**)

**Terms we own:** wait., "Did it happen?", occasions, circles, your wrap, vibe
**Taglines in use:** "For everything you swore you'd remember." · "For people who don't plan." · "Say it. wait. schedules it."

**Never use (and why):**
- "Overdue", "you missed", "failed", "don't break your streak": shame is what the app refuses
- "Backend", "sync error", "API": tech words were removed from the main error messages on purpose
- "Treats", "manages" or "improves ADHD": a medical claim with no evidence behind it
- "Productivity", "crush your goals": aimed at people who already plan (**CONFIRM**)
- Heart emoji in the work vibe: Cat took them out

## Proof Points
**Metrics:** MISSING. No user, retention or usage numbers in the repo.
**Customers:** TestFlight testers. How many: MISSING.
**Testimonials:** MISSING. Never fill these with made-up quotes.
**Value themes:**
| Theme | Proof |
|-------|-------|
| It comes to you | Notification buttons, big lock-screen cards, widgets |
| Say it messy | Text, voice and photos; English, Spanish or both |
| No guilt | Habits counted by the week; stale maybes let go quietly |
| Private by choice | AI opt-in, no ads or tracking, export and delete everything |
| Better with friends | See with…, occasions with a link, shared lists |

**Claims to word carefully:**
- **Friend sharing:** `docs/OVERVIEW.md` says being friends "shares nothing on its own", but the server turns on **free and busy** for new friends by default. Say "Friends only see when you're free or busy, and you can turn that off."
- **"Never leaves your phone":** true for the AI on private messages. Plans are still backed up to wait.'s servers.
- **"wait. schedules it":** true for things with a time. Vague plans stay vague on purpose.

## Goals
**Business goal:** MISSING. The original PRD ruled out an App Store release; the newer docs prepare for one.
**Conversion action:** Now: join TestFlight. Later: download from the App Store. **CONFIRM**
**Current metrics:** MISSING

## Paid Ads
Skipped: no ads running.

## Learnings
*Decisions and tested lessons. Newest first. Keep it to about 20 active entries.*
| Date | Learning | Evidence | Applies to | Status |
|------|----------|----------|------------|--------|
| | | | | |

## Changelog
*Newest first. One line per revision: what changed and why.*
- v1 (2026-12-23) — Initial context, auto-drafted from the repo and awaiting Cat's review.

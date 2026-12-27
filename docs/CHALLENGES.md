# Habit challenges: the build plan

Challenge a friend (or a circle of up to 8) to keep a habit for a few weeks, with
friendly stakes like "loser buys coffee" and a bigger one at the end. Mockup:
[Habit challenges](https://claude.ai/artifact/DvH2vXLEr9unH2bWbJEPP3).

Built in small pull requests and **hidden until it's all done**, so a half-finished
feature never reaches App Review. The server only answers `/v1/challenges…` when the
Worker variable `CHALLENGES` is `"on"`, or for the owner (to try it). The app only shows
challenges when the server says so.

## How it works

- **Any habit.** Gym, reading, homework on time, cooking, plants. Each person links one of
  their own habits (made for them if they don't have one), with their own goal. People can
  even pick different habits ("I read, Angel runs"), because most ways to win compare how
  close each person got to their own goal.
- **Ways to win a week** (picked by the host):
  - **Own goal:** whoever got closest to their own goal (days ÷ goal, capped at 1). Everyone
    who hits their goal wins the week, so nobody loses for showing up.
  - **Most days:** the most days wins. Ties are ties.
  - **Hit it or owe:** no race. Miss your goal and you owe. (Like Sweatmates.)
  - **Team:** nobody loses. A week counts when everyone hits their goal. Enough team weeks
    (the host picks, like 4 of 6) earns the treat together.
- **Length:** 1–12 weeks, weeks run Monday to Sunday in the host's time zone. It can start any
  Monday up to 26 weeks ahead (quick picks for the next two, or a calendar).
- **Stakes:** two short texts, "each week" and "at the end". The app only keeps score and
  reminds; no money ever goes through it.
- **Pause:** each person can pause one week (sick, travel). A paused week doesn't count for
  or against them.
- **Logging:** every way a habit is logged today counts: the Home chip, the chat, the gym
  check-in at My places, the evening "How'd today go?". The phone sends the day to the
  challenge. Days can be logged for the current week, and last week until Monday 9 AM.
- **The week's result** arrives **Monday 9 AM** (so a Sunday-night gym trip still counts):
  "Angel took week 3. Coffee's on you." Always with something kind about the loser's week.
  "Remind me" makes a to-do; "Already paid up" settles it.
- **The end:** who won the big one, days together, Plan the dinner (opens a plan),
  Rematch, and keep your favorite photos.
- **No shame:** counts never go down, no "you missed" messages, no broken streaks.

## Photos and reactions

- **Proof photos** (optional): one per person per day, made small on the phone (about
  1,080 px, ~200 KB, location and camera details removed). Only people in the challenge see
  them.
- **Reactions only, no chat:** 💪 🔥 😤 👀 👑 😭, one per person per check-in.
- **While it runs,** photos come with the host's plan (Plus or Plus + Photos), so everyone
  in it can send proof, even people on Free.
- **At the end,** only the host picks up to 6 photos to keep, for good. Everything else is
  deleted 14 days after the end ("Save all to my Photos" before that). Others keep the
  result and history; they can see the host's kept photos with Plus + Photos.
- **Photo log for any habit** (Plus + Photos): a photo calendar per habit. Kept on the phone
  like list photos, nothing sent anywhere. Separate from challenges.
- Storage: photos go in the database as small JPEGs (like profile pictures), so there is
  nothing new to set up. About 7 MB per 6-week challenge while it runs, and about 1.2 MB
  kept afterwards.

## Plans and prices

| | Free | Plus | Plus + Photos |
|---|---|---|---|
| Join a challenge | ✓ | ✓ | ✓ |
| Start (host) a challenge | | ✓ | ✓ |
| Send proof photos in a challenge | if the host has Plus | ✓ | ✓ |
| Keep 6 photos after (host) | | ✓ | ✓ |
| See the host's kept photos | | | ✓ |
| Photo log for any habit | | | ✓ |

Limits: 3 challenges running per host, 8 people per challenge, 3 nudges per person per week.

## Where it shows up

- **Home:** the habit's chip gets a ring and "1 of 3 · A 2". A challenge card only when
  something happens (a friend checked in, it's your usual day, the week's result).
- **Calendar:** challenges always show while they run, even when the habit isn't on the
  calendar (regular habits keep their "Show on my calendar" setting). With usual days: soft
  bands with a 🏆 that don't make you busy. Without: a small "🏆 Gym" tag on each day. The
  month squares get the same 🏆 once the month redesign is merged.
- **Reminders:** one nudge, only on your usual days, only if you haven't logged by the end
  of your usual time: "Gym day? Angel already went 👀". Set on the phone, can be turned off.
  Plus friend nudges, check-ins and the Monday result.
- **Challenges page** (from Habits): now, totals that never reset, trophy shelf, past.

## Badges

Earned once, never lost: Gym Rat (3 gym challenges), Bookworm (3 reading), Challenger
(started 5), Never Missed (hit your goal every week of one), Comeback (won after being
behind at the halfway point), Ride or Die (5 with the same friend), Good Sport (settled every
stake), Team Player (3 team wins). On a Roll (won the last 3) only shows while it's true
and goes away quietly. Worked out on the phone from the history. Show up to 2 next to the
vibe on your profile; friends see them only with "Show my badges to friends" on (off by
default, like the vibe).

## Apple

Guideline 5.3 is about contests the app maker runs and real-money gambling. Friends agreeing
on a coffee, with the app only keeping score, is neither. So: no money moves through the app,
wait. never gives prizes, and the words are "stakes" and "loser buys", never "bet" or
"wager" (also on the App Store page).

## Pull requests

1. This plan.
2. **Server: challenges, photos and reactions.** Start (Plus), invite, join, decline, leave,
   cancel, your own goal, log and unlog days, pause, nudge, each week's score, the Monday
   result and the end (cron + push), settle stakes, proof photos, reactions, keep 6, delete
   the rest 14 days after the end. Behind `CHALLENGES`. Tests.
3. **App: start, invite, scoreboard.** Model, sync, Pick a challenge, Start, the invite,
   the scoreboard, habit logs sent to the challenge. Hidden.
4. **App: proof and results.** Camera proof, reactions, the Monday result, the end, keep
   favorites.
5. **App: history, badges, Home and Calendar.** Challenges page, trophy shelf, badge
   unlocked, profile badges, Home card and chip, calendar bands and tags, the local nudge.
6. **Turn it on:** set `CHALLENGES = "on"`, update OVERVIEW, TESTFLIGHT and What's new.

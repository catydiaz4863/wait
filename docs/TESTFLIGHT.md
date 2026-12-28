# TestFlight: what's waiting to go out

Cat says before uploading a build to TestFlight. Before that upload:

1. Make sure everything below is in the newest release in `ios/Wait/Logic/WhatsNew.swift`. Give that release the upload day as its id (for example "2026-12-28"), so everyone sees it once, including people who saw an earlier draft.
2. Keep it to 2–3 short lines: only things people will notice.
3. After the upload, move these items to "Already on TestFlight" and start the list again.
4. Testers get "A new wait. is ready" by themselves once one of them opens the new build. To nudge people on builds 12 and older (no pop-up), once TestFlight says the build is ready for testers: Settings › Developer › Tell testers to update.

## Not on TestFlight yet

- 🔔 The bell is now Activity: what's waiting on you on top, then everything friends did in the last 30 days (Today, This week, Earlier) with filters, and each line opens what it's about. A to-do a friend sent opens too. Your own steps show too ("You joined Gym"). Needs the server update first.
- 🎬 Turn a saved video into instructions: in the chat, the photo button › Video, up to 1:30. A recipe, a workout or plans come back. Needs the server update first.
- Challenges no longer feel like they vanish: an invite waits in the inbox, joining shows a "You're in" card with what to do next, and "Sam is in for Gym" news opens the challenge.
- Recipes have comments now: open a recipe on a list with 💬 Comments on, and you can read and add comments at the bottom (it was only on other things' cards before).
- Chat replies keep going when you leave the app, and a "wait. replied" notification opens the chat when it's done (PR 175; needs the server step in its notes).
- Stages show in the order you set in the stage settings (a new idea no longer puts "Cooked" on top), and a sort works inside each stage. ••• › Fields is now called List settings.
- Habits, from Ale's feedback: add notes to a habit (Habits › a habit › Edit › Notes; one step per line shows as a numbered list), hold and drag to reorder habits (Home shows them in that order), and a habit done today on Home is now filled in with the full theme color so it can't be mistaken for not done yet.

- Tapping a notification opens what it's about: a friend's list, shared plan, to-do or request, and your own reminders. Answers sent from a notification (Yes, Can't go, On my way) try again if there's no signal, and tell you if they couldn't go. Needs the server update first.
- Signing out stops that phone's notifications, warns if some changes haven't saved yet, and signing back in doesn't ask the setup questions again.

## Already on TestFlight

- Everything up to and including PR 172 and this build's PR 170 (build 14, Dec 27): stages lists, Rows / Grid, Diego in the sample week, the wait. Plus page, long pastes, no chat limit in the beta, View the app as (owner only), Month emojis, habit challenges (owner and invited friends only), the new onboarding (first-time setup only), list icons.
- Everything up to and including PR 143 (build 13, Dec 26).
- Everything up to and including PR 140 (build 12, Dec 26).
- Everything up to and including PR 135 (build 11, Dec 24).
- Everything up to and including PR 115 (build 10, Dec 23).

# TestFlight: what's waiting to go out

Cat says before uploading a build to TestFlight. Before that upload:

1. Make sure everything below is in the newest release in `ios/Wait/Logic/WhatsNew.swift`. Give that release the upload day as its id (for example "2026-12-28"), so everyone sees it once, including people who saw an earlier draft.
2. Keep it to 2–3 short lines: only things people will notice.
3. After the upload, move these items to "Already on TestFlight" and start the list again.
4. Testers get "A new wait. is ready" by themselves once one of them opens the new build. To nudge people on builds 12 and older (no pop-up), once TestFlight says the build is ready for testers: Settings › Developer › Tell testers to update.

## Not on TestFlight yet

- Stages run lists with stages: no check circles or crossed-out things. Each stage can Show, Fold or Hide its things ("Not again" recipes stay out of the way), with its own color and emoji. Recipes and places get a +1 to count each time.
- Filters and Rows / Grid are out of the way: two small icons in a list's search bar, with a thin row of chips only while a filter is on. Every list can show as a grid now. Cards show the picture if there is one, or a big card with a peek at the recipe.
- Try a sample week: the pretend friend Sam is now Diego.
- wait. Plus in Settings: see what Free, Plus and Plus + Photos include. Beta testers keep everything free while wait. is in beta and for 6 months after it comes out.
- Pasting a long text into the chat works now: up to about 650 words on Free and about 3,000 with wait. Plus. A counter shows up as you get close, and a clear note says when it's too long, instead of "Couldn't sort that out".
- While wait. is in beta, the chat has no daily message limit, and the wait. Plus page says there's nothing to buy yet instead of showing buy buttons.
- For the owner: View the app as Free, Plus or Plus + Photos, at the top of the wait. Plus page.
- Calendar › Month: each day shows its main thing as an emoji and a word ("🍝 Maya"), with small dots for the rest. wait. picks it; hold a day, or use "On the month" under it, to pick another. Emojis now match whole words, so a baby shower is 🍼 and book club is 📖, and 💼 is only for work.
- Habit challenges (only for the owner and friends she invites, for now): challenge a friend to keep a habit for a few weeks, with friendly stakes like "loser buys coffee". In Habits, under your habits: invites show at the top, challenges you're in right under your habits, and "Challenge a friend" sits at the bottom so it stays out of the way if you don't use it. Logging the habit counts, proof photos and reactions, Monday's result, badges, and a 🏆 on Home and the calendar.
- New onboarding, only for people setting up for the first time (testers already set up see none of it): one welcome screen with Sign in with Apple instead of 8 intro cards, name + colors, one "Make it yours" page, then "Last thing" with the AI choice and switches for check-ins, calendar and ideas. About 7 taps instead of 32. No tour after: Home offers three things to say, and each tab shows one small hint the first visit. New tips for starting a habit, challenging a friend and the Month's emojis. Settings › Help no longer has How wait. works.
- List icons are yours to pick: in a list, ••• › Icon. Let wait. guess from the name (Recipes now gets a pan, a party gets a party popper), pick another icon, use any emoji, or have no icon at all.

## Already on TestFlight

- Everything up to and including PR 143 (build 13, Dec 26).
- Everything up to and including PR 140 (build 12, Dec 26).
- Everything up to and including PR 135 (build 11, Dec 24).
- Everything up to and including PR 115 (build 10, Dec 23).

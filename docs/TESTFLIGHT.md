# TestFlight: what's waiting to go out

Cat says before uploading a build to TestFlight. Before that upload:

1. Make sure everything below is in the newest release in `ios/Wait/Logic/WhatsNew.swift`. Give that release the upload day as its id (for example "2026-12-28"), so everyone sees it once, including people who saw an earlier draft.
2. Keep it to 2–3 short lines: only things people will notice.
3. After the upload, move these items to "Already on TestFlight" and start the list again.
4. Build number: raise `CURRENT_PROJECT_VERSION` in `ios/project.yml` by one (it must be higher than the newest build in App Store Connect). In Xcode's upload screens, check the build number shown matches before you press Upload. Settings shows the same number under Help.
5. After the upload, in App Store Connect › TestFlight, add the build to the outside testers' group (Apple doesn't do that by itself for that group), and tick "Automatically notify testers".
6. Testers get "A new wait. is ready" by themselves once one of them opens the new build. To nudge people on builds 12 and older (no pop-up), once TestFlight says the build is ready for testers: Settings › Developer › Tell testers to update.

## Not on TestFlight yet

## Already on TestFlight

- Everything up to and including PR 207 and this build's PR (build 24, Dec 31, the one first planned as build 16): challenges on Home with two-tap logging, instant-photo frames and a "This week's proof" wall, the challenge page like the mockup (You vs them rings, week blocks, Check in with proof, tags), photos kept on undo (challenges are owner and invited friends only), opening a friend's to-do from Activity, your own profile picture showing, the build number under Help in Settings, and Linked part 1 (PR 190: a Linked section with + Link on plans, to-dos, lists and habits, and picking a plan's place from a list), Linked in the chat (PR 196), and calmer notifications (PR 198: quiet hours for friends' pushes, swipe means Later, one phone's change stops the other's reminders, optional app icon number, a check-in after six days away), and shared plans, challenges and lists edge cases (PR 201: dragging a shared plan asks first, "Still going?" after a time change, 👋 the host, handing off a challenge, taking people off a shared list), faster taps (PR 204), and no more freeze on tab switches with lots of all-day plans and the iPhone's calendar shown (PR 207). PR 203 is not in this build. Before anyone gets this build: apply the database update (0030) and deploy the server.
- Everything up to and including PR 182 and this build's PR (build 15, Dec 28): Activity instead of the bell, saved videos into instructions, chat replies that keep going in the background, recipe comments, the challenge next steps (owner and invited friends only), stages in settings order and List settings, habit notes, reordering and the done color, notification taps and safer sign out.
- Everything up to and including PR 172 and this build's PR 170 (build 14, Dec 27): stages lists, Rows / Grid, Diego in the sample week, the wait. Plus page, long pastes, no chat limit in the beta, View the app as (owner only), Month emojis, habit challenges (owner and invited friends only), the new onboarding (first-time setup only), list icons.
- Everything up to and including PR 143 (build 13, Dec 26).
- Everything up to and including PR 140 (build 12, Dec 26).
- Everything up to and including PR 135 (build 11, Dec 24).
- Everything up to and including PR 115 (build 10, Dec 23).

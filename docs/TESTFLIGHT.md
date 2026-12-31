# TestFlight: what's waiting to go out

Cat says before uploading a build to TestFlight. Before that upload:

1. Make sure everything below is in the newest release in `ios/Wait/Logic/WhatsNew.swift`. Give that release the upload day as its id (for example "2026-12-28"), so everyone sees it once, including people who saw an earlier draft.
2. Keep it to 2–3 short lines: only things people will notice.
3. After the upload, move these items to "Already on TestFlight" and start the list again.
4. Build number: nothing to change. `xcodegen generate` prints "Build number: …" (one more for every merged change). That's the number TestFlight should show for the upload, and the one under Help in Settings. Upload from the main branch after getting the new code, and only when that number is higher than the last upload: two uploads with no merge in between get the same number, and Xcode then changes it on upload. If TestFlight shows a different one, tell Claude.
5. After the upload, in App Store Connect › TestFlight, add the build to the outside testers' group (Apple doesn't do that by itself for that group), and tick "Automatically notify testers".
6. Testers get "A new wait. is ready" by themselves once one of them opens the new build. To nudge people on builds 12 and older (no pop-up), once TestFlight says the build is ready for testers: Settings › Developer › Tell testers to update.

## Not on TestFlight yet

- Settings shows which build you're on, under Help (for example "wait. 0.1.0 (build 725)"), the same number TestFlight shows. Build numbers now go up by themselves, so this upload jumps from 23 to about 725.
- Challenges on Home (owner and invited friends only): right under the top card, one row per challenge. Tap ✓ Log to log today, then 📸 to add a photo. The challenge page opens with a big "I did it today" button too. Fixed: logging your habit on Home sometimes didn't count for the challenge.
- Challenge photos look like instant photos: the whole picture in a white frame, nothing cut off, with a "This week's proof" wall on the challenge page. Tap a photo to see it big. The photo buttons now say what's wrong instead of doing nothing (camera turned off, a photo that won't open or send).
- The challenge page looks like the mockup: "You vs Angel" rings for the week, a block per week (who took it, NOW, 🏆 at the end), one big "📸 Check in with proof" (or "Just log it, no photo" under it), and one-tap tags like "+ Leg day" on today's check-in.
- Fixed: tapping ✅ on Home's challenge row undid the day and deleted its photo. Now ✅ opens the challenge, Undo there asks first, and an undone day's photo comes back if you log the day again (the server keeps it). Today's photo is smaller, so Today and the week board fit on one screen.
- Fixed: your own profile picture showed as a letter on challenges, lists and comments (friends already saw the picture).
- In Activity, tapping a to-do a friend sent opens that to-do. Needs the server update first (PR 184).
- Shared plans, challenges and lists (needs the server deployed first): dragging a plan other people are on asks first; when the host changes the time your Yes stays and you're asked "Still going?"; you can 👋 the host when a vote is stuck; a host leaving a challenge can hand it to someone; a challenge with one person left ends early with a result; the owner of a shared list can take people off, and leaving or being taken off is quiet; a line on a shared list says what changed while you were offline.
- Linked (part 1): plans, to-dos, lists and habits can be linked from a Linked section with + Link, a to-do shows which plan it's for, and a plan's place can be picked from a list. Needs the server deployed first.
- Notifications are calmer: friends' notifications wait until your quiet hours end and come as one "While you were quiet" summary, swiping away "Did it happen?" means ask me later, no banner pops up over the list or plan you're already looking at, and a change on one phone stops reminders for it on your other phone. New in Settings → Notifications: an optional red number on the app icon (off by default). If you haven't opened the app in six days, wait. checks in before your reminders run out. Needs the server update first.
- Linked in the chat: one message can make a plan with its to-dos and link a list ("mom's brunch the 24th, book a table, order a cake, add the gift list"). "Take the gift list off it" unlinks, Undo takes it all back, and wait. can ask "For Mom's birthday brunch?" with Yes and No (No means it never asks about that again). Needs the server deployed first.
- Faster taps and tab switches: the app no longer redraws every screen every 20 seconds when nothing changed from friends, and re-planning reminders waits until after the tap shows.

## Already on TestFlight

- Everything up to and including PR 182 and this build's PR (build 15, Dec 28): Activity instead of the bell, saved videos into instructions, chat replies that keep going in the background, recipe comments, the challenge next steps (owner and invited friends only), stages in settings order and List settings, habit notes, reordering and the done color, notification taps and safer sign out.
- Everything up to and including PR 172 and this build's PR 170 (build 14, Dec 27): stages lists, Rows / Grid, Diego in the sample week, the wait. Plus page, long pastes, no chat limit in the beta, View the app as (owner only), Month emojis, habit challenges (owner and invited friends only), the new onboarding (first-time setup only), list icons.
- Everything up to and including PR 143 (build 13, Dec 26).
- Everything up to and including PR 140 (build 12, Dec 26).
- Everything up to and including PR 135 (build 11, Dec 24).
- Everything up to and including PR 115 (build 10, Dec 23).

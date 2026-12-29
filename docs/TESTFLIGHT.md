# TestFlight: what's waiting to go out

Cat says before uploading a build to TestFlight. Before that upload:

1. Make sure everything below is in the newest release in `ios/Wait/Logic/WhatsNew.swift`. Give that release the upload day as its id (for example "2026-12-28"), so everyone sees it once, including people who saw an earlier draft.
2. Keep it to 2–3 short lines: only things people will notice.
3. After the upload, move these items to "Already on TestFlight" and start the list again.
4. Testers get "A new wait. is ready" by themselves once one of them opens the new build. To nudge people on builds 12 and older (no pop-up), once TestFlight says the build is ready for testers: Settings › Developer › Tell testers to update.

## Not on TestFlight yet

- Challenges on Home (owner and invited friends only): right under the top card, one row per challenge. Tap ✓ Log to log today, then 📸 to add a photo. The challenge page opens with a big "I did it today" button too. Fixed: logging your habit on Home sometimes didn't count for the challenge.
- Challenge photos look like instant photos: the whole picture in a white frame, nothing cut off, with a "This week's proof" wall on the challenge page. Tap a photo to see it big. The photo buttons now say what's wrong instead of doing nothing (camera turned off, a photo that won't open or send).
- The challenge page looks like the mockup: "You vs Angel" rings for the week, a block per week (who took it, NOW, 🏆 at the end), one big "📸 Check in with proof" (or "Just log it, no photo" under it), and one-tap tags like "+ Leg day" on today's check-in.
- Fixed: tapping ✅ on Home's challenge row undid the day and deleted its photo. Now ✅ opens the challenge, Undo there asks first, and an undone day's photo comes back if you log the day again (the server keeps it). Today's photo is smaller, so Today and the week board fit on one screen.
- Fixed: your own profile picture showed as a letter on challenges, lists and comments (friends already saw the picture).
- In Activity, tapping a to-do a friend sent opens that to-do. Needs the server update first (PR 184).
- Linked (part 1): plans, to-dos, lists and habits can be linked from a Linked section with + Link, also while making or editing one (nothing is linked until Save), a to-do shows which plan it's for, and a plan's place can be picked from a list. Needs the server deployed first.
- Shared plans, challenges and lists (needs the server deployed first): dragging a plan other people are on asks first; when the host changes the time your Yes stays and you're asked "Still going?"; you can 👋 the host when a vote is stuck; a host leaving a challenge can hand it to someone; a challenge with one person left ends early with a result; the owner of a shared list can take people off, and leaving or being taken off is quiet; a line on a shared list says what changed while you were offline.
- Linked (part 1): plans, to-dos, lists and habits can be linked from a Linked section with + Link, a to-do shows which plan it's for, and a plan's place can be picked from a list. Needs the server deployed first.
- Linked on Home, To-dos and the calendar: a to-do shows "🔗 For Mom's birthday brunch" (or "🔗 Step 2 of 5 · For The move"), a plan shows "🔗 3 of 4 ready", calendar blocks show up to 3 linked badges then "+2", and the night-before "📅 Tomorrow" says "1 to-do still open". A habit linked to a plan logs itself when the plan is done (once a day), and undoing the plan takes back only that log.
- Notifications are calmer: friends' notifications wait until your quiet hours end and come as one "While you were quiet" summary, swiping away "Did it happen?" means ask me later, no banner pops up over the list or plan you're already looking at, and a change on one phone stops reminders for it on your other phone. New in Settings → Notifications: an optional red number on the app icon (off by default). If you haven't opened the app in six days, wait. checks in before your reminders run out. Needs the server update first.
- Linked in the chat: one message can make a plan with its to-dos and link a list ("mom's brunch the 24th, book a table, order a cake, add the gift list"). "Take the gift list off it" unlinks, Undo takes it all back, and wait. can ask "For Mom's birthday brunch?" with Yes and No (No means it never asks about that again). Needs the server deployed first.
- Break it into steps: on a plan or to-do, + Link › Break it into steps (or just ask the chat). wait. suggests steps on the days before, each linked to it. Drag one to another day on the calendar, or ask the chat to change them. Needs the server deployed first.
- Blocking and removing a friend: whatever they host (shared plans and lists, occasions, challenges) leaves your app, calendar too, and they come off whatever you host while everyone else stays. After a block you don't see each other on a third friend's plans. Also: "Everything for 24 hours" on a friend's sharing menu, an Ask button in See with… for friends who don't share, a faded #1234 when two people on an occasion have the same name, and reports say "within a few days". Needs the server deployed first.
- Your settings come along to a new phone (or a second one) when you sign in: theme, setup answers, notification style, My places, wake-up defaults, tips already seen. Needs the server update first.
- Deleting your account shows what you'd lose first, and what your friends would lose (plans, challenges and shared lists you host). They get a notification that it's cancelled.
- If wait.'s server has trouble, Home says "your stuff is safe on this phone", and after a day without backing up it says since when. Answering friends, invites and votes while offline waits and goes by itself once you're back online.
- Restore purchases works when you paid with a different Apple Account than the one you sign in to wait. with. Every limit on Free offers wait. Plus.
- A must that passed days ago and was never answered is marked as didn't happen. A call during the evening check-in keeps what you said, with Keep talking. The New form remembers what you were typing if you're interrupted.
- Shift photos say when a photo is too blurry, or which days they couldn't read. Night shifts say "Ends the next morning". Deleting a schedule keeps past shifts on the calendar.
- Long pastes in the chat can go in parts. With AI off, the New form says what it couldn't work out. Asking the chat about something private says why it can't see it. A line on Home when location is only "While using the app".

## Already on TestFlight

- Everything up to and including PR 182 and this build's PR (build 15, Dec 28): Activity instead of the bell, saved videos into instructions, chat replies that keep going in the background, recipe comments, the challenge next steps (owner and invited friends only), stages in settings order and List settings, habit notes, reordering and the done color, notification taps and safer sign out.
- Everything up to and including PR 172 and this build's PR 170 (build 14, Dec 27): stages lists, Rows / Grid, Diego in the sample week, the wait. Plus page, long pastes, no chat limit in the beta, View the app as (owner only), Month emojis, habit challenges (owner and invited friends only), the new onboarding (first-time setup only), list icons.
- Everything up to and including PR 143 (build 13, Dec 26).
- Everything up to and including PR 140 (build 12, Dec 26).
- Everything up to and including PR 135 (build 11, Dec 24).
- Everything up to and including PR 115 (build 10, Dec 23).

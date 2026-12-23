# TestFlight: what's waiting to go out

Cat says before uploading a build to TestFlight. Before that upload:

1. Make sure everything below is in the newest release in `ios/Wait/Logic/WhatsNew.swift`. Give that release the upload day as its id (for example "2026-12-28"), so everyone sees it once, including people who saw an earlier draft.
2. Keep it to 2–3 short lines: only things people will notice.
3. After the upload, move these items to "Already on TestFlight" and start the list again.

## Not on TestFlight yet

- Your name first: right after signing in, "What should friends call you?" with an optional picture. Anyone without a name (showing as "A friend") sees it once (PR 117)
- Friend notifications lead with the person: "Cat · wants to be friends with you", "Angel · accepted your friend request" (PR 117)
- Server: friend notifications lead with the name (PR 117). Run `npx wrangler deploy` before the build goes out.
- To-dos have a home: pinned ✅ To-dos in Lists, no date by default, no surprise 9 AM, chat buttons (PR 98)
- Work hours stay put when a phone or Google calendar is linked (PR 97)
- The calendar filter only shows areas you added: no extra School button (PR 99)
- What's new pop-up after each update, and Settings › What's new (PR 100)
- Lists home: 📌 Pinned, 👥 Shared and 🙂 My lists, 5 each then ＋ more, fold, sort (↕), search all lists, ✅/📒 list types, long names wrap (PR 102)
- New list screen with templates (Recipes, Gifts, Wish list, Restaurants, Movies, Date ideas, Job hunt, Groceries, Packing), Add-ons (up to 3 ratings, 👍 votes, link, tags, quantity, for who, Plan it), "How was it?", search and chips inside a list (PR 103)
- Shared lists: who added and got what, 🙋 I'll get it, 🛒 Heading to the store, 👀 others can only look, gifts hidden from who they're for, people added to a circle later get its lists (PR 104)
- Lists, fixed: every list is 🛒 To get, ✅ To do or 📒 To try & keep (you pick, never guessed); new lists in 3 steps with add-ons shown and all off; old lists ask in one small line and show what will happen first; 🙋 only on 🛒 lists; swipe to delete with Undo, and Select (PR 105)
- Lists, simple: no more types. Every list is plain text first; new lists are one screen where you tap what each thing has (or nothing) or a shortcut; the add box shows a list's fields as you type; places can be anything you type, the map only when you tap 🔎 Map; pasted links get a name you can change; ••• › Fields (Keep what's done, Pops up at stores); old lists move over on their own keeping only what they use (PR 106)
- Friends' lists are theirs: on a list someone shared with you, ••• only has Pin and Leave (no Rename, Fields, Delete or inviting), and you can still add, check off, rate and say I'll get it (PR 107)
- Make your own fields: ＋ Make your own on a new list or in ••• › Fields. Name it and it's a text box, or pick Number, Money, Yes / No, Pick one, Date or your own rating (⭐🔥❤️😂💲 1–10). Pick one and Yes / No become filter chips; rows show your fields in one quiet line; rename, reorder or remove anytime and things keep what you typed. New 📚 Books shortcut with ✍️ Author (PR 108)
- Gone means gone: on lists that don't keep what's done, checked things show under "Done today" and leave the next day; anything deleted is erased from the phone and server about a week later; swipe right on a list to pin it (PR 109)
- Shared lists, together: who added each thing is a small dot and name at the end of its line; the average rating and who rated sit on the right; tap a thing for a little card with everyone's ratings (See all), your rating and 💬 comments (owner can turn comments off in ••• › Fields). Ratings no longer overwrite each other when people rate at once (PR 110)
- 🪜 Stages for lists (••• › Fields, or when making a list): pick Simple (To do → Doing → Done), Reading, Watching, Job hunt, Gifts, or make your own, then rename, reorder and mark 🏁 finished. The list groups by stage; swipe right to move a thing to the next stage (or Pick), hold and drag it into another section, or change it on its card. The same for everyone on a shared list (PR 111)
- 🪜 Stages is near the top of ••• › Fields and turns on as soon as you tap Save (PR 113)
- Search is at the very top of every list with things on it, and stays there while you scroll. Lists that keep what's done no longer have a "Want to" heading or Want to / Done buttons (only stages group a list now); done things still sit under Done at the bottom (PR 114)
- Server: the chat's instructions changed for to-dos (PR 98). Run `npx wrangler deploy` before the build goes out.
- Server: only a list's owner can change its settings or invite people (PR 107). Run `npx wrangler deploy` before the build goes out.
- Server: erasing old deletes and the privacy page (PR 109). Run `npx wrangler deploy` before the build goes out.
- Server: ratings and comments on shared lists (PR 110). Run `npx wrangler deploy` before the build goes out.
- Server: shared list extras (PR 104) add a database change. Run `npx wrangler d1 migrations apply wait-db --remote`, then `npx wrangler deploy`, before the build goes out.

## Already on TestFlight

- Everything up to and including PR 96.

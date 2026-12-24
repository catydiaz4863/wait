# TestFlight: what's waiting to go out

Cat says before uploading a build to TestFlight. Before that upload:

1. Make sure everything below is in the newest release in `ios/Wait/Logic/WhatsNew.swift`. Give that release the upload day as its id (for example "2026-12-28"), so everyone sees it once, including people who saw an earlier draft.
2. Keep it to 2–3 short lines: only things people will notice.
3. After the upload, move these items to "Already on TestFlight" and start the list again.

## Not on TestFlight yet

- 📸 Diary lists: a list with no checking where each thing keeps its day, newest first. New templates: Outfit of the day, Journal, Notes, Plant care and Reading log (or turn on 📸 Diary in ••• › Fields). Tap 📷 Today’s picture or ✍️ Write today’s; open one for a big page to write on. ••• › Daily reminder sends a reminder at your time and puts a small block on your calendar; tapping either opens the camera and saves to the list. 🔥 counts days in a row. Reminders stay on your phone (PR 135)
- Server: the chat no longer tries an answer format the AI always refused, so each message is asked once and answers come back sooner (PR 134). Run `npx wrangler deploy`
- Server: the chat's answer format is smaller, so the AI accepts it again instead of every message being asked twice (PR 132). Run `npx wrangler deploy`
- 🖼 Pictures on lists: turn on Pictures in ••• › Fields (Gifts, Wish list and the new Outfits template start with it on). Take, pick or paste a photo for each thing, see the list as ☰ Rows or ▦ Grid, and tap a picture to flip through them big. A picture sent in the chat stays on what it adds. Photos stay on your phone, smaller and with the location taken out (PR 133)
- 🍳 Recipe steps have a check circle, and tapping anywhere on a step checks it off. Edit on a recipe now edits it right there: fix a line, remove it or drag it up or down (PR 130)
- 🍳 Recipes are easier to read: amounts sit on the side, the step you're on stands out with what goes in, and tapping a step's number fades it. 💬 on a recipe asks the chat to change it ("in English", "double it", "sin cilantro") (PR 129)
- Server: the chat can see and change the recipe you have open (PR 129). Run `npx wrangler deploy`
- Fixed: deleting a list no longer pops a question in the wrong spot. Your own lists go right away with Undo; shared ones ask in the middle of the screen (PR 127)
- 🍳 Adding a recipe opens it right away: type or paste the ingredients, take a picture, or tell wait. in the chat. Time and servings are one-tap chips. The chat now shows what it's looking at (like "Groceries") with ✕ to talk about anything else (PR 128)
- Server: the chat knows which thing on a list you had open (PR 128). Run `npx wrangler deploy`
- The chat fills lists: "maya would love this candle, $24" adds it with the price and who it's for, a recipe screenshot becomes a recipe with 🛒 Pick groceries, and "got the tickets, $90" moves them to Bought. Pasting a few lines into a list's add box adds each line (PR 126)
- Server: the chat fills list add-ons and changes things on lists (PR 125). Run `npx wrangler deploy`
- ✨ Estimate the rest: on a list with prices and AI on, one tap guesses the prices nobody typed (shown gray with a ~). Only the things' names are sent (PR 123)
- Server: estimate the rest (PR 123). Run `npx wrangler deploy`
- 🍳 Recipes on lists: turn on Recipe in ••• › Fields, tap a recipe to add ingredients and steps (paste a block and each line becomes one), then 🛒 Add to a list sends what you need to Groceries (PR 122)
- 💲 Price on lists: turn it on in ••• › Fields, type a price on any thing, and the list shows the total. Add a budget that only you see. Gift lists say who still only has ideas (PR 121)
- When the app names itself in a sentence, wait. is always bold and in your theme's color, so "tell wait. in the chat" never reads like the word "wait" (PR 118)
- Edit an occasion after it's made: ••• › Edit plan changes the name, day, time, place or who's invited. Same plan; a new day or time asks people "Still going?" (PR 120)
- While people vote, the host can add or remove options without restarting the round, and "Start over with a new vote" is its own choice (PR 120)
- Server: editing occasions (PR 120) adds a database change. Run `npx wrangler d1 migrations apply wait-db --remote`, then `npx wrangler deploy`, before the build goes out.
- Your name first: right after signing in, "What should friends call you?" with an optional picture. Anyone without a name (showing as "A friend") sees it once (PR 117)
- Friend notifications lead with the person: "Cat · wants to be friends with you", "Angel · accepted your friend request" (PR 117)
- Server: friend notifications lead with the name (PR 117). Run `npx wrangler deploy` before the build goes out.
- Server: the chat's instructions changed for to-dos (PR 98). Run `npx wrangler deploy` before the build goes out.
- Server: only a list's owner can change its settings or invite people (PR 107). Run `npx wrangler deploy` before the build goes out.
- Server: erasing old deletes and the privacy page (PR 109). Run `npx wrangler deploy` before the build goes out.
- Server: ratings and comments on shared lists (PR 110). Run `npx wrangler deploy` before the build goes out.
- Server: shared list extras (PR 104) add a database change. Run `npx wrangler d1 migrations apply wait-db --remote`, then `npx wrangler deploy`, before the build goes out.

## Already on TestFlight

- Everything up to and including PR 115 (build 10, Dec 23).

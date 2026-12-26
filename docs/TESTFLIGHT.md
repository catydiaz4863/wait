# TestFlight: what's waiting to go out

Cat says before uploading a build to TestFlight. Before that upload:

1. Make sure everything below is in the newest release in `ios/Wait/Logic/WhatsNew.swift`. Give that release the upload day as its id (for example "2026-12-28"), so everyone sees it once, including people who saw an earlier draft.
2. Keep it to 2–3 short lines: only things people will notice.
3. After the upload, move these items to "Already on TestFlight" and start the list again.

## Not on TestFlight yet

- Recipes: ingredients sit closer together, and a new recipe offers Add a picture first (Take, Choose or Paste) (PR 137)
- Recipes: the list's other fields (price, tags, your own like Author) show on the recipe and can be filled in from Edit (PR 137)
- Links in notes show as just the site ("From TikTok"), and the chat keeps links in the link field (PR 137)
- Fixed: the list going black at the bottom after adding a recipe (PR 137)
- Server: the chat stops repeating fields in the note. Run `npx wrangler deploy` (PR 137)
- Repeats: Skip or Delete just one date, even a later one on the calendar. Delete asks: only this one, this and all after, or the whole series (PR 138)
- Plans are Locked, Flexible or Maybe, with one tap on the plan's page to change it. "Set time" is now called Locked (PR 139)
- A poster on its own asks Going, Maybe or Just save it; "got the tickets" locks the plan; maybes come back when you ask what's going on (PR 139)
- Server: concerts and weddings stay Flexible until you have tickets. Run `npx wrangler deploy` (PR 139)
- Chat remembers past plans: "another vet visit like this morning's" copies it, "where did Sam and I go last month?" gets an answer, and it says so when nothing's saved (PR 140)
- Chat: "What was sent" under those answers shows what stayed on your phone and what went to AI. "Don't send to AI" plans never go (PR 140)
- Server: the chat reads the past plans the phone sends. Run `npx wrangler deploy` (PR 140)

## Already on TestFlight

- Everything up to and including PR 135 (build 11, Dec 24).
- Everything up to and including PR 115 (build 10, Dec 23).

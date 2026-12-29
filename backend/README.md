# wait. — backend

A Cloudflare Worker in TypeScript, plus a D1 database. It's a private backup and sync server for the app.

| Route | Auth | What it does |
|---|---|---|
| `GET /health` | no | `{"app":"wait.","ok":true}` |
| `POST /v1/sync` | token | Push changes, pull everything newer than a cursor. The newest edit wins. |
| `GET /v1/export` | token | Every item and event as JSON |

## Setup (once)

```bash
cd backend
```
```bash
npm install
```
```bash
npx wrangler login
```

### Database (M3)

1. Create the database:
   ```bash
   npx wrangler d1 create wait-db
   ```
   If it offers to add the binding to `wrangler.jsonc`, say **no**. Instead, copy the `database_id` it prints into `wrangler.jsonc` in place of `REPLACE_WITH_YOUR_DATABASE_ID`.
2. Create the tables:
   ```bash
   npx wrangler d1 migrations apply wait-db --remote
   ```
3. Make a token and keep it somewhere safe, like your password manager:
   ```bash
   openssl rand -hex 32
   ```
4. Give it to the Worker by pasting it when asked:
   ```bash
   npx wrangler secret put API_TOKEN
   ```

## Deploy

```bash
npm run deploy
```

Wrangler prints a URL like `https://wait-backend.<your-subdomain>.workers.dev`. Paste that URL and the token into the app under **Settings (gear) → Cloud backup**.

Without the token, every `/v1/` route answers 401, and it does the same if the token is shorter than 32 characters.

## Accounts (Sign in with Apple)

Each person signs in with Apple on their phone and gets their own plans, lists and $2-a-day AI limit (`src/auth.ts`).

1. Add the account tables:
   ```bash
   npx wrangler d1 migrations apply wait-db --remote
   ```
2. Deploy:
   ```bash
   npm run deploy
   ```
3. **Sign in yourself first.** Everything backed up before accounts goes to the first account that signs in.

The backend checks Apple's token is for `com.waitplanner.wait`. If the app's bundle ID changes, set `APPLE_BUNDLE_ID` as a Worker variable.

The old shared `API_TOKEN` still works (as the first account) so an older build keeps syncing. Once every phone is signed in, remove it:
```bash
npx wrangler secret delete API_TOKEN
```

### Settings, deleting, trouble alerts and support messages

- **Settings on a new phone** (`src/account.ts`): `GET`/`PUT /v1/settings` keep one copy of each person's settings (theme, setup answers, notification style…), the newest phone's. The phone decides which settings travel (`ios/Wait/Sync/SettingsBackup.swift`).
- **Deleting an account**: `GET /v1/account/losing` lists what friends would lose (plans, challenges and shared lists the person hosts). Right before the delete, everyone on those gets a push saying it's cancelled.
- **Trouble alerts** (`src/trouble.ts`): the owner gets a push when the server answers with an error, and when a phone couldn't back up for over 30 minutes, at most once an hour each.
- **Support messages**: the owner reads them in the app (Settings › For testing › Support messages). For the automatic "we got it" email, make a free account at resend.com, verify your domain there, then:
  ```bash
  npx wrangler secret put RESEND_API_KEY
  ```
  ```bash
  npx wrangler secret put SUPPORT_FROM
  ```
  (`SUPPORT_FROM` is the address it comes from, like `hello@waitplanner.com`.) Replies go to `SUPPORT_EMAIL`.

## AI capture (M4)

`POST /v1/capture` turns what I type into new items, or changes to items I already have ("brunch moved to sunday"), using Claude (`src/capture.ts`).

1. Get a Claude API key at console.anthropic.com (Settings → API Keys). Add a few dollars of credit and set a monthly limit there too.
2. Give it to the Worker by pasting it when asked:
   ```bash
   npx wrangler secret put ANTHROPIC_API_KEY
   ```
3. Create the spend table:
   ```bash
   npx wrangler d1 migrations apply wait-db --remote
   ```
4. Deploy:
   ```bash
   npm run deploy
   ```

**Spend guard:** each account gets at most **$2 a day** of AI (`ACCOUNT_DAILY_BUDGET_USD`), and everyone together at most **$20 a day** (`DAILY_BUDGET_USD`). These are caps: you only pay for what's used, and they reset each day (UTC). Past them, the app falls back to typing it in yourself until tomorrow.

**Limit alerts:** set the secret `OWNER_ACCOUNT_ID` to your own account id (`npx wrangler secret put OWNER_ACCOUNT_ID`) and your phone gets a push when someone hits their daily limit (once per person, with how many so far) and when everyone together reaches 80% of the day's limit. It never says who or what they asked. Change either as a Worker variable in the Cloudflare dashboard. `CAPTURE_MODEL` (default `claude-opus-5-5`) and `CAPTURE_EFFORT` (default `low`) can be overridden the same way.

## Free, Plus and Plus + Photos

`src/tiers.ts` decides what each account gets; the app asks `GET /v1/tier` and sends its App Store purchases to `POST /v1/subscription` (checked against Apple's signature in `src/appstore.ts`, no keys needed).

| | Free | Plus | Plus + Photos |
|---|---|---|---|
| Chat | 20 messages a day on the fast AI (`FAST_MODEL`, default `claude-haiku-5-5`) | 20 a day on the smart AI (`CAPTURE_MODEL`), then the fast one (`SMART_PER_DAY`) | Same as Plus |
| Photos the chat reads | 3 a day | 30 a day | 30 a day |
| Evening debrief | No | Yes | Yes |
| Photos on lists and diary entries | No | No | Yes |
| Dollars of AI a day | $0.10 (`FREE_DAILY_BUDGET_USD`) | $2 (`ACCOUNT_DAILY_BUDGET_USD`) | $2 |

Who gets what, first match wins:

1. **You and anyone you add: everything, free, forever.** The first account (you) always is. To add someone, find their account id and mark it:
   ```bash
   npx wrangler d1 execute wait-db --remote --command "SELECT id, name, created_at FROM account"
   npx wrangler d1 execute wait-db --remote --command "UPDATE account SET comp = 1 WHERE id = '<their id>'"
   ```
2. **Before launch, everyone gets everything, with no daily message counts.** While `LAUNCH_DATE` isn't set, nothing is for sale either. Set it (`echo 2027-01-15 | npx wrangler secret put LAUNCH_DATE`, the planned release day) **before submitting to Apple**: from then on the app shows the buy screen, so the reviewer can buy, but nobody loses anything until that day. If the release moves, set the new date the same way.
3. **Beta testers** (accounts made before `LAUNCH_DATE`) keep everything for 6 months after it (`BETA_MONTHS`).
4. **An App Store subscription** that hasn't run out. Product ids, in one subscription group: `com.waitplanner.wait.plus.monthly`, `.plus.yearly`, `.photos.monthly`, `.photos.yearly`. Test (Sandbox) purchases count too, because Apple's reviewers buy that way. TestFlight test subscriptions stop renewing after a few days. Before launch, someone who bought sees what they bought instead of the beta.
5. **Free.**

**Renewals and refunds while the app is closed:** in App Store Connect › your app › App Information › App Store Server Notifications, set both the Production and Sandbox URL to `https://waitplanner.com/v1/appstore/notifications` (Version 2). It only updates subscriptions a phone already sent.

## Habit challenges

`/v1/challenges…` (`src/challenges.ts`, plan in `docs/CHALLENGES.md`): friends keep a habit for a few weeks with friendly stakes. Hidden until it's all built: only the owner sees it, until the Worker variable `CHALLENGES` is `on` (Cloudflare dashboard › the Worker › Settings › Variables). Hosting needs Plus; joining is free. The cron works out each week's result on Monday at 9 AM in the host's time zone, and deletes proof photos nobody kept 14 days after a challenge ends.

## Place search (Google)

`POST /v1/places/search` and `/v1/places/details` search places with Google (`src/places.ts`), so the app finds places Apple Maps misses. Without a key the app just uses Apple Maps.

1. In Google Cloud Console, turn on **Places API (New)**, make an API key restricted to it, and set a hard daily quota (APIs → Places API (New) → Quotas, e.g. 300 a day). A budget alert alone doesn't stop charges.
2. Give the key to the Worker by pasting it when asked:
   ```bash
   npx wrangler secret put GOOGLE_PLACES_KEY
   ```
3. Create the table that counts searches:
   ```bash
   npx wrangler d1 migrations apply wait-db --remote
   ```
4. Deploy: `npm run deploy`.

It stays in the free tier: Autocomplete with a session token, and Details asks only for address and location. Each account gets at most 300 Google calls a day (`PLACES_DAILY_LIMIT`); past that, or when Google says no, the app uses Apple Maps.

**Privacy:** the text is sent to Claude only to understand it. So that it can change existing things, the phone also sends my open items (titles and times, never notes). The Worker doesn't log any of it, and anything captured with "Don't send to AI" never leaves the phone, not even as context later.

### Eval

`eval/cases.json` holds real-life captures and what they should become. To score the deployed backend:

```bash
WAIT_URL=https://wait-backend.<you>.workers.dev WAIT_TOKEN=<your token> node eval/run.mjs
```

Each full run costs roughly $0.30–0.50 and counts toward the daily cap. Results go to `eval/results/` (not committed).

**Images:** the app can send up to 3 images with a capture (flyers, screenshots of chats, tickets, confirmation emails). It shrinks them to at most 1568 px JPEGs first (which also drops photo location data), so an image adds roughly half a cent. They're read by Claude and never stored. Eval cases can include images too: put the files in `eval/images/` and list them in a case's `"images"`.

## Voice (M4)

`POST /v1/transcribe` turns a voice note into text (`src/transcribe.ts`); the app then sends that text to `/v1/capture`. It runs on Workers AI in my own Cloudflare account, so there's no extra key: Whisper large v3 turbo, primed with a Spanglish example so it keeps both languages, with Deepgram Nova-3 as a fallback (Nova's "multi" mode dropped the Spanish from my Spanglish). The app's Settings → Voice can switch engines. A minute of talking costs about half a cent, and the Workers AI free allowance covers a lot of that.

1. In `wrangler.jsonc`, add the Workers AI binding next to `"observability"`:
   ```jsonc
   "ai": { "binding": "AI" },
   ```
2. Deploy:
   ```bash
   npm run deploy
   ```

**Privacy:** the audio goes to Workers AI only to be written down. It isn't stored or logged, and Nova-3 is called with Deepgram's model-improvement opt-out. Voice is off when "Don't send to AI" is on (the keyboard's own dictation mic stays on the phone).

**Comparing engines on my own voice notes:** put some `.m4a` files in a folder (Voice Memos → Share → Save to Files), optionally each with a `.txt` of exactly what I said, then:

```bash
WAIT_URL=https://wait-backend.<you>.workers.dev WAIT_TOKEN=<your token> node eval/voice.mjs ~/Desktop/voice-notes
```

It prints each engine's transcript side by side (and how many words each got wrong, if there's a `.txt`). To switch the server's default engine, set the Worker variable `VOICE_ENGINE` to `nova`.

## Friends and push notifications

Friends add each other with a friend code (no phone numbers or contacts). Being
friends shares nothing; one plan or list is shared at a time (`src/friends.ts`,
`src/shares.ts`, migration `0006_friends.sql`).

Invites, changes ("Date night moved") and nudges arrive as push notifications once
Apple's push key is set. Without it everything still works; the other phone just
sees it the next time it opens.

1. developer.apple.com → Certificates, Identifiers & Profiles → **Keys** → **+**.
   Name it "wait. push", tick **Apple Push Notifications service (APNs)**, Continue,
   Register, then **Download** the `.p8` file (you can only download it once) and note
   the **Key ID**. Your **Team ID** is at the top right of the page.
2. Set the three secrets (each command asks you to paste the value; never put them in
   the repo or a chat):

   ```
   npx wrangler secret put APNS_KEY_ID
   npx wrangler secret put APNS_TEAM_ID
   npx wrangler secret put APNS_KEY < ~/Downloads/AuthKey_XXXXXXXXXX.p8
   ```

Builds run from Xcode get pushes through Apple's test servers, TestFlight through the
real ones; the phone says which when it registers.

### Big cards while the app is closed

The big lock-screen cards (Live Activities) start from the app while it's open. To
start them while it's closed, the server checks every minute for cards whose time
came (src/cards.ts). Add this to your `wrangler.jsonc`, next to `"observability"`,
then `npm run deploy`:

```jsonc
"triggers": { "crons": ["* * * * *"] },
```

### Chat replies that keep going after leaving the app

A chat reply used to stop when I left the app mid-reply: iOS drops the connection,
and Cloudflare stops the request soon after. Now each message runs in a Durable
Object (src/replies.ts) that finishes it either way, keeps the reply for an hour for
the phone to pick up, and sends "wait. replied" (needs the push key above) when I
left before it was done. Tapping it opens the chat. Durable Objects are on the free
plan. Add these two lines to your `wrangler.jsonc`, next to `"observability"`, then
`npm run deploy`:

```jsonc
"durable_objects": { "bindings": [{ "name": "REPLIES", "class_name": "ReplyRunner" }] },
"migrations": [{ "tag": "replies-v1", "new_sqlite_classes": ["ReplyRunner"] }],
```

Without them the chat works as before (a reply still stops if I leave).

### "A new wait. is ready" for testers

Nothing to set per release. When a tester (not the owner) opens a newer build from
TestFlight, the server notes its number, and testers on older builds get a small card
asking them to update (src/updates.ts). Builds 12 and older have no card: send them one
notification from the app, Settings › Developer › **Tell testers to update** (owner
only, once per build, needs the push key above).

Optional: so Update opens wait.'s own page in TestFlight instead of TestFlight's home,
set your TestFlight public link (App Store Connect › TestFlight › your group › Public Link):

```
npx wrangler secret put TESTFLIGHT_LINK
```

## Local testing

```bash
echo 'API_TOKEN="test-token-0123456789abcdef0123456789abcdef"' > .dev.vars
```
```bash
npx wrangler d1 migrations apply wait-db --local
```
```bash
npm run dev
```

- `npm run typecheck`: TypeScript check

## Schema changes

Add a new numbered file in `migrations/`, never edit one that's been applied. Then run `npx wrangler d1 migrations apply wait-db --remote`.

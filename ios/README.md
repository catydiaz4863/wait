# wait. — iOS app

Native SwiftUI app, iOS 18+. The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen). The `.xcodeproj` is not committed; `project.yml` is the source of truth.

## First-time setup (on your Mac)

1. **Install tools.** Xcode (from the App Store), then XcodeGen:
   ```bash
   brew install xcodegen
   ```
2. **Sign in to Xcode with your Apple ID.** Xcode → Settings → Accounts → **+** → Apple ID. A free "Personal Team" is created for you.
3. **Set a unique bundle ID.** In `project.yml`, `PRODUCT_BUNDLE_IDENTIFIER` must be unique to you (e.g. `com.yourhandle.wait`, and `com.yourhandle.wait.tests` for the tests).
4. **Generate and open the project:**
   ```bash
   cd ios
   ```
   ```bash
   xcodegen generate && open Wait.xcodeproj
   ```
5. **Pick your team.** In Xcode: click the **Wait** project → **Wait** target → **Signing & Capabilities** → Team → your Personal Team.
   - So you don't have to re-pick it after every `xcodegen generate`: go to **Build Settings**, search `DEVELOPMENT_TEAM`, copy the value, and add a line `DEVELOPMENT_TEAM = <that value>` to `Config/Backend.xcconfig` (make the file if it isn't there; it's not in git).
6. **Prepare your iPhone.**
   - Connect it with a cable (the first time; after that Wi-Fi works).
   - Turn on **Settings → Privacy & Security → Developer Mode** and restart when asked.
7. **Run.** Choose your iPhone as the run destination in Xcode's toolbar, press **▶︎**.
   - If iOS says the developer isn't trusted: **Settings → General → VPN & Device Management** → your Apple ID → Trust.

> **Free account limits:** the app stops opening after 7 days. Just press ▶︎ in Xcode again to reinstall. Your data is kept.

## M1 spike: the notification test

**Goal:** prove that I can answer a check-in from the notification itself, without the app opening, reliably, including when the app is fully closed.

**How:** open the app → **Allow notifications** → on any test item tap **Ping** → do one of the scenarios below before the notification arrives (default 5 s; use the stepper to give yourself more time). When it arrives, **long-press** it (or swipe it down on the lock screen) to reveal **Done ✓ · Tomorrow · Drop it · Add a note**.

The **"What happened"** list in the app records every action: which button, the app's state, and **"app was closed ✓"** when iOS had to launch it in the background to handle it.

| # | Scenario | Do this | Pass if |
|---|---|---|---|
| A | App open | Stay in the app | Banner appears; Done updates the item instantly |
| B | App in background | Go to the home screen | Done works; app does **not** open |
| C | Phone locked | Lock the phone | Done works from the lock screen **without unlocking** |
| D | App fully closed | Swipe the app away in the app switcher | Done works; log shows **"app was closed ✓"** |
| E | Tomorrow | Tap Tomorrow (any scenario) | Item shows "back at …"; a new notification arrives ~1 minute later |
| F | Text note | Locked phone → **Add a note** → type "blocked on Priya" | Note shows under the item |
| G | Old notification | Let it sit in Notification Center for a few minutes, then act | Works like the others |
| H | Reliability | Repeat C and D five times each | 10 / 10 handled correctly |

Also note how it **feels**: is long-press quick enough? Are 4 buttons too many? Is "Did it happen?" the right question?

**Report back:** a screenshot of the "What happened" list, plus anything that failed or felt clunky.

## Getting updates from GitHub

After I push changes:

```bash
git pull
```
```bash
cd ios && xcodegen generate
```

Then press ▶︎ in Xcode. Re-run `xcodegen generate` whenever files are added or removed, otherwise Xcode won't see them.

## Tests

The logic (agenda, slotting, repeats, deadlines, patterns, visits, notifications, the chat's mapping, the database, sync) has about 300 unit tests in `WaitTests/`. In Xcode, pick any **simulator** as the run destination and press **⌘U**.

They also run on GitHub on every push (see the CI badge in the main README), so a broken build shows up there first. To see why one failed: the repo's **Actions** tab → the run → **iOS build and tests**, or download `ios-build-log` from the run.

## Layout

```
ios/
  project.yml              XcodeGen spec
  Config/                  App.xcconfig; your Backend.xcconfig (not in git)
  Wait/
    App/                   App entry point, AppDelegate, router
    Model/                 Item, ItemEvent, lists, habits, memories, places
    Persistence/           SQLite database (GRDB) and migrations
    Store/                 ItemStore: all reads and changes go through it; sample data
    Logic/                 Pure, tested rules: agenda, slotting, repeats, deadlines,
                           patterns, routines, effort, visits, debrief… (no UI)
    Capture/               The chat: talking to the backend, mapping its answer, the chat screen
    Voice/                 Recording and transcription
    Sync/                  Backup to the backend
    Features/              Screens: Home, Calendar, Lists, Habits, Editor, Settings
                           (incl. Profile), shared pieces
    Notifications/         Planning and scheduling notifications, My places watching
    Spike/                 M1 notification test (Settings → Developer → Notification lab)
    Design/                Theme tokens, haptics
    Resources/             Asset catalog
  WaitTests/               Unit tests (⌘U on a simulator; also run on GitHub)
```

## Backend (built in) and accounts

Put your backend in the app at build time:

1. Copy `Config/Backend.example.xcconfig` to `Config/Backend.xcconfig` (same folder).
2. Fill in `WAIT_BACKEND_HOST` (the host only, no `https://`) and `DEVELOPMENT_TEAM`.
3. `xcodegen generate`, then build.

With a built-in backend, everyone signs in with Apple on the welcome screen, then picks a name and answers one "Make it yours" page (how you plan, what's on your plate, your day, lists to start with) and a "Last thing" page (AI, check-ins, calendar, ideas). Each person gets their own plans, lists and $2-a-day AI limit. No token goes in the app. Sign in with Apple needs the paid Apple Developer account.

**Sign in yourself first:** whatever was backed up before accounts goes to the first account. That account is also the owner: on TestFlight and App Store builds only the owner sees Test mode and Developer (builds run from Xcode always show them).

Without `Backend.xcconfig` the app still builds, with no accounts, and you connect a backend by hand in Settings → Backup & your data.

## Profile and settings

The person icon on Home opens **You**: what wait. knows (and your day's hours), My places & location, and **Separate school & work** (off by default; when on, things can be General, School or Work, with chips on Home). The gear opens **Settings**: theme, nudges, voice, backup, test mode, developer tools. **How you plan & your day** in You changes the four setup answers; **Account** has sign out and delete.

## Wake-ups

Logic/WakeUp.swift (the rules, unit-tested), Store/WakeUpCenter.swift (kept on this phone in UserDefaults, never synced), Notifications/WakeAlarms.swift (AlarmKit, iOS 26+; the sound is Resources/wake.wav). The first wake-up asks permission to set alarms. To try it: Settings → Test mode → "Practice a wake-up" (rings in a minute). The alarm, its sound and lock-screen replies only work on a real iPhone.

## Test mode

Settings → More → Test mode: a separate database (`wait-test.sqlite`, next to `wait.sqlite`) for trying things out. Never synced, never schedules notifications. "Add sample stuff" fills it with a realistic week (Store/TestData.swift); "Erase test data" empties it. Out of test mode, "Erase all my data…" starts fresh, backup included.

## Appearance

Settings → Appearance: ten themes (Midnight & Brass, Autumn Ember, Rose Garden (the default), Velvet Dusk, Emerald & Honey, Dark Tropic, Sugar Tide, Peony Cream, Pure, Obsidian) × Regular / High contrast × Light / Dark / Auto (follows the phone; the default). Saved in UserDefaults (`themeName`, `themeMoreContrast`, `themeAppearance`) and applied immediately. Picks from the first four themes carry over: Rose & Matcha → Rose Garden, Olive & Honey → Emerald & Honey, Blueberry Milk → Velvet Dusk, Paper & Clay → Pure.

Each theme has four looks from the theme board (light, light high contrast, dark, dark high contrast). `tools/themes/` holds the colors sampled from the board (`colors.json`), the script that turns them into every token (`themes.py`, nudging a shade only where text would be hard to read) and the one that recolors the app icon for each theme (`icons.py`).

Views never use hex values: they read semantic tokens from `Theme` (`Wait/Design/Theme.swift`), which reads `ThemeSettings.shared.tokens` (@Observable, so every screen redraws on a change). Tokens: `background`, `surface`, `surfaceSecondary`, `primary`/`onPrimary`, `primarySoft`/`onPrimarySoft`, `complementary`/`complementarySoft`/`onComplementary`, `text`, `secondaryText`, `border`, `strongBorder`, `icon`, `activeNavigation`, `inactiveNavigation`, `secondaryAction`, `inputBorder`, `outline` (High contrast only), and status colors that don't change with the theme: `success`, `warning`, `error`, `urgent`, `tentative`, `disabled`, `now`.

Where the colors go (about 60/30/10): page and cards are neutral; the soft color is chips, tiles and to-do blocks; the deep color is the brand, buttons, selected things and the active tab; the complementary color is calm highlights only (Up next, list icons, "while you're there" lines, today in the calendar). Done/urgent/conflict always use status colors, with an icon or label too.

`ThemeTests` checks all forty looks: text AA (4.5:1) in Regular and AAA (7:1) in High, controls and icons 3:1.

Nudged from the board for readability (same hue): selected days and buttons a shade deeper in light (white text on them), lighter in dark; dark high-contrast message bubbles a shade deeper (white text 7:1); a few high-contrast light pages a touch lighter so the status colors reach 7:1.


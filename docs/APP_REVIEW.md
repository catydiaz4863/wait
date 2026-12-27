# App Review: what to send Apple

Copy the **Notes** block into App Store Connect → your version → App Review Information.
Fill in the URLs with your worker's address (the one in `Config/Backend.xcconfig`).

## Links for the listing

The worker is also the website: `/` is the home page (`backend/public/index.html`),
`/privacy` and `/support` come from `backend/src/pages.ts`.

- Marketing URL: `https://waitplanner.com/`
- Privacy Policy URL: `https://waitplanner.com/privacy`
- Support URL: `https://waitplanner.com/support`

waitplanner.com is a custom domain on the wait-backend worker (Workers & Pages →
wait-backend → Domains). The app still talks to the workers.dev address, which keeps
working, so changing the domain never needs a new build.

The home page's look lives in `backend/public/site.css` (Graphite + Olive), which the
privacy and support pages share. The beta button uses the TestFlight public link
https://testflight.apple.com/join/weytbx5f (in `backend/public/index.html`, search for TESTFLIGHT).
Once the app is live, add the App Store id there too, then run `npm run deploy` in `backend/`.

Android waitlist: the home page's "Notify me" box saves emails in `android_waitlist`.
See who signed up with
`npx wrangler d1 execute wait-db --remote --command "SELECT email FROM android_waitlist"`.
Email them once Android ships, then empty the table, as the privacy policy promises.

Contact form: the Support page's form saves messages in `support_message`, and your phone
gets a push for each one. Read them with
`npx wrangler d1 execute wait-db --remote --command "SELECT * FROM support_message ORDER BY id DESC LIMIT 20"`.
Delete a message once it's answered, as the privacy policy promises.
- Before submitting: `cd backend && npx wrangler secret put SUPPORT_EMAIL && cd ..`, then open both pages.
- Also set `APPLE_TEAM_ID`, `APPLE_KEY_ID` and `APPLE_PRIVATE_KEY` (see `backend/src/apple.ts`), so deleting an account cancels Sign in with Apple.

## Sign-in

- Sign-in required: **Yes**, Sign in with Apple only. The reviewer uses their own Apple ID, so no demo account is needed.
- If they ask for one anyway: there are no passwords to give. Point them to the notes below.

## Notes (paste this)

```
wait. is a planner for people with ADHD. You tell it plans and to-dos in your own words
(type, talk or send a screenshot) and it sorts them into a calendar, lists and reminders.

Sign in: Sign in with Apple, with any Apple ID.

To see the app full right away: Settings (gear on Home) → Help → Try a sample week.
That switches to a separate practice copy with a realistic week (plans, late to-dos, a trip,
lists, habits, work hours) and pretend friends (Maya, Diego, Leo) with a shared plan, a shared
list, an invite and reminders both ways, so Friends can be tried with one account. The
pretend friends live only on the phone. "Back to my real stuff" switches back.

AI: The chat uses Claude (by Anthropic). The first setup screen explains exactly what is sent
and asks for permission; nothing is sent before the user says yes. It can be turned off in
Settings → Chat & AI, and the app still works (the user fills in details themselves).
Messages are not stored on our servers.

Friends: users can add each other with a friend code (person icon on Home), share plans and
lists, and send reminders. A second account is needed to try it. Every person's page and
every request has Report and Block. Reports are reviewed within 24 hours; blocking hides the
person right away and they aren't told.

Permissions, all optional and asked only when used:
- Calendars: read only, to plan around events. Events stay on the phone.
- Notifications: reminders and the morning/evening check-ins.
- Microphone and speech: only while recording a voice note.
- Location: place search near you; "My places" (Always) only if the user tags a place.
- Camera/photos: a flyer to add, or a profile picture.
- Alarms (AlarmKit): wake-ups the user asks for before important morning plans.
- Motion: during a wake-up, steps mean the user is up.

Account deletion: Settings → tap your account at the top → Delete my account.
Apple asks to confirm, then everything on our servers is deleted right away and the
Sign in with Apple token is revoked.
```

## Other answers on App Store Connect

- **Encryption:** uses only standard HTTPS. `ITSAppUsesNonExemptEncryption` is already `false`.
- **Age rating:** user-generated content between friends (names, pictures, plan titles) with
  report and block. No unrestricted web access, no gambling, no mature themes.
- **Content rights:** no third-party content.
- **App Privacy:** see `docs/APP_STORE.md` (once merged) and `ios/Wait/PrivacyInfo.xcprivacy`.

## Reports (every day)

A push "🚩 New report" comes to the owner's phone. Open Settings → For testing → Reports:
remove their picture or name if it's inappropriate, or mark it looked at. Blocking
already happened on the reporter's side if they chose it.

## Things a reviewer may try (check before each submission)

- [ ] Fresh install → sign in → setup → the AI screen is first, nothing pre-picked.
- [ ] Pick Not now → the chat still adds things (the editor opens).
- [ ] Settings → Help → Try a sample week → back to real stuff.
- [ ] Settings → Help → Privacy policy and Get help open.
- [ ] Report and Block on a friend's page.
- [ ] Delete account works and signs out.
- [ ] Deny every permission: nothing crashes, each feature says how to turn it on.

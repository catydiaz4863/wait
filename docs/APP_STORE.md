# App Store notes

What to fill in on App Store Connect, kept next to the code so it stays true.

## App Privacy (the "nutrition label")

Matches `ios/Wait/PrivacyInfo.xcprivacy`. Tracking: **No**. Every item below is
**linked to you**, used for **App Functionality** only, and never for ads or analytics.

| Data type | What it is in wait. |
|---|---|
| User ID | the account id from Sign in with Apple |
| Name | the name your friends see |
| Photos or Videos | your picture, only if you add one |
| Other User Content | backup of your plans, to-dos, lists, habits and hours; what you share with friends; reports you send |
| Device ID | push tokens, so friends' nudges and the big lock-screen cards reach you |
| Audio Data | voice notes, turned into text and then deleted |

**Not linked to you:** Crash Data (crash and hang reports from Apple's MetricKit,
kept 30 days, App Functionality). Off with Settings → Help → Send crash reports.

Not collected: email (Sign in with Apple may send one; it's never saved), contacts,
location history, health, purchases, browsing, performance data.

Passes through but isn't kept by wait.: what you send the chat (words, pictures),
and calendar event names and times when you allow it. It goes to Claude (Anthropic)
to be understood, only after you say yes in setup or Settings → Chat & AI.

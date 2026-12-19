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

## Screenshots and screen recordings

Before taking any of these, turn on **Settings › Help › Try a sample week**, so pretend friends and a full week show. Never use real data.

### Screenshots
1. **Home** in the morning: the top of the day, You work today, and the inbox line.
2. **Chat** with a messy sentence turned into plans, with Undo showing.
3. **Calendar › Week** with bold work blocks and plans beside them.
4. **Calendar › 👥 See with…** with two friends: colored columns and ✨ All free.
5. **The same, at 2 days** (pinch sideways).
6. **New form** opened from a ✨ spot, with the friend already invited.
7. **An occasion's plan page** with votes and faces.
8. **Answer screen:** "Maya wants to see your work schedule", For 1 hour / Always.
9. **Lists** with a shared list.
10. **Habits** with "2 of 3 this week".
11. **Your wrap** vibe card.
12. **Lock screen** with a big card and a notification.

### Screen recordings
1. **Hold to talk:** hold the wait. button, say a messy sentence, and watch it get added.
2. **Calendar hold and drag:** move a plan, stretch it, and draw a new one.
3. **👥 See with…:** pick friends, scroll the day, swipe to the next day, pinch sideways to 2 days, then tap ✨ to make a plan.
4. **Making an occasion:** + › invite a circle › "Make this an occasion?" › Let them vote.
5. **Answering a notification without opening the app:** Done, then Tomorrow.
6. **Asking to see more:** ask from a friend's page, then the other phone answers For 1 hour.
7. **Chat with friends:** "when does Maya work this week?" and "find a time for me and the crew".
8. **Wake-up alarm:** the alarm, then the short check-in chat.

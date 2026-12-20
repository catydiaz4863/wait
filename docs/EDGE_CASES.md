# wait. — What if…

Edge cases from going through the [user stories](USER_STORIES.md), sorted by how much they matter. **Checked** means we read the app's code and confirmed what happens today. **To check** means we haven't confirmed it yet.

- **P0:** fix before more people test. It breaks trust, privacy or a promise the app makes.
- **P1:** fix soon. Confusing, but nothing is lost.
- **P2:** fix when we're nearby.
- **Nice to have:** only if it's cheap.

---

## P0

**1. A schedule photo goes to the AI even with AI chat off** · Checked
- Today: "Add from a photo" on a work or school schedule sends the picture to the AI without checking if the person said yes to AI. The chat and the evening check-in do check.
- Fix: check first. If AI is off, show the same "wait.'s chat uses AI" question, or "Type them in instead".

**2. Wake-ups: no way out, and long by default** · Checked
- Today: "Stay with me" is 20 minutes by default (choices: Just wake me, 15, 20, 30). Close only hides the chat, so the alarm keeps coming back until you answer. Angel didn't know they had to keep answering.
- Fix:
  - The default is a quick alarm: it rings, you tap "I'm up", and it's done.
  - "Stay with me" is a switch, off by default, with 5, 10 or 15 minutes (5 when first turned on).
  - The first time it's turned on, a heads-up: "wait. will keep checking in. If you don't answer, the alarm comes back. You can stop anytime with I'm up, stop." Got it / Never mind.
  - "I'm up, stop" is always at the bottom of the wake-up chat, with one "Sure?".
- Needs a mock first.

**3. Error messages in tech words** · Checked
- Today, people can see:
  - "Connect your backend in Settings → Backup & your data"
  - "The backend has no Claude key yet (ANTHROPIC_API_KEY)"
  - "Couldn't understand it right now (HTTP 500)"
  - The raw iPhone error, like "The request timed out."
- Where: the chat, the evening check-in and schedule photos.
- Fix: plain words ("Couldn't reach wait. right now. Try again, or add it yourself."), with Try again and Add it myself. What you typed is never lost (that part already works).

**4. Notifications turned off, and nothing says so** · Checked
- Today: only the "Send a test" page in Settings notices. Reminders, check-ins and nudges just never come.
- Fix: a quiet line on Home ("Notifications are off, so reminders can't reach you · Turn on") and on Settings → Alerts. It goes away once they're on.

## P1

**5. Saying no to AI: what you lose isn't clear** · Checked
- Today: with AI off, every message in the chat opens the New form with your words filled in. Talking and photos are just greyed out, with no reason given.
- Fix:
  - "Not now" says in one line what you lose: talking, photos, the evening check-in, and "when am I free?" in the chat.
  - The buttons that need AI show "Needs AI chat · Turn on" instead of just being grey.
- Still works without AI: Home, ✨ What should I do?, Too much, Calendar, See with…, Lists, Habits, reminders, wake-ups, friends and +.

**6. Location turned off after tagging places** · To check
- Risk: gym logging and store lists stop popping up without a word.
- Fix if so: a line on My places and on the habit ("Location is off, so this can't log by itself").

**7. Phone calendar access turned off later** · To check
- Risk: phone events quietly disappear from the Calendar and from busy times friends see.
- Fix if so: a line in the Calendar ("Can't see your iPhone calendar · Turn on").

**8. Traveling to another time zone** · To check
- Risk: reminders and wake-ups ring at the old time.
- Fix if so: set them again when the time zone changes.

## P2

**9. Today's AI limit used up** · Checked
- Today it says "Today's AI budget is used up. Add it yourself for now." That's fine, but there's no button.
- Fix: an "Add it myself" button that opens the form with the text in it.

**10. Offline in the chat** · Checked
- Today: "You're offline." The message stays so you can try again.
- Fix: "You're offline. I'll keep it here." Then send it once you're back online.

## Nice to have

**11. AI off, but simple things still work**
- The phone itself reads easy sentences like "dentist tomorrow 3pm" and adds them with Undo, without the AI. The form only opens for harder ones.

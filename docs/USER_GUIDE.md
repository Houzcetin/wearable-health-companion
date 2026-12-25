# User guide

Wearable Health Companion shows what changed in your sleep, heart rate and activity compared with your own usual, in about ten seconds. It is for general wellness and is **not medical advice**.

Screenshots are in [screenshots/](screenshots/); they show demo data in light and dark mode.

**Web demo.** The sample-data version of the app runs in a browser at https://houzcetin.github.io/wearable-health-companion/ and needs no sign-in or device.

**Demo mode.** If the app is built with `--dart-define=DEMO_MODE=true`, it opens full of sample data without any sign-in or device (see the README). The screens carry no "Demo data" label there, since everything is sample data; the coach answers only with prepared replies, and export and delete are disabled.

## 1. Sign in and health consent

1. Open the app and read the short introduction, then tap **Continue**.
2. **Sign in** with your Google account. This step shares only your basic identity, such as your name and email.
3. Read **Your health-data consent**. We read sleep, heart rate and activity from Google Health to show your summary, trends and coach answers. Only daily summaries are stored, never raw readings.
4. Tap **I agree** to continue, or **Not now** to use the app without connecting. You can connect later from Settings, and remove your health data any time with **Delete health data**.

## 2. Connect Google Health

1. Tap **Connect Google Health**. Google asks you to approve read access in a secure browser window.
2. Back in the app, open **Today** and tap **Sync now** to fetch your first daily summary. Later syncs run on their own; **Sync now** is always there as a manual option.
3. If your Google account has never set up the Fitbit or Google Health app, the app asks you to set it up first.
4. You can skip this step. Until you connect, Today shows sample data when it is available, clearly labelled **Demo data** and "Sample data, not from your device."

Data reaches the app only after your device has synced through the Google Health app. If last night is missing, sync your device there first.

## 3. Today

![Today, light](screenshots/today_light.png) ![Today, dark](screenshots/today_dark.png)

- **Lead sentence.** The big sentence at the top is the main thing that changed, for example "You slept 52 min less than typical." When your sleep is inside your usual range it reads "Your sleep was within your usual range." Heart rate and steps get one line underneath.
- **Typical and usual range.** Two words matter:
  - **Typical** is the median of your previous 28 days.
  - **Usual range** is the band your days normally fall in (roughly the middle 80%, never narrower than a small fixed margin: 15 minutes of sleep, 2 bpm, or 10% of steps). A day inside the band is "in your usual range"; a day outside it is "Below" or "Above your usual range", with the gap in brackets.
- **Range bars.** Each card draws the band as a tinted strip, a thin tick for typical and a dot for today. A dot inside the strip is a normal day. An arrow appears only when you are outside the band.
- **Still learning.** Until there are 7 days of data, Today says "Still learning your usual range (4 of 7 nights)" and shows plain values.
- **Tap a card** to open that metric's chart in Trends.

![Still learning](screenshots/today_learning_light.png)

### Vitals and heart rate

- **See all vitals**, under the cards, lists everything synced from Google Health: heart rate, resting heart rate, heart rate variability, blood oxygen, cardio fitness, steps, active zone minutes, active minutes, calories and sleep. Tap a row for its week and month history. A value your Fitbit has not sent shows "—".
- **Latest … bpm** on the Heart card opens **Heart rate**: the newest reading with its time, today's chart in 10-minute averages, and the lowest, average and highest. Hours without readings stay empty.
- **This is not a live reading.** It is as recent as your Fitbit's last sync with the Google Health app. If it is more than an hour old, open the Google Health app to sync, then tap refresh.
- These readings are fetched when needed and are not saved by Nazir.

### Fitness test with GPS

On the **Cardio fitness** card, tap **Measure it with a fitness test** and choose the 12-minute run, the 2.4 km run or the 1.6 km walk.

1. Tap **Measure with GPS** and allow location while using the app. On iPhone, keep **Precise Location** on.
2. Stand in the open until it says **Ready**, tap **Start** and set off at once. You can lock the phone, but do not close the app.
3. The test ends by itself and fills in your distance or time. After the walk, enter your heart rate right away.

The phone vibrates at the end if it can. With notifications allowed (Settings → **Enable workout notifications**) you also get one with a sound. If the GPS signal was lost for too long, the test gives no number: try again or enter a result by hand. Your route is never saved or sent.

## 4. Trends

![Trends, light](screenshots/trends_light.png) ![Trends, dark](screenshots/trends_dark.png)

- Choose **Sleep**, **Resting heart rate** or **Steps**, and **Week** or **Month**.
- The tinted band is your usual range and the dashed line is typical. Bars inside the band are muted so the days that stand out are easy to see.
- Below the chart, **Nights / Days outside your usual range** lists the days that fell outside, largest difference first, with how far off they were.
- A small dash under the axis marks a day with no data. Missing days are left out of averages, never counted as zero.
- **Ask the coach** at the bottom opens the coach with a question about the period you are looking at.

## 5. Coach

![Coach](screenshots/coach_light.png)

The coach answers in plain language from **your own daily data** only. Try:

- "Why did I sleep badly this week?"
- "How was my resting heart rate this month?"
- "Which days was I most active?"

Tips:

- Every answer names the dates and numbers behind it. Tap **Numbers used** under an answer to see them.
- If a period has fewer than 4 days of data, the coach says it is too incomplete to compare.
- It describes patterns ("on these nights you also…"), never causes.
- It is **not a medical service**: it will not diagnose, suggest treatment or medication, or answer medical questions. For those, talk to a doctor. The note "Not medical advice." is always shown.
- Before first use, the coach asks for a separate consent because your daily summaries are sent to an AI service to answer. **New chat** starts a fresh conversation.

## 6. Workout detection

The app can notice a walk, run or bike ride and ask whether to log it. Settings → **Workouts** → **Workout detection** controls it.

- **Auto-start prompts** ask before starting a detected workout; **Auto-stop prompts** ask after 5 minutes without movement. Both are on by default.
- Detection needs about 10 minutes of walking, 3 of running or 5 of cycling before it asks.
- **While the app is open**, a prompt appears as a sheet with a countdown ("Start walk?"). You can start another type instead, or decline. The **Auto-detect workouts** card on Today shows what is being watched, the live clock of a running workout, and **Today's workouts** once they are saved.
- **While the app is in the background**, tap **Enable workout notifications** in Settings (the app never asks implicitly). Prompts then arrive as notifications with actions: **Start** / **Not now** for a start, **Stop** / **Keep going** for a stop. Tapping the notification opens the same sheet.
- **"Did you walk 09:10–09:45?"** On iPhone, the app also checks recent motion history when you return and offers finished workouts it missed as suggestions with **Save** or **Discard**. Nothing is saved without your choice. iOS decides if and when a background reminder ("Looks like you walked 35 min — tap to log it") is delivered, and it is delivered less reliably if Background App Refresh is off or the app was force-quit.
- Android shows live notifications only; it has no history suggestions yet.
- Settings keeps your **weight** for calorie estimates. A finished workout is listed as, for example, "07:30 · 30 min · 4,200 steps"; a running one shows a stopwatch. Bike rides do not count steps or distance ("Distance isn't measured for bike rides"); their calories are estimated from duration and weight.
- **Workout simulator** (for demos): runs at 20× speed and updates every 4 seconds. Switch it on, tap **Simulate walk**, **Simulate run** or **Simulate bike**, accept the start prompt (a walk prompt appears after about 32 seconds), then tap **Stop moving** to see the stop prompt. **Finish workout** ends the workout at your last movement.

![Today with a suggestion](screenshots/today_candidate_light.png) ![Workout settings](screenshots/settings_light_workout.png)

## 7. Export and delete

All under **Settings**:

- **Export my data** shares your daily summaries and coach history as a JSON file named `wearable-companion-export-<date>.json`.
- **Privacy notice** repeats what is read and stored.
- **Delete health data** disconnects Google Health and removes the health data stored for you; your account stays.
- **Delete account** permanently removes your account and all data and revokes access.
- **Sign out** is on the account card at the top.

## 8. Habits

In **Play**, the **Habits** card shows each habit, its last seven days and how long its chain is. Tap **Pick habits** (or **+** on the Habits screen) to choose up to five:

- **Checked by your bracelet:** sleep 7 hours, in bed by 23:30, waking at a steady time, 7,000 steps, 20 active zone minutes and workouts. They tick themselves off after a sync.
- **One tap a day:** morning daylight, screens off by 23:00, no caffeine after 14:00, stretching, breathing and water. Press and hold **Hold to forge today's link** until it fills. **Undo** takes it back.

The Habits screen draws each day as a link on a spiral of 66, about how long a habit takes to feel automatic. Bright links are the current chain, grey ones an earlier chain, ice-blue ones a freeze and dashed ones a miss. One missed day a week is forgiven; a second breaks the chain.

Tap **Calendar and plan** to see the month. There you can mark today or the two days before for one-tap habits, choose how many days a week keep the chain (from 3 to every day), tie the habit to something you already do ("After I brush my teeth, I'll put my phone on the charger") or remove it.

## 9. Customize Ozzie

In **Play**, tap **Customize** under Ozzie to change his name (up to 20 characters), skin, hair, facial hair, eyewear, headwear, shirt and shoes. The preview updates as you choose. The dice picks a random look and the arrow goes back to the original. Tap **Save** to keep it; the look is stored with your account. When Ozzie is sleepy he wears pyjamas and a nightcap instead of his kit.

Your Ozzie is on the other tabs too. Each time you open **Today** or **Trends** he has a short tip that fits the day: your last night, your rings, the time of day or the chart in view. In **Coach** he suggests a question; tap it to put it in the box. If your body signals differ from usual, he never asks you to push. To hide him there, turn off **Tips from Ozzie** in **Settings**, which also has a shortcut to his look. The choice is kept on this device.

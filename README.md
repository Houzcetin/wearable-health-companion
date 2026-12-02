# Wearable Health Companion

**See what changed from your usual in 10 seconds.**

[![CI](https://github.com/Houzcetin/wearable-health-companion/actions/workflows/ci.yml/badge.svg)](https://github.com/Houzcetin/wearable-health-companion/actions/workflows/ci.yml)

A companion app for the Fitbit Air. It reads sleep, heart rate and activity through the official Google Health API, shows a one-screen daily summary with weekly and monthly trends, and has an AI coach that explains changes using the user's own numbers.

Semester project 15, Gen-AI / Mechatronics Lab, Fall 2026.

## Status
The code for course stages 1 to 6 is in place: Google sign-in with a separate health-data consent, Google Health connection, sync (manual, scheduled and webhook), a one-screen Today summary with usual ranges, week and month Trends, the AI coach with its evaluation, and export and delete. An extra is automatic workout detection (walks, runs and bike rides) with start and stop prompts, notifications and iPhone history suggestions. The Stage 9 documents are written: the [user guide](docs/USER_GUIDE.md), [technical report](docs/TECHNICAL_REPORT.md), [architecture](docs/ARCHITECTURE.md) and a [cost report](docs/COST_REPORT.md) skeleton.

The app builds and signs in on an iPhone 17 Pro (iOS 26.5), verified on 2026-11-19. A [web demo](https://houzcetin.github.io/wearable-health-companion/) with sample data is deployed to GitHub Pages from `main`, so the app can be shown without a backend or a device.

Still open:
- On an iPhone: background notifications, the background refresh task, motion-history suggestions and the `RunnerTests` suite ([checklist](docs/IPHONE_TEST_CHECKLIST.md)).
- Testing with a real Fitbit Air account; Google Health data shapes are still unverified.
- The Stage 7 five-user beta ([protocol](docs/USER_TEST_PROTOCOL.md)).
- Open security items from the QA review: secure storage on the device, export scope and the default display name (see the technical report, "Known risks and planned fixes").
- Real figures in the cost report.

The Play tab (daily rings, points, streaks, Ozzie the running buddy, and a weekly friends league with invites and high-fives) is optional and not part of the required MVP. Challenges and push notifications come later.

## Layout
```
app/        Flutter app (Android and iOS)
supabase/   Postgres migrations and Edge Functions
docs/       Plan, architecture, report, guides, screenshots
```

## Run the app
### Demo mode (no backend, no device)
`DEMO_MODE=true` opens the app full of built-in sample data: Today, Trends, Coach, Settings and workout suggestions. Nothing is sent to a server, every screen shows a "Demo data" label, and export and delete are disabled.
```
cd app
flutter run -d chrome --dart-define=DEMO_MODE=true
flutter build web --dart-define=DEMO_MODE=true --release   # output in app/build/web
```
Without the flag the app behaves as before.

Requires Flutter (stable channel).
```
cd app
flutter run --dart-define-from-file=../.env.json
```
Without `.env.json` the app still runs as an offline shell.

## Web demo
A demo build on sample data (no sign-in) is deployed to GitHub Pages on every push to `main`:
https://houzcetin.github.io/wearable-health-companion/

Run the same build locally:
```
cd app
flutter run -d chrome --dart-define=DEMO_MODE=true
```

## Continuous integration
`.github/workflows/ci.yml` runs on every pull request and push to `main`: `flutter analyze` and `flutter test` (Flutter 3.50.0), the workout tests on Chrome, and the Deno tests and type checks for the Edge Functions. It uses no secrets. To run the same checks locally, see `app/lib/features/workouts/README.md` and `supabase/functions/README.md`.

## Configuration
Copy `.env.example` to `.env` and fill in the values. Create `.env.json` for the app as described in `.env.example`. Never commit either file.

## Docs
- [Handoff: state, backlog, decisions and gotchas](docs/HANDOFF.md)
- [Plan and roadmap](docs/PLAN.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Google Health API notes](docs/API_NOTES.md)
- [Setup: project IDs and console steps](docs/SETUP.md)
- [Technical report](docs/TECHNICAL_REPORT.md) and [cost report](docs/COST_REPORT.md)
- [Coach evaluation](docs/COACH_EVAL.md)
- [User guide](docs/USER_GUIDE.md), [iPhone test checklist](docs/IPHONE_TEST_CHECKLIST.md), [user test protocol](docs/USER_TEST_PROTOCOL.md)
- [Screenshots](docs/screenshots/README.md), including [demo mode on the web](docs/screenshots/README.md#demo-mode)

## Rules we follow
- Team members: Oğuz Çetin and Aleksandr Gordeev. The first app shell, schema and architecture come from Aleksandr's `algordeev/health-app`. Nothing is copied from other teams.
- Store daily aggregates only, never raw streams. Encrypt tokens.
- Wellness wording only: no diagnosis, no medical claims.
- Explicit consent, a privacy notice and a delete option (KVKK).

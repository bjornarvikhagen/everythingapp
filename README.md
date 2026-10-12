# The Everything App

A modular SwiftUI dashboard for your life: portfolio, training, food, body weight, energy, sleep and steps, with Luna (an LLM) writing a daily markets greeting, a markets briefing and a weekly review, and a "log anything" box that turns free text or a photo into structured entries.

Requires Xcode 26 and iOS 18+. Copy `Config/Secrets.example.xcconfig` to `Config/Secrets.xcconfig` (git-ignored), fill it in, open `EverythingApp.xcodeproj` and run.

## Layout

```
EverythingApp/
  App/          entry point, root view (splash → dashboard), preview helpers
  Core/
    Theme, Components, Formatters   design system
    Modules/    DashboardModule, ModuleRegistry, DashboardLayout (order + visibility),
                BriefingContext
    Entries/    models, EntryStore (SwiftData), EntryRecord, Backup, sample data
    AI/         OpenAIClient, StructuringService (OpenAI + offline mock), LocalDateTime
    Energy/     EnergyEstimator, ProfileStore, GoalsStore
    Health/     HealthStore (steps, sleep, Apple Watch energy, runs, heart rate)
    Training/   TrainingStore, RunHistory, TrainingLoad, TrainingCalendar, TrainingPlan,
                ExerciseHistory, LiftWins, StrengthCoach
    Markets/    MarketStore (ticker tape prices)
    News/       FTNews (Financial Times RSS)
  Features/     Dashboard, Capture (log screen, photo, Siri intent), Car (3D model),
                Entries (rows, editor, AI edit), Luna (greeting, briefing, weekly review),
                Settings, Share (workout cards), Splash
  Modules/      one folder per dashboard module
  Resources/    asset catalog, Models/sports-car.usdz, Video/car-turntable.mp4
Config/         App.xcconfig, Info.plist, entitlements, Secrets template
Design/         source SVGs for the car artwork
```

## Architecture

- `AppModel` owns every store, wires them together and coordinates refreshing (launch, foreground, pull-to-refresh). New stores are added there and to `appEnvironment(_:)`; views read them with `@Environment`.
- `EntryStore` is the log (SwiftData). `TrainingStore` holds derived run and exercise history, rebuilt only when entries or Health runs change.
- Each module supplies its own lines for Luna through `ModuleBriefing` (daily greeting and weekly review), so Luna's code doesn't depend on module internals.
- Goals (calories, macros, steps, weekly km) live in `GoalsStore`, set in Settings → Goals. Strength goals live there too but are set per exercise under Workouts.
- Small state (goals, profile, layout, Luna's memory, the plan) is JSON in UserDefaults via `UserDefaults.decoded` / `setEncoded`.

## Adding a module

1. Create `Modules/<Name>/<Name>Module.swift` with a card view and a detail view.
2. Expose `static let module = DashboardModule(id:title:subtitle:icon:tint:size:section:briefing:card:detail:)`. `size` is `.wide`, `.small` (two per row) or `.tile` (three per row, one stat); `section` is Training, Today, Money or Week.
3. Add it to `ModuleRegistry.all`.

It then shows on the dashboard under its section and as a toggle in Settings, where modules can be reordered within a section or long-pressed to move to another section. Existing layouts get new modules appended.

## Logging

- **In the app:** "Log anything" accepts text and/or a photo (camera or library). The LLM returns typed entries (workout, meal, weight, note) with dates resolved from phrases like "tuesday last week at 18:00". Review, adjust the date, save.
- **Siri, Shortcuts, Action Button:** the "Log anything" App Shortcut ("Log in Everything App") asks what to log and saves it without opening the app.
- **Sessions in pieces:** a workout logged within an hour of another is added to that session (exercise by exercise at the gym). The review step says so and offers "Keep separate". The AI then retitles the session to cover all of it, unless you named it yourself.
- **Editing:** tap an entry on a detail screen to edit it; long-press for Edit / Delete. Workouts can also be changed with a prompt ("rows were 36 kg, add 3x8 dips"): the editor shows what would change, and you accept or reject it.
- **Sharing:** tap a workout and use the share button (or long-press → Share) for a P&L-style card (big number, change vs last comparable session, trend, records) as an image.

## Lifting

- **Wins** (`LiftWin`): weight, est. 1RM, rep and volume PRs per exercise, plate milestones on barbell lifts (1 plate = 60 kg … 4 = 180 kg), rep milestones on bodyweight moves, biggest session and all-time tonnage. The first session of an exercise is its baseline, not a record. Shown on capture review, the Workouts card and detail, share cards and to Luna.
- **Next session** (`StrengthCoach`): heavy work (≤ 5 reps) adds weight at the same reps; otherwise double progression (add reps up to the top of the range, then add weight and drop to its bottom); three sessions without progress suggest a 10 % deload.
- **Strength goals**: per exercise, e.g. 85 kg × 5 by a date. Suggestions follow your own est. 1RM trend (kept to 0.5–2 % a week, 1 % without enough history) and snap to the next plate milestone when it's within reach. Progress runs from where you stood when the goal was set.

## Data

Entries are stored with SwiftData (`EntryRecord`, payload as JSON so models evolve without migrations). The schema is CloudKit-compatible:

- **Backup:** Settings → Data → Export backup writes one JSON file (entries, profile and goals), e.g. to iCloud Drive. Import merges by id.
- **iCloud sync:** set `ICLOUD_SYNC = YES` (App.xcconfig or Secrets.xcconfig) to sign with `Config/EverythingApp-iCloud.entitlements`. Needs a paid Apple Developer account; free Personal Teams can't sign iCloud.

## Luna

- **Greeting** (dashboard header, two-line preview): general, markets-led, from FT top and markets headlines. Rewritten hourly, after logging, or on pull-to-refresh.
- **Markets briefing** (tap the preview): one or two FT market stories retold in Luna's words, with links.
- **Weekly review** (module): leads with running (and the plan, if any), then training and lifting wins, strength goals, weight, energy balance, sleep, steps and portfolio for the week; optional Sunday 19:00 reminder in Settings.

## Energy

Settings → Profile holds sex, age and height; weight comes from the latest weigh-in. On days with Apple Watch data the Energy & food module uses Health's measured resting and active energy; otherwise it estimates (Mifflin–St Jeor resting, MET-based workouts, ~0.5 kcal/kg/km for steps, without double counting logged runs).

## Portfolio and markets

- `PortfolioClient` reads pfmanager's `/api/state` (basic auth, `PFMANAGER_*` settings). The last snapshot is cached.
- The ticker tape uses Yahoo Finance's public chart endpoint; edit `MarketStore.watchlist` to change symbols.

## Apple Health

Health data (steps, sleep, Watch energy, runs and heart rate) is read-only; steps and energy cover the last 14 days so the weekly review has the whole previous week. The simulator's Health app is empty: in debug builds, Settings → Apple Health → "Add sample Health data" writes a week of samples.

## Secrets

The OpenAI key and pfmanager login are injected into Info.plist at build time, so they're inside the app binary. Fine for a personal build; route through your own backend before distributing.

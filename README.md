# The Everything App

A modular SwiftUI dashboard for your life: portfolio, weight, training, food, sleep and more, plus a "log anything" box that turns free text into structured entries.

Open `EverythingApp.xcodeproj` in Xcode 26 and run on an iPhone simulator (iOS 17+).

## Layout

```
EverythingApp/
  App/            entry point, root view (splash → dashboard), preview helpers
  Core/
    Theme.swift, Components.swift, Formatters.swift   design system
    Modules/      DashboardModule, ModuleRegistry, DashboardLayout (order + visibility, persisted)
    Entries/      typed models (Workout, Meal, …), EntryStore, sample data
    AI/           StructuringService protocol + offline mock
  Features/       Dashboard, Capture (log anything), Settings, Splash, shared entry views
  Modules/        one folder per dashboard module
  Resources/      asset catalog (splash car, app icon, colours)
```

## Adding a module

1. Create `Modules/<Name>/<Name>Module.swift` with a card view and a detail view.
2. Expose `static let module = DashboardModule(id:title:subtitle:icon:tint:size:card:detail:)`.
3. Add it to `ModuleRegistry.all`.

It then shows up on the dashboard and as a toggle in Settings. Existing users get it appended to their layout.

## Data

Logged entries are stored on-device with SwiftData (`Core/Entries/EntryRecord.swift`). Each entry's typed payload is saved as JSON, so changing `Workout`, `Meal` etc. needs no database migration. Tap an entry in a detail screen to edit it (date, exercises, sets, food…); long-press for Edit / Delete. Sample data (`SampleData.swift`) is only used by SwiftUI previews.

## Portfolio

`Modules/Portfolio/PortfolioClient.swift` reads `/api/state` from pfmanager (HTTP basic auth). Set these in `Config/Secrets.xcconfig`:

```
PFMANAGER_HOST = pfmanager-bjornar.fly.dev
PFMANAGER_USER = …
PFMANAGER_PASSWORD = …
```

Only the host goes in the setting, because xcconfig treats `//` as a comment. The last snapshot is cached, so the card shows a value instantly on launch. It then refreshes on launch, when the app returns to the foreground, on pull-to-refresh, and when the detail screen opens.

## Energy

Settings → Profile holds sex, age and height; weight comes from the latest weigh-in, with a fallback in the profile. `Core/Energy/EnergyEstimator.swift` estimates resting burn with Mifflin–St Jeor, workouts with activity METs (runs, rides and walks scaled by speed; strength time estimated from sets × reps), and steps at about 0.5 kcal/kg/km. Logged runs and walks aren't counted again as steps. The Energy module shows burned vs eaten, and workout cards show a kcal estimate.

## Apple Health

`Core/Health/HealthStore.swift` reads 7 days of steps and sleep with HealthKit (read-only). The Steps and Sleep modules show a connect prompt until access is granted, and data refreshes on launch, when the app returns to the foreground, and on pull-to-refresh.

The simulator's Health app starts empty. In debug builds, Settings → Apple Health → "Add sample Health data" writes a week of steps and sleep.

To run on a real iPhone, pick your team under Signing & Capabilities. The HealthKit entitlement is already in `Config/EverythingApp.entitlements`.

## LLM structuring

The capture screen only talks to `StructuringService`. `OpenAIStructuringService` calls the OpenAI Responses API with a strict JSON schema, so replies always decode into typed entries. The model is set in `Config/App.xcconfig` (`OPENAI_MODEL`, default `gpt-6-luna`).

The key goes in `Config/Secrets.xcconfig`, which is git-ignored:

```
OPENAI_API_KEY = sk-...
```

Without a key, the app falls back to `MockStructuringService`, a regex stand-in that works offline. Settings shows which provider is active.

The key is embedded in the app's Info.plist. That's fine for a personal build, but for anything you distribute, route requests through your own backend instead.

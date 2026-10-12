# CLAUDE.md

Read README.md for layout and architecture. This file is what the code can't tell you:
who uses the app, the rules features must keep, and where they collide.

## The user's real setup

One user. Check every change against this, not against an idealised user:

- **No Apple Watch.** iPhone only. The iPhone writes its own steps *and* resting/active
  energy to Health, from motion alone, which misses gym work. Only samples whose device
  model is `Watch` count as measured energy (`HealthStore.watchModel`).
- Lifts, and runs on a **treadmill**. The phone is sometimes in a pocket (Health counts
  the run as steps), sometimes on the console (it doesn't).
- Logs gym sessions **in pieces**, exercise by exercise, so sessions grow through the
  within-the-hour append. The first piece's AI title must not stick.
- Logs mostly through the capture screen with OpenAI; also Siri. Sometimes logs after
  the fact ("ran 5k this morning").

## Product rules

1. **Never overwrite what the user typed.** User-set values win over AI or derived ones
   (e.g. `Workout.titleIsCustom`). Rename, merge or recompute only what the app made.
2. **Automatic behaviour is visible and undoable.** When the app merges, renames,
   estimates, infers or drops something, the UI says so at that moment (e.g.
   `SessionNotice` in capture: "Adds to … · then retitled", with "Keep separate").
3. **One number per concept, the same everywhere.** A workout's kcal is *active* kcal
   (resting minutes taken out) in the log, share card, Luna and the day's Training.
   kcal are truncated with `Int(_)` everywhere, so equal numbers read equal.
4. **Show the working.** Estimates come with how they were made, built from the same
   parts that are counted (`EnergyEstimator.WorkoutEstimate.parts`, `DayEnergy` working
   fields → `Modules/Energy/EnergyWorking.swift`). Never compute a number twice in two
   places; add the detail to the estimator and format it in the view.
5. **Estimates are labelled as estimates**; measured values say what measured them.

## Checklist for any feature or fix

Before calling it done, walk it through:

- Logged in pieces (append within the hour), and two pieces in one save
- Edited afterwards: editor, Edit with AI, date changed, deleted
- Logged through Siri (`LogIntent`), not just the capture screen
- Back-dated, logged after the fact, logged for an earlier day
- No Apple Watch / no Health / Health with no step detail for that time
- No OpenAI key (offline `MockStructuringService`) and the AI call failing
- Today (partial day) vs a past day; older than the Health history
- Old saved data: new model fields must be optional so existing entries still decode
- Every place that shows the same number (grep for it) still agrees

Then: write the bug or behaviour as a test first, fix, run the whole suite.

## Where features meet (read before changing)

- `App/AppModel.swift` — refresh fan-out; every entry change rebuilds training, extends
  Health history, may auto-rework the plan, refreshes Luna (an LLM call).
- `Core/Entries/EntryStore.swift`, `Models.swift` — session append, retitling,
  `keepingIDs`, derived lists.
- `Features/Capture/CaptureView.swift` + `LogIntent.swift` — two capture paths; keep their
  date, merge and retitle behaviour the same.
- `Core/AI/OpenAIStructuringService.swift` — everything the model is told to infer.
- `Core/Energy/EnergyEstimator.swift` + `Core/Health/HealthStore.swift` — estimate vs
  Watch, step/run overlap, history window.
- `Core/Training/RunHistory.swift` — logged + Health run merge; feeds Running, Plan,
  load, records, share card, Luna.
- `TrainingCalendar` (Monday weeks) vs `WeeklyReviewStore` (`Calendar.current` weeks):
  two definitions of a week.

## Known gaps (not yet surfaced or fixed)

- A treadmill run logged by time only (no distance) is dropped from running stats and
  the plan (`RunHistory`), though it still counts for energy.
- Logged runs merged with Health runs don't say so; editing the logged distance has no
  visible effect.
- If the database fails to open, the app runs in memory and silently doesn't save.
- Plan auto-rework retries on every log while the AI fails; Luna refreshes (an LLM call)
  on every add/delete.
- Siri appends to sessions with no way to keep a log separate.
- Changing text/photo/kind after structuring silently discards the drafts' edits.
- Editor drops rows with empty names on save; invalid numbers become 0 or keep the old value.

## Build and test

```sh
xcodebuild -project EverythingApp.xcodeproj -scheme EverythingApp \
  -destination 'generic/platform=iOS Simulator' build
SIM=$(xcrun simctl list devices available | grep -m1 -oE 'iPhone[^(]+\(([0-9A-F-]{36})\)' | grep -oE '[0-9A-F-]{36}')
xcodebuild -project EverythingApp.xcodeproj -scheme EverythingApp -destination "id=$SIM" \
  -only-testing:EverythingAppTests test
```

- Tests use Swift Testing (`@Suite`, `@Test`, `#expect`); builders in `TestSupport.swift`.
- **Real data:** put a backup export at `RealData/backup.json` (git-ignored) and the
  "Real data" suite checks invariants against it and writes `RealData/report.txt`.
- The project uses synchronized folders: new files are picked up without editing the
  project file. Default actor isolation is MainActor; model types are `nonisolated`.
- To look at a view without the simulator UI, render it with `ImageRenderer` from a
  throwaway test and read the PNG.

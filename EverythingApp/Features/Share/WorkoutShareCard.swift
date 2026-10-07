import SwiftUI

/// What a workout's share card shows, worked out from the log so the card itself is a
/// plain view that `ImageRenderer` can draw without the app's environment.
struct WorkoutShareSummary {
    struct Stat: Hashable {
        let label: String
        let value: String
    }

    struct Row: Hashable {
        let name: String
        let detail: String
    }

    /// A lifting win (gold) or a running record (running orange).
    struct Record: Hashable {
        let text: String
        let icon: String
        let tint: Color
    }

    var title: String
    var date: Date
    var icon: String
    /// The big number: volume lifted, or distance for cardio.
    var hero: String
    var heroLabel: String
    /// Against the last comparable session, as a fraction: 0.084 → "+8.4 %".
    var change: Double?
    /// The hero metric over recent comparable sessions, oldest first, ending with this one.
    var trend: [Double]
    var stats: [Stat]
    var rows: [Row]
    var records: [Record]

    init(entry: LogEntry, workout: Workout, entries: [LogEntry], training: TrainingStore, estimator: EnergyEstimator?) {
        title = workout.title ?? (workout.exercises.isEmpty ? workout.cardio.first?.activity.label ?? "Workout" : "Workout")
        date = entry.date
        icon = workout.exercises.isEmpty ? workout.cardio.first?.activity.icon ?? "figure.mixed.cardio" : "figure.strengthtraining.traditional"

        // Earlier workouts, newest first.
        let earlier = entries.compactMap { other -> Workout? in
            guard other.id != entry.id, other.date < entry.date, case .workout(let w) = other.payload else { return nil }
            return w
        }

        let distance = workout.cardio.compactMap(\.distanceKm).reduce(0, +)
        if workout.totalVolumeKg > 0 {
            hero = Fmt.kg(workout.totalVolumeKg)
            heroLabel = "Volume lifted"
            // Comparable: earlier sessions that share an exercise.
            let keys = Set(workout.exercises.map { ExerciseHistory.key(for: $0.name) })
            let comparable = earlier.filter { w in
                w.totalVolumeKg > 0 && w.exercises.contains { keys.contains(ExerciseHistory.key(for: $0.name)) }
            }
            trend = Self.trend(workout.totalVolumeKg, comparable.map(\.totalVolumeKg))
        } else if distance > 0, let activity = workout.cardio.first(where: { $0.distanceKm != nil })?.activity {
            hero = Fmt.km(distance)
            heroLabel = "\(activity.label) distance"
            let comparable = earlier.compactMap { w -> Double? in
                let km = w.cardio.filter { $0.activity == activity }.compactMap(\.distanceKm).reduce(0, +)
                return km > 0 ? km : nil
            }
            trend = Self.trend(distance, comparable)
        } else {
            let minutes = estimator?.estimate(workout).minutes ?? workout.cardio.compactMap(\.duration).reduce(0, +) / 60
            hero = minutes > 0 ? Fmt.duration(minutes * 60) : "\(workout.exercises.count + workout.cardio.count)"
            heroLabel = minutes > 0 ? "Time" : "Exercises"
            trend = []
        }
        if trend.count >= 2, let previous = trend.dropLast().last, previous > 0 {
            change = (trend[trend.count - 1] - previous) / previous
        }

        stats = Self.stats(workout, estimator: estimator)
        rows = workout.exercises.map {
            Row(name: $0.name, detail: "\($0.sets) × \($0.reps)  \($0.loadText)")
        } + workout.cardio.map { session in
            Row(name: session.activity.label, detail: [
                session.distanceKm.map(Fmt.km),
                session.duration.map(Fmt.duration),
                session.activity == .run ? session.paceSecondsPerKm.map(Fmt.pace) : nil,
            ].compactMap { $0 }.joined(separator: " · "))
        }

        let liftRecords = (training.winsByEntry[entry.id] ?? []).map {
            Record(text: $0.badge, icon: $0.icon, tint: Theme.Tint.win)
        }
        let runRecords = training.runs.runs
            .filter { $0.loggedEntry?.id == entry.id }
            .flatMap(\.records)
            .map { Record(text: $0.badge, icon: "trophy.fill", tint: Theme.Tint.running) }
        records = liftRecords + runRecords
    }

    /// Up to the last 7 earlier values, then this one; oldest first.
    private static func trend(_ value: Double, _ earlierNewestFirst: [Double]) -> [Double] {
        Array(earlierNewestFirst.prefix(7).reversed()) + [value]
    }

    private static func stats(_ workout: Workout, estimator: EnergyEstimator?) -> [Stat] {
        var stats: [Stat] = []
        if !workout.exercises.isEmpty {
            stats.append(Stat(label: "Sets", value: "\(workout.exercises.reduce(0) { $0 + $1.sets })"))
            stats.append(Stat(label: "Reps", value: Fmt.number(workout.exercises.reduce(0) { $0 + $1.sets * $1.reps })))
        }
        let duration = workout.cardio.compactMap(\.duration).reduce(0, +)
        if workout.exercises.isEmpty, duration > 0 {
            stats.append(Stat(label: "Time", value: Fmt.duration(duration)))
        }
        if workout.exercises.isEmpty, workout.cardio.count == 1, let session = workout.cardio.first {
            if session.activity == .run, let pace = session.paceSecondsPerKm {
                stats.append(Stat(label: "Pace", value: Fmt.pace(pace)))
            }
            if let hr = session.avgHeartRate {
                stats.append(Stat(label: "Avg HR", value: "\(hr) bpm"))
            }
        }
        if let estimator {
            stats.append(Stat(label: "Energy", value: "\(Fmt.number(Int(estimator.estimate(workout).kcal))) kcal"))
        }
        return Array(stats.prefix(3))
    }
}

/// A workout as a shareable card, in the style of a trading P&L card: one big number,
/// how it moved since last time, the trend, then the detail. 360 pt wide (1080 px at 3x);
/// 4:5 for up to five activities, then a row taller for each one after, up to ten.
struct WorkoutShareCard: View {
    let summary: WorkoutShareSummary

    static let width: CGFloat = 360
    private static let baseHeight: CGFloat = 450
    /// Rows the base height holds, how tall each one after that is, and the most shown.
    private static let baseRows = 5
    private static let rowHeight: CGFloat = 22
    private static let maxRows = 10

    /// Taller for longer sessions, so every activity up to `maxRows` shows.
    static func height(for summary: WorkoutShareSummary) -> CGFloat {
        let lines = min(summary.rows.count, maxRows) + (summary.rows.count > maxRows ? 1 : 0)
        return baseHeight + rowHeight * CGFloat(max(0, lines - baseRows))
    }

    private let tint = Theme.Tint.workouts

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, 26)

            Label(summary.title.uppercased(), systemImage: summary.icon)
                .font(.system(size: 13, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(tint)
                .lineLimit(1)

            Text(summary.hero)
                .font(.system(size: 54, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, 4)

            HStack(spacing: 8) {
                Text(summary.heroLabel)
                    .foregroundStyle(Theme.textSecondary)
                if let change = summary.change {
                    changePill(change)
                }
            }
            .font(.system(size: 13, weight: .medium))

            if summary.trend.count >= 2 {
                Sparkline(values: summary.trend, tint: changeColor)
                    .frame(height: 54)
                    .padding(.top, 14)
            }

            Spacer(minLength: 14)

            if !summary.stats.isEmpty {
                stats
                    .padding(.bottom, 14)
            }
            rows
            if !summary.records.isEmpty {
                records
                    .padding(.top, 12)
            }
        }
        .padding(24)
        .frame(width: Self.width, height: Self.height(for: summary), alignment: .topLeading)
        .background(background)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private var changeColor: Color {
        guard let change = summary.change else { return tint }
        return change >= 0 ? Theme.positive : Theme.negative
    }

    private var header: some View {
        HStack {
            HStack(spacing: 8) {
                Capsule()
                    .fill(Theme.glow)
                    .frame(width: 18, height: 3)
                    .shadow(color: Theme.glow, radius: 4)
                Text("THE EVERYTHING APP")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(3)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            Text(summary.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private func changePill(_ change: Double) -> some View {
        HStack(spacing: 3) {
            Image(systemName: change >= 0 ? "arrow.up.right" : "arrow.down.right")
            Text("\(change.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always()))) vs last")
        }
        .font(.system(size: 12, weight: .bold))
        .monospacedDigit()
        .foregroundStyle(changeColor)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(changeColor.opacity(0.14)))
    }

    private var stats: some View {
        HStack(spacing: 0) {
            ForEach(summary.stats, id: \.self) { stat in
                VStack(alignment: .leading, spacing: 2) {
                    Text(stat.label.uppercased())
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(Theme.textTertiary)
                    Text(stat.value)
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(summary.rows.prefix(Self.maxRows), id: \.self) { row in
                HStack {
                    Text(row.name)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(row.detail)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                }
            }
            if summary.rows.count > Self.maxRows {
                Text("+ \(summary.rows.count - Self.maxRows) more")
                    .foregroundStyle(Theme.textTertiary)
            }
        }
        .font(.system(size: 13))
        .padding(.top, 12)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        }
    }

    /// As many record badges as fit on one line, uncut.
    private var records: some View {
        ViewThatFits(in: .horizontal) {
            ForEach((1...max(summary.records.count, 1)).reversed(), id: \.self) { count in
                HStack(spacing: 6) {
                    ForEach(summary.records.prefix(count), id: \.self) { record in
                        Label(record.text, systemImage: record.icon)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(record.tint)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(record.tint.opacity(0.14)))
                    }
                }
            }
        }
    }

    /// Near-black, lit from the top corner in the workout colour, with a faint chart grid.
    private var background: some View {
        ZStack {
            Color.black
            RadialGradient(colors: [tint.opacity(0.32), .clear], center: .topTrailing, startRadius: 0, endRadius: 340)
            RadialGradient(colors: [changeColor.opacity(0.12), .clear], center: .bottomLeading, startRadius: 0, endRadius: 300)
            Image(systemName: summary.icon)
                .font(.system(size: 200, weight: .bold))
                .foregroundStyle(tint.opacity(0.05))
                .offset(x: 90, y: -10)
            Canvas { context, size in
                var grid = Path()
                for x in stride(from: 0, through: size.width, by: 30) {
                    grid.move(to: CGPoint(x: x, y: 0))
                    grid.addLine(to: CGPoint(x: x, y: size.height))
                }
                for y in stride(from: 0, through: size.height, by: 30) {
                    grid.move(to: CGPoint(x: 0, y: y))
                    grid.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(grid, with: .color(.white.opacity(0.025)), lineWidth: 0.5)
            }
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
        }
    }
}

/// Preview of the card with a share button. The image is rendered once, on appear.
struct WorkoutShareSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(EntryStore.self) private var store
    @Environment(TrainingStore.self) private var training
    @Environment(ProfileStore.self) private var profile
    let entry: LogEntry

    @State private var image: Image?

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if let summary {
                    // Long sessions make a tall card: shrink the preview to fit, not the image.
                    GeometryReader { geo in
                        let size = CGSize(width: WorkoutShareCard.width, height: WorkoutShareCard.height(for: summary))
                        let scale = min(1, geo.size.width / size.width, geo.size.height / size.height)
                        WorkoutShareCard(summary: summary)
                            .shadow(color: Theme.Tint.workouts.opacity(0.15), radius: 30)
                            .scaleEffect(scale, anchor: .top)
                            .frame(width: geo.size.width, height: size.height * scale, alignment: .top)
                    }
                    .onAppear { render(summary) }
                    if let image {
                        ShareLink(item: image, preview: SharePreview(summary.title, image: image)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                }
            }
            .padding(Theme.gutter)
            .padding(.top, 8)
            .background(AppBackground())
            .navigationTitle("Share workout")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationBackground(Theme.background)
    }

    private var summary: WorkoutShareSummary? {
        guard case .workout(let workout) = entry.payload else { return nil }
        return WorkoutShareSummary(
            entry: entry, workout: workout, entries: store.entries,
            training: training, estimator: profile.estimator(using: store)
        )
    }

    private func render(_ summary: WorkoutShareSummary) {
        let renderer = ImageRenderer(content: WorkoutShareCard(summary: summary))
        renderer.scale = 3
        renderer.isOpaque = false
        image = renderer.uiImage.map { Image(uiImage: $0) }
    }
}

#Preview {
    WorkoutShareSheet(entry: EntryStore.sample().nonRunWorkouts[0].entry)
        .previewEnvironment()
}

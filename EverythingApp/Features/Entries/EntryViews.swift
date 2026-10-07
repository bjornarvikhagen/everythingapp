import SwiftUI

// Shared renderings of logged entries, used by the capture preview and by modules.

extension EntryPayload {
    var title: String {
        switch self {
        case .workout(let w): w.title ?? "Workout"
        case .meal(let m): m.name ?? "Meal"
        case .weight: "Weigh-in"
        case .note: "Note"
        }
    }

    var detail: String {
        switch self {
        case .workout(let w): w.summary
        case .meal(let m): "\(Fmt.number(m.kcal)) kcal · \(m.items.map(\.name).joined(separator: ", "))"
        case .weight(let kg): Fmt.kg(kg)
        case .note(let text): text
        }
    }

    var tint: Color {
        switch self {
        case .workout: Theme.Tint.workouts
        case .meal: Theme.Tint.nutrition
        case .weight: Theme.Tint.weight
        case .note: Theme.Tint.log
        }
    }
}

extension View {
    /// Tap to edit a logged entry; long-press for Edit / Delete.
    func editable(_ entry: LogEntry) -> some View {
        modifier(EditableEntry(entry: entry))
    }
}

private struct EditableEntry: ViewModifier {
    @Environment(EntryStore.self) private var store
    let entry: LogEntry
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable {
        case edit, prompt, share
        var id: String { rawValue }
    }

    private var isWorkout: Bool {
        if case .workout = entry.payload { true } else { false }
    }

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .onTapGesture { sheet = .edit }
            .contextMenu {
                Button {
                    sheet = .edit
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                if isWorkout {
                    Button {
                        sheet = .prompt
                    } label: {
                        Label("Edit with AI", systemImage: "sparkles")
                    }
                    Button {
                        sheet = .share
                    } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                }
                Button(role: .destructive) {
                    withAnimation { store.remove(entry) }
                } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
            .sheet(item: $sheet) { sheet in
                switch sheet {
                case .edit: EntryEditor(entry: entry)
                case .prompt: EntryEditor(entry: entry, startWithPrompt: true)
                case .share: WorkoutShareSheet(entry: entry)
                }
            }
    }
}

struct EntryRow: View {
    let entry: LogEntry
    /// Show only the time, for lists already grouped by day.
    var timeOnly = false

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemName: entry.payload.kind.icon, tint: entry.payload.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.payload.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text(entry.payload.detail)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(timeOnly || Calendar.current.isDateInToday(entry.date) ? Fmt.time(entry.date) : Fmt.day(entry.date))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(Theme.textTertiary)
        }
    }
}

struct WorkoutSummaryView: View {
    @Environment(ProfileStore.self) private var profile
    @Environment(EntryStore.self) private var store
    let workout: Workout

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(workout.exercises) { exercise in
                HStack(spacing: 10) {
                    Text(exercise.name)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(exercise.sets) × \(exercise.reps)")
                        .foregroundStyle(Theme.textSecondary)
                    Text(exercise.weightKg.map(Fmt.kg) ?? "BW")
                        .foregroundStyle(Theme.textPrimary)
                        .frame(minWidth: 56, alignment: .trailing)
                }
                .font(.subheadline)
                .monospacedDigit()
            }

            if !workout.exercises.isEmpty && !workout.cardio.isEmpty {
                Divider().overlay(Color.white.opacity(0.08))
            }

            ForEach(workout.cardio) { session in
                HStack(spacing: 10) {
                    Image(systemName: session.activity.icon)
                        .foregroundStyle(Theme.Tint.workouts)
                    Text(session.activity.label).foregroundStyle(Theme.textPrimary)
                    Spacer(minLength: 8)
                    if let km = session.distanceKm {
                        Text(Fmt.km(km)).foregroundStyle(Theme.textPrimary)
                    }
                    if let duration = session.duration {
                        Text(Fmt.duration(duration)).foregroundStyle(Theme.textSecondary)
                    }
                }
                .font(.subheadline)
                .monospacedDigit()
                let details = Self.details(session)
                if !details.isEmpty {
                    Text(details)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            if !footer.isEmpty {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    /// "≈ 640 kcal · Volume 1 160 kg"
    private var footer: String {
        var parts: [String] = []
        if let estimator = profile.estimator(using: store) {
            parts.append("≈ \(Fmt.number(Int(estimator.estimate(workout).kcal))) kcal")
        }
        if workout.totalVolumeKg > 0 {
            parts.append("Volume \(Fmt.kg(workout.totalVolumeKg))")
        }
        return parts.joined(separator: " · ")
    }

    /// "Tempo · 4:48 /km · avg 158 bpm · ↑ 85 m · RPE 6"
    static func details(_ session: CardioEntry) -> String {
        var parts: [String] = []
        if let type = session.runType { parts.append(type.label) }
        if let pace = session.paceSecondsPerKm { parts.append(Fmt.pace(pace)) }
        if let hr = session.avgHeartRate { parts.append("avg \(hr) bpm") }
        if let max = session.maxHeartRate { parts.append("max \(max)") }
        if let up = session.elevationGainM { parts.append("↑ \(Int(up)) m") }
        if let feel = Fmt.feel(effort: session.effort, painLevel: session.painLevel, painArea: session.painArea) { parts.append(feel) }
        return parts.joined(separator: " · ")
    }
}

struct MealSummaryView: View {
    let meal: Meal

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(meal.items) { item in
                HStack(spacing: 10) {
                    Text(item.name).foregroundStyle(Theme.textPrimary).lineLimit(1)
                    if let quantity = item.quantity {
                        Text(quantity).foregroundStyle(Theme.textTertiary)
                    }
                    Spacer(minLength: 8)
                    Text("\(item.kcal) kcal").foregroundStyle(Theme.textSecondary)
                }
                .font(.subheadline)
                .monospacedDigit()
            }
            Divider().overlay(Color.white.opacity(0.08))
            HStack {
                Text("\(Fmt.number(meal.kcal)) kcal").fontWeight(.semibold).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text("P \(Int(meal.proteinG))g  C \(Int(meal.carbsG))g  F \(Int(meal.fatG))g")
                    .foregroundStyle(Theme.textSecondary)
            }
            .font(.caption)
            .monospacedDigit()
        }
    }
}

/// Card shown in the capture review step for each structured result. Pass `date` to
/// show an editable "When" row.
struct EntryPreviewCard: View {
    let payload: EntryPayload
    var date: Binding<Date>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                IconTile(systemName: payload.kind.icon, tint: payload.tint, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(payload.kind.label.uppercased())
                        .font(.caption2.weight(.semibold))
                        .tracking(1.2)
                        .foregroundStyle(payload.tint)
                    Text(payload.title)
                        .font(.headline)
                        .foregroundStyle(Theme.textPrimary)
                }
            }

            switch payload {
            case .workout(let workout):
                WorkoutSummaryView(workout: workout)
            case .meal(let meal):
                MealSummaryView(meal: meal)
            case .weight(let kg):
                BigValue(text: Fmt.kg(kg))
            case .note(let text):
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }

            if let date {
                Divider().overlay(Theme.hairline)
                HStack {
                    Label("When", systemImage: "calendar")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    DatePicker("When", selection: date, in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
                        .labelsHidden()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

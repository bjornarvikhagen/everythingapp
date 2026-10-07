import SwiftUI

/// "Change with AI" in the workout editor: describe a change ("rows were 36 kg, add 3x8
/// dips"), see what it would change, then accept or reject it.
struct WorkoutPromptSection: View {
    @Environment(\.structuringService) private var service
    let workout: Workout
    var focusOnAppear = false
    /// Called with the revised workout when the user accepts it.
    let onAccept: (Workout) -> Void

    @State private var instruction = ""
    @State private var phase: Phase = .idle
    @FocusState private var focused: Bool
    @State private var didFocus = false

    private enum Phase {
        case idle
        case working
        case proposal(Workout)
        case failed(String)
    }

    var body: some View {
        Section {
            switch phase {
            case .proposal(let revised):
                proposal(revised)
            default:
                prompt
            }
        } header: {
            Label("Change with AI", systemImage: "sparkles")
        } footer: {
            if case .failed(let message) = phase {
                Text(message).foregroundStyle(Theme.negative)
            }
        }
        .listRowBackground(Theme.surface)
        // Form rows re-run onAppear when scrolled back into view; only focus the first time.
        .onAppear {
            if focusOnAppear && !didFocus {
                didFocus = true
                focused = true
            }
        }
    }

    private var prompt: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("e.g. rows were 36 kg, add 3x8 dips", text: $instruction, axis: .vertical)
                .focused($focused)
                .lineLimit(1...4)
            if case .working = phase {
                ProgressView().tint(Theme.glow)
            } else {
                Button(action: revise) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Theme.glow)
                }
                .buttonStyle(.borderless)
                .disabled(trimmed.isEmpty)
            }
        }
    }

    @ViewBuilder
    private func proposal(_ revised: Workout) -> some View {
        let changes = WorkoutChanges(from: workout, to: revised)
        Text(instruction)
            .font(.subheadline)
            .foregroundStyle(Theme.textSecondary)
        if changes.lines.isEmpty {
            Text("Nothing to change.")
                .foregroundStyle(Theme.textTertiary)
        } else {
            ForEach(changes.lines) { line in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: line.isAdded ? "plus" : "minus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(line.isAdded ? Theme.positive : Theme.negative)
                        .frame(width: 14)
                    Text(line.text)
                        .strikethrough(!line.isAdded, color: Theme.textTertiary)
                        .foregroundStyle(line.isAdded ? Theme.textPrimary : Theme.textSecondary)
                }
                .font(.subheadline)
                .monospacedDigit()
            }
        }
        HStack(spacing: 12) {
            Button("Reject") {
                withAnimation { phase = .idle }
                focused = true
            }
            .buttonStyle(SecondaryButtonStyle())
            Button {
                onAccept(revised)
            } label: {
                Label("Accept", systemImage: "checkmark")
            }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(changes.lines.isEmpty || (revised.exercises.isEmpty && revised.cardio.isEmpty))
        }
        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
    }

    private var trimmed: String {
        instruction.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func revise() {
        let instruction = trimmed
        guard !instruction.isEmpty else { return }
        focused = false
        phase = .working
        Task {
            do {
                let revised = try await service.revise(workout, instruction: instruction)
                withAnimation { phase = .proposal(revised.keepingIDs(of: workout)) }
            } catch {
                withAnimation { phase = .failed(error.localizedDescription) }
            }
        }
    }
}

/// What a revision changes, one line per exercise or cardio session: removed lines, then
/// added ones. An edited row shows as its old line removed and its new line added.
struct WorkoutChanges {
    struct Line: Identifiable, Hashable {
        let id: Int
        let text: String
        let isAdded: Bool
    }

    let lines: [Line]

    init(from old: Workout, to new: Workout) {
        let before = Self.lines(old)
        let after = Self.lines(new)
        let removed = Self.subtracting(after, from: before)
        let added = Self.subtracting(before, from: after)
        lines = (removed.map { ($0, false) } + added.map { ($0, true) })
            .enumerated()
            .map { Line(id: $0.offset, text: $0.element.0, isAdded: $0.element.1) }
    }

    private static func lines(_ workout: Workout) -> [String] {
        var lines = workout.title.map { ["Title: \($0)"] } ?? []
        lines += workout.exercises.map {
            "\($0.name) \($0.sets) × \($0.reps) · \($0.loadText)"
        }
        lines += workout.cardio.map { session in
            var parts = [session.activity.label]
            if let km = session.distanceKm { parts.append(Fmt.km(km)) }
            if let duration = session.duration { parts.append(Fmt.duration(duration)) }
            let details = session.detailText
            if !details.isEmpty { parts.append(details) }
            return parts.joined(separator: " · ")
        }
        return lines
    }

    /// `lines` minus `other`, one match at a time, so duplicates count.
    private static func subtracting(_ other: [String], from lines: [String]) -> [String] {
        var remaining = other
        return lines.filter { line in
            guard let index = remaining.firstIndex(of: line) else { return true }
            remaining.remove(at: index)
            return false
        }
    }
}

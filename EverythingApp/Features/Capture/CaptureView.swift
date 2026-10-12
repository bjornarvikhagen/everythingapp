import SwiftUI

/// Free-text (and photo) logging: type, dictate or snap anything, let the structuring
/// service turn it into typed entries, review, save.
struct CaptureView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(EntryStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(\.structuringService) private var service

    @State private var text = ""
    @State private var photo: PhotoAttachment?
    @State private var kind: EntryKind
    @State private var phase: Phase = .editing
    @State private var drafts: [Draft] = []
    /// The text the drafts came from; the editor may have changed since.
    @State private var structuredText = ""
    @State private var savedCount = 0
    @FocusState private var editorFocused: Bool
    /// Logging for an earlier day: entries without a date of their own go there.
    private let day: Date?

    init(kind: EntryKind = .auto, day: Date? = nil) {
        _kind = State(initialValue: kind)
        self.day = day.flatMap { Calendar.current.isDateInToday($0) ? nil : $0 }
    }

    private enum Phase: Equatable {
        case editing
        case structuring
        case review
        case failed(String)
    }

    /// A structured entry awaiting review. The date is editable before saving.
    private struct Draft: Identifiable {
        let id = UUID()
        var payload: EntryPayload
        var date: Date
        /// A workout near an earlier one is added to that session unless this is set.
        var separate = false
    }

    private static let examples = [
        "2x10 34kg seated rows\n2x12 20kg lat pulldowns, and i ran 10km in 1h",
        "had 2 eggs, oatmeal and a coffee for breakfast",
        "weighed 82.1 kg this morning",
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    kindPicker
                    editor

                    switch phase {
                    case .editing:
                        examples
                    case .structuring:
                        StructuringIndicator()
                    case .review:
                        let records = newRecords
                        VStack(alignment: .leading, spacing: 10) {
                            SectionLabel(title: "Structured by \(service.name)")
                            if !records.isEmpty {
                                WinsBanner(wins: records)
                            }
                            ForEach($drafts) { $draft in
                                EntryPreviewCard(payload: draft.payload, date: $draft.date)
                                if let session = session(for: draft) {
                                    SessionNotice(session: session, separate: $draft.separate)
                                }
                            }
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    case .failed(let message):
                        Label(message, systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                            .foregroundStyle(Theme.negative)
                    }
                }
                .padding(Theme.gutter)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AppBackground())
            .safeAreaInset(edge: .bottom) { actionBar }
            .navigationTitle(day.map { "Log for \(Fmt.dayInSentence($0))" } ?? "Log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .sensoryFeedback(.success, trigger: savedCount)
        }
        .presentationBackground(Theme.background)
        .onAppear { editorFocused = true }
    }

    // MARK: - Pieces

    private var kindPicker: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(EntryKind.allCases) { option in
                    let selected = option == kind
                    Button {
                        kind = option
                        if phase == .review { phase = .editing }
                    } label: {
                        Label(option.label, systemImage: option.icon)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(selected ? Color.black : Theme.textSecondary)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Capsule().fill(selected ? Color.white : Theme.surface))
                            .overlay(Capsule().strokeBorder(selected ? .clear : Theme.hairline, lineWidth: 1))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("Describe what you did or ate, or snap your plate. Messy is fine.\n\ne.g. 2x10 34kg seated rows, ran 10km in 1h")
                    .foregroundStyle(Theme.textTertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 8)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text)
                .focused($editorFocused)
                .scrollContentBackground(.hidden)
                .foregroundStyle(Theme.textPrimary)
                .frame(minHeight: 170)
                .onChange(of: text) { backToEditing() }
        }
        .font(.body)
        // Photo controls sit in the editor's bottom corner: a thumbnail once attached.
        .overlay(alignment: .bottomTrailing) {
            Group {
                if let photo {
                    PhotoThumbnail(photo: photo) { self.photo = nil }
                } else {
                    PhotoButton(photo: $photo)
                }
            }
            .padding(4)
        }
        .onChange(of: photo) { backToEditing() }
        .card(padding: 12)
    }

    private var examples: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: "Try an example")
            ForEach(Self.examples, id: \.self) { example in
                Button {
                    text = example
                } label: {
                    Text(example.replacingOccurrences(of: "\n", with: " · "))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .capsuleSurface()
                }
                .buttonStyle(PressableStyle())
            }
        }
    }

    private var actionBar: some View {
        Group {
            if phase == .review {
                HStack(spacing: 12) {
                    Button("Edit") {
                        withAnimation { phase = .editing }
                        editorFocused = true
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .frame(width: 110)

                    Button {
                        save()
                    } label: {
                        Label(saveTitle, systemImage: "checkmark")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
            } else {
                Button {
                    structure()
                } label: {
                    Label(phase == .structuring ? "Structuring…" : "Structure with AI", systemImage: "sparkles")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled((trimmedText.isEmpty && photo == nil) || phase == .structuring)
            }
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(
            LinearGradient(colors: [Theme.background.opacity(0), Theme.background], startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        )
    }

    /// Records and milestones the drafts would set: runs against every logged and Health
    /// run, lifts against the whole log.
    private var newRecords: [String] {
        let draftEntries = drafts.map { LogEntry(id: $0.id, date: $0.date, payload: $0.payload) }
        let workouts = draftEntries.compactMap { entry -> Workout? in
            if case .workout(let workout) = entry.payload { workout } else { nil }
        }
        guard !workouts.isEmpty else { return [] }

        let all = store.entries + draftEntries
        let draftRunIDs = Set(workouts.flatMap { $0.cardio.map(\.id.uuidString) })
        let runs = draftRunIDs.isEmpty ? [] : RunHistory(entries: all, healthRuns: health.runs)
            .runs.filter { $0.loggedSessionID.map(draftRunIDs.contains) ?? false }.flatMap(\.records).map(\.badge)

        let draftIDs = Set(draftEntries.map(\.id))
        let lifts = workouts.allSatisfy(\.exercises.isEmpty) ? [] : LiftWin.headlines(
            LiftWin.all(from: all, exercises: ExerciseHistory.all(from: all)).filter { draftIDs.contains($0.entryID) }
        ).map(\.badge)
        return lifts + runs
    }

    /// The logged workout this draft will be added to, if any.
    private func session(for draft: Draft) -> LogEntry? {
        guard case .workout = draft.payload else { return nil }
        return store.workoutSession(near: draft.date)
    }

    private var saveTitle: String {
        if drafts.count == 1, let draft = drafts.first, !draft.separate, session(for: draft) != nil {
            return "Add to session"
        }
        return drafts.count == 1 ? "Save entry" : "Save \(drafts.count) entries"
    }

    // MARK: - Actions

    /// Changing the input after structuring discards the review.
    private func backToEditing() {
        if phase != .structuring { phase = .editing }
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func structure() {
        let input = trimmedText
        let images = photo.map { [$0.jpeg] } ?? []
        guard !input.isEmpty || !images.isEmpty else { return }
        editorFocused = false
        structuredText = input
        withAnimation { phase = .structuring }

        Task {
            do {
                let result = try await service.structure(input, images: images, as: kind)
                // No date in the text means now; a date in the future is capped to now.
                let now = Date.now
                drafts = result.map { Draft(payload: $0.payload, date: Self.date(for: $0.date, on: day, now: now)) }
                withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
                    phase = result.isEmpty ? .failed("Couldn't find anything to log in that.") : .review
                }
            } catch {
                withAnimation { phase = .failed(error.localizedDescription) }
            }
        }
    }

    /// Where an entry lands. Normally its own date, or now. When adding to an earlier day,
    /// anything the structurer put on today ("breakfast" → today 08:00) moves to that day,
    /// keeping its time; no time at all means midday.
    static func date(for structured: Date?, on day: Date?, now: Date) -> Date {
        let calendar = Calendar.current
        guard let day else { return min(structured ?? now, now) }
        guard let structured else { return calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day) ?? day }
        guard calendar.isDate(structured, inSameDayAs: now) else { return min(structured, now) }
        let time = calendar.dateComponents([.hour, .minute], from: structured)
        return calendar.date(bySettingHour: time.hour ?? 12, minute: time.minute ?? 0, second: 0, of: day) ?? day
    }

    private func save() {
        let rawText = structuredText
        let saved = store.log(
            drafts.map { LogEntry(id: $0.id, date: $0.date, rawText: rawText, payload: $0.payload) },
            keepingSeparate: Set(drafts.filter(\.separate).map(\.id))
        )
        if !saved.appended.isEmpty {
            Task { [store, service] in await store.retitle(saved.appended, using: service) }
        }
        savedCount += 1
        dismiss()
    }
}

/// Records and milestones a draft would set, shown above it in the review step.
private struct WinsBanner: View {
    let wins: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(wins.count == 1 ? "New record" : "\(wins.count) new records", systemImage: "trophy.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.Tint.win)
            ForEach(wins, id: \.self) { win in
                Text(win)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textPrimary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .fill(Theme.Tint.win.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .strokeBorder(Theme.Tint.win.opacity(0.25), lineWidth: 1)
        )
    }
}

/// Under a workout draft logged within an hour of another: it's added to that session,
/// with a switch to log it on its own instead.
private struct SessionNotice: View {
    let session: LogEntry
    @Binding var separate: Bool

    /// The AI named the session, so it's renamed once this joins it (`EntryStore.retitle`).
    private var renames: Bool {
        guard case .workout(let workout) = session.payload else { return false }
        return workout.titleIsCustom != true
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: separate ? "square.on.square" : "plus.square.on.square")
                .foregroundStyle(Theme.Tint.workouts)
            VStack(alignment: .leading, spacing: 2) {
                Text(separate
                     ? "Logged on its own"
                     : "Adds to \(session.payload.title) at \(Fmt.time(session.date))")
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                if !separate, renames {
                    Text("Then retitled to cover the whole session")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            Spacer(minLength: 8)
            Button(separate ? "Add to it" : "Keep separate") {
                withAnimation { separate.toggle() }
            }
            .foregroundStyle(Theme.glow)
        }
        .font(.subheadline)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        // Two lines don't sit well in a capsule.
        .background(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).fill(Theme.surface))
        .overlay(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

private struct StructuringIndicator: View {
    @State private var pulse = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                ProgressView().tint(Theme.glow)
                Text("Structuring…")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
            }
            // Widths are fractions of the card, not the screen, so the placeholder never
            // grows wider than its container.
            ForEach([0.9, 0.7, 0.8], id: \.self) { fraction in
                GeometryReader { geo in
                    Capsule()
                        .fill(Theme.glow.opacity(pulse ? 0.18 : 0.06))
                        .frame(width: geo.size.width * fraction)
                }
                .frame(height: 10)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8).repeatForever()) { pulse = true }
        }
    }
}

#Preview {
    CaptureView()
        .previewEnvironment()
}

import SwiftUI

/// Edit any logged entry: its date, and the typed details for its kind.
struct EntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(EntryStore.self) private var store

    private let original: LogEntry
    /// Opened from "Edit with AI": focus the prompt instead of the form.
    private let startWithPrompt: Bool
    @State private var draft: LogEntry
    @State private var isSharing = false

    init(entry: LogEntry, startWithPrompt: Bool = false) {
        original = entry
        self.startWithPrompt = startWithPrompt
        _draft = State(initialValue: entry)
    }

    var body: some View {
        NavigationStack {
            Form {
                if case .workout(let current) = draft.payload {
                    WorkoutPromptSection(workout: current, focusOnAppear: startWithPrompt) { revised in
                        draft.payload = .workout(revised)
                        store.update(cleaned)
                        dismiss()
                    }
                }

                Section {
                    DatePicker("When", selection: $draft.date, in: ...Date.now)
                }
                .listRowBackground(Theme.surface)

                switch draft.payload {
                case .workout: WorkoutFields(workout: workout)
                case .meal: MealFields(meal: meal)
                case .weight:
                    Section("Weight") {
                        LabeledContent("Kilograms") {
                            DecimalField(value: weight).multilineTextAlignment(.trailing)
                        }
                    }
                    .listRowBackground(Theme.surface)
                case .note:
                    Section("Note") {
                        TextEditor(text: note).frame(minHeight: 140)
                    }
                    .listRowBackground(Theme.surface)
                }

                Section {
                    Button("Delete entry", role: .destructive) {
                        store.remove(original)
                        dismiss()
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(AppBackground())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Edit \(draft.payload.kind.label.lowercased())")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if case .workout = draft.payload {
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            isSharing = true
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.update(cleaned)
                        dismiss()
                    }
                    .disabled(!isValid)
                }
            }
        }
        .presentationBackground(Theme.background)
        // Shares what's on screen, unsaved edits included.
        .sheet(isPresented: $isSharing) {
            WorkoutShareSheet(entry: cleaned)
        }
    }

    // MARK: Payload bindings

    private var workout: Binding<Workout> {
        Binding {
            if case .workout(let w) = draft.payload { w } else { Workout() }
        } set: { draft.payload = .workout($0) }
    }

    private var meal: Binding<Meal> {
        Binding {
            if case .meal(let m) = draft.payload { m } else { Meal(items: []) }
        } set: { draft.payload = .meal($0) }
    }

    private var weight: Binding<Double?> {
        Binding {
            if case .weight(let kg) = draft.payload { kg } else { nil }
        } set: { if let kg = $0 { draft.payload = .weight(kg: kg) } }
    }

    private var note: Binding<String> {
        Binding {
            if case .note(let text) = draft.payload { text } else { "" }
        } set: { draft.payload = .note($0) }
    }

    // MARK: Validation

    /// Drops rows left without a name.
    private var cleaned: LogEntry {
        var entry = draft
        switch entry.payload {
        case .workout(var w):
            w.exercises.removeAll { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }
            entry.payload = .workout(w)
        case .meal(var m):
            m.items.removeAll { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }
            entry.payload = .meal(m)
        default:
            break
        }
        return entry
    }

    private var isValid: Bool {
        switch cleaned.payload {
        case .workout(let w): !w.exercises.isEmpty || !w.cardio.isEmpty
        case .meal(let m): !m.items.isEmpty
        case .weight(let kg): kg > 0
        case .note(let text): !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

#Preview {
    EntryEditor(entry: EntryStore.sample().workouts[0].entry)
        .previewEnvironment()
}

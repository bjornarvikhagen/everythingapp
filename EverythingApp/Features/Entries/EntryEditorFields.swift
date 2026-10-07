import SwiftUI

/// Field views used by `EntryEditor`, one per entry kind, plus small numeric inputs.

// MARK: - Workout

struct WorkoutFields: View {
    @Binding var workout: Workout

    static func intAsDouble(_ binding: Binding<Int?>) -> Binding<Double?> {
        Binding(get: { binding.wrappedValue.map(Double.init) }, set: { binding.wrappedValue = $0.map { Int($0.rounded()) } })
    }


    var body: some View {
        Section("Title") {
            TextField("Workout", text: Binding(
                get: { workout.title ?? "" },
                set: { workout.title = $0.isEmpty ? nil : $0 }
            ))
        }
        .listRowBackground(Theme.surface)

        Section {
            ForEach($workout.exercises) { $exercise in
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Exercise", text: $exercise.name)
                        .font(.body.weight(.medium))
                    HStack(spacing: 12) {
                        LabeledField("Sets") { IntField(value: $exercise.sets) }
                        LabeledField("Reps") { IntField(value: $exercise.reps) }
                        LabeledField("kg") { DecimalField(value: $exercise.weightKg, placeholder: "BW") }
                    }
                }
                .padding(.vertical, 4)
            }
            .onDelete { workout.exercises.remove(atOffsets: $0) }

            Button {
                workout.exercises.append(ExerciseEntry(name: "", sets: 3, reps: 10))
            } label: {
                Label("Add exercise", systemImage: "plus")
            }
        } header: {
            Text("Exercises")
        } footer: {
            Text("Leave kg empty for bodyweight. Swipe left to remove.")
        }
        .listRowBackground(Theme.surface)

        Section("Cardio") {
            ForEach($workout.cardio) { $session in
                VStack(alignment: .leading, spacing: 10) {
                    Picker("Activity", selection: $session.activity) {
                        ForEach(Activity.allCases) { Text($0.label).tag($0) }
                    }
                    HStack(spacing: 12) {
                        LabeledField("km") { DecimalField(value: $session.distanceKm) }
                        LabeledField("Minutes") {
                            DecimalField(value: Binding(
                                get: { session.duration.map { $0 / 60 } },
                                set: { session.duration = $0.map { $0 * 60 } }
                            ))
                        }
                    }
                    if session.activity == .run {
                        Picker("Type", selection: $session.runType) {
                            Text("Not set").tag(RunType?.none)
                            ForEach(RunType.allCases) { Text($0.label).tag(RunType?.some($0)) }
                        }
                    }
                    HStack(spacing: 12) {
                        LabeledField("Avg HR") { DecimalField(value: Self.intAsDouble($session.avgHeartRate)) }
                        LabeledField("Max HR") { DecimalField(value: Self.intAsDouble($session.maxHeartRate)) }
                        LabeledField("Climb m") { DecimalField(value: $session.elevationGainM) }
                    }
                }
                .padding(.vertical, 4)
            }
            .onDelete { workout.cardio.remove(atOffsets: $0) }

            Button {
                workout.cardio.append(CardioEntry(activity: .run))
            } label: {
                Label("Add cardio", systemImage: "plus")
            }
        }
        .listRowBackground(Theme.surface)
    }
}

// MARK: - Meal

struct MealFields: View {
    @Binding var meal: Meal

    var body: some View {
        Section("Meal") {
            TextField("Breakfast, lunch…", text: Binding(
                get: { meal.name ?? "" },
                set: { meal.name = $0.isEmpty ? nil : $0 }
            ))
        }
        .listRowBackground(Theme.surface)

        Section {
            ForEach($meal.items) { $item in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        TextField("Food", text: $item.name).font(.body.weight(.medium))
                        TextField("Amount", text: Binding(
                            get: { item.quantity ?? "" },
                            set: { item.quantity = $0.isEmpty ? nil : $0 }
                        ))
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(maxWidth: 110)
                    }
                    HStack(spacing: 12) {
                        LabeledField("kcal") { IntField(value: $item.kcal) }
                        LabeledField("Protein") { DecimalField(value: nonOptional($item.proteinG)) }
                        LabeledField("Carbs") { DecimalField(value: nonOptional($item.carbsG)) }
                        LabeledField("Fat") { DecimalField(value: nonOptional($item.fatG)) }
                    }
                }
                .padding(.vertical, 4)
            }
            .onDelete { meal.items.remove(atOffsets: $0) }

            Button {
                meal.items.append(FoodItem(name: "", kcal: 0, proteinG: 0, carbsG: 0, fatG: 0))
            } label: {
                Label("Add food", systemImage: "plus")
            }
        } header: {
            Text("Items")
        } footer: {
            Text("Macros in grams.")
        }
        .listRowBackground(Theme.surface)
    }

    private func nonOptional(_ binding: Binding<Double>) -> Binding<Double?> {
        Binding(get: { binding.wrappedValue }, set: { binding.wrappedValue = $0 ?? 0 })
    }
}

// MARK: - Fields

struct LabeledField<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content

    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(Theme.textTertiary)
            content
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .frame(maxWidth: .infinity)
    }
}

/// Numeric text field that keeps its own text while typing ("82," stays "82,") and
/// pushes the parsed value out. Empty means nil.
struct DecimalField: View {
    @Binding var value: Double?
    var placeholder = "–"
    @State private var text: String

    init(value: Binding<Double?>, placeholder: String = "–") {
        _value = value
        self.placeholder = placeholder
        _text = State(initialValue: value.wrappedValue.map {
            $0.formatted(.number.precision(.fractionLength(0...2)).grouping(.never))
        } ?? "")
    }

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(.decimalPad)
            .monospacedDigit()
            .onChange(of: text) {
                let normalized = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
                value = normalized.isEmpty ? nil : Double(normalized) ?? value
            }
    }
}

struct IntField: View {
    @Binding var value: Int
    @State private var text: String

    init(value: Binding<Int>) {
        _value = value
        _text = State(initialValue: String(value.wrappedValue))
    }

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(.numberPad)
            .monospacedDigit()
            .onChange(of: text) {
                value = Int(text.trimmingCharacters(in: .whitespaces)) ?? 0
            }
    }
}

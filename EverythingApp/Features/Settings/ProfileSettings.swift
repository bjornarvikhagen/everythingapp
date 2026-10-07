import SwiftUI

/// Sex, age, height (and a fallback weight) for calorie estimates.
struct ProfileSection: View {
    @Environment(ProfileStore.self) private var profileStore
    @Environment(EntryStore.self) private var store

    var body: some View {
        @Bindable var profileStore = profileStore
        Section {
            Picker("Sex", selection: $profileStore.profile.sex) {
                Text("Not set").tag(Sex?.none)
                ForEach(Sex.allCases) { Text($0.label).tag(Sex?.some($0)) }
            }
            Picker("Age", selection: $profileStore.age) {
                Text("Not set").tag(Int?.none)
                ForEach(13...100, id: \.self) { Text("\($0)").tag(Int?.some($0)) }
            }
            Picker("Height", selection: $profileStore.profile.heightCm) {
                Text("Not set").tag(Int?.none)
                ForEach(120...230, id: \.self) { Text("\($0) cm").tag(Int?.some($0)) }
            }
            if let latest = store.weights.first {
                LabeledContent("Weight", value: "\(Fmt.kg(latest.kg)) · latest weigh-in")
            } else {
                Picker("Weight", selection: $profileStore.profile.weightKg) {
                    Text("Not set").tag(Int?.none)
                    ForEach(35...250, id: \.self) { Text("\($0) kg").tag(Int?.some($0)) }
                }
            }
            if let estimator = profileStore.estimator(using: store) {
                LabeledContent("Resting burn", value: "≈ \(Fmt.number(Int(estimator.bmr))) kcal/day")
            }
        } header: {
            Text("Profile")
        } footer: {
            Text("Used to estimate calories burned at rest, from steps and in workouts. Weight comes from your latest weigh-in when there is one. Stays on this device.")
        }
        .listRowBackground(Theme.surface)
    }
}

/// Daily and weekly targets used by Energy & food, Steps, Running and Luna.
struct GoalsSection: View {
    @Environment(GoalsStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Section {
            Stepper(value: $store.goals.kcal, in: 1_200...5_000, step: 50) {
                LabeledContent("Calories", value: "\(Fmt.number(store.goals.kcal)) kcal")
            }
            Stepper(value: $store.goals.proteinG, in: 40...300, step: 5) {
                LabeledContent("Protein", value: "\(store.goals.proteinG) g")
            }
            Stepper(value: $store.goals.carbsG, in: 50...600, step: 10) {
                LabeledContent("Carbs", value: "\(store.goals.carbsG) g")
            }
            Stepper(value: $store.goals.fatG, in: 20...250, step: 5) {
                LabeledContent("Fat", value: "\(store.goals.fatG) g")
            }
            Stepper(value: $store.goals.steps, in: 2_000...30_000, step: 500) {
                LabeledContent("Steps", value: Fmt.number(store.goals.steps))
            }
            Stepper(value: $store.goals.weeklyRunKm, in: 0...200) {
                LabeledContent("Running per week", value: store.goals.weeklyRunKm == 0 ? "Off" : "\(store.goals.weeklyRunKm) km")
            }
        } header: {
            Text("Goals")
        } footer: {
            Text("Used by Energy & food, Steps, Running and Luna. Strength goals are set per exercise under Workouts.")
        }
        .listRowBackground(Theme.surface)
    }
}

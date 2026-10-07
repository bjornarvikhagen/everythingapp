import SwiftUI

/// The app's visual language: true black, near-black flat surfaces separated by
/// hairlines, white type, and colour reserved for data. The headlight blue from the
/// splash car is the one accent.
enum Theme {
    static let background = Color.black
    static let surface = Color(white: 0.035)
    static let surfaceRaised = Color(white: 0.075)
    static let hairline = Color.white.opacity(0.06)

    /// Headlight blue. Used sparingly: AI affordances, selection, focus.
    static let glow = Color(red: 0.56, green: 0.76, blue: 1.0)

    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.55)
    static let textTertiary = Color.white.opacity(0.3)

    static let positive = Color(red: 0.42, green: 0.86, blue: 0.6)
    static let negative = Color(red: 1.0, green: 0.45, blue: 0.45)

    static let corner: CGFloat = 24
    static let spacing: CGFloat = 10
    static let gutter: CGFloat = 16

    /// Per-module data colours: charts, rings and the small header icon only.
    enum Tint {
        static let portfolio = Theme.glow
        static let weight = Color(red: 0.72, green: 0.66, blue: 0.96)
        static let workouts = Color(red: 0.96, green: 0.66, blue: 0.5)
        static let nutrition = Color(red: 0.5, green: 0.84, blue: 0.64)
        static let steps = Color(red: 0.48, green: 0.82, blue: 0.9)
        static let sleep = Color(red: 0.6, green: 0.62, blue: 0.96)
        static let log = Color(white: 0.75)
        static let energy = Color(red: 0.98, green: 0.8, blue: 0.46)
        static let running = Color(red: 1.0, green: 0.55, blue: 0.36)
        /// Gold, for lifting wins and milestones.
        static let win = energy
    }
}

/// The backdrop behind every screen.
struct AppBackground: View {
    var body: some View {
        Theme.background.ignoresSafeArea()
    }
}

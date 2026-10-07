import SwiftUI

extension TrainingCalendar.Day {
    static let gym = Theme.Tint.weight.opacity(0.8)
    static let otherCardioColor = Theme.Tint.steps.opacity(0.6)

    /// Runs in the running colour, brighter the longer; gym and other cardio days in
    /// colours of their own.
    var color: Color {
        if runKm > 0 { return Theme.Tint.running.opacity(0.35 + min(runKm / 12, 1) * 0.65) }
        if strength { return Self.gym }
        if otherCardio { return Self.otherCardioColor }
        return Color.white.opacity(0.05)
    }
}

/// Weeks as columns (oldest left), Monday to Sunday top to bottom, drawn in one Canvas.
struct Heatmap: View {
    let calendar: TrainingCalendar
    let weeks: Int
    var cell: CGFloat?
    var gapRatio: CGFloat = 0.25

    var body: some View {
        if let cell {
            canvas(cell: cell)
                .frame(width: width(cell: cell), height: height(cell: cell))
        } else {
            // Fill the width: cell size follows from it.
            let rows = 7 + 6 * gapRatio
            let columns = CGFloat(weeks) + CGFloat(weeks - 1) * gapRatio
            GeometryReader { geo in
                canvas(cell: geo.size.width / columns)
            }
            .aspectRatio(columns / rows, contentMode: .fit)
        }
    }

    private func width(cell: CGFloat) -> CGFloat { CGFloat(weeks) * cell + CGFloat(weeks - 1) * cell * gapRatio }
    private func height(cell: CGFloat) -> CGFloat { 7 * cell + 6 * cell * gapRatio }

    private func canvas(cell: CGFloat) -> some View {
        let now = Date.now
        let today = TrainingCalendar.calendar.startOfDay(for: now)
        let firstWeek = TrainingCalendar.weekStart(offset: -(weeks - 1), from: now)
        return Canvas { context, _ in
            let step = cell * (1 + gapRatio)
            for column in 0..<weeks {
                for row in 0..<7 {
                    let date = TrainingCalendar.calendar.date(byAdding: .day, value: column * 7 + row, to: firstWeek)!
                    guard date <= today else { continue }
                    let rect = CGRect(x: CGFloat(column) * step, y: CGFloat(row) * step, width: cell, height: cell)
                    let path = Path(roundedRect: rect, cornerRadius: cell * 0.25, style: .continuous)
                    context.fill(path, with: .color(calendar.day(date).color))
                    if date == today {
                        context.stroke(path, with: .color(.white.opacity(0.5)), lineWidth: 1)
                    }
                }
            }
        }
    }
}

/// Training days at a glance in the Running detail: days in the last 30, the weekly
/// streak and half a year of training days (runs, gym and other cardio).
struct ConsistencySection: View {
    @Environment(TrainingStore.self) private var training

    var body: some View {
        let calendar = training.calendar
        let last30 = DateInterval(start: Date.now.addingTimeInterval(-30 * 86_400), end: .now)
        let streak = calendar.weekStreak(minDays: TrainingCalendar.streakDays)
        let longest = calendar.longestWeekStreak(minDays: TrainingCalendar.streakDays)

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                BigValue(text: "\(calendar.activeDays(in: last30))", size: 26)
                Text("days in the last 30").font(.footnote).foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 4)
                if streak > 0 {
                    Label("\(streak) wk streak", systemImage: "flame.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.Tint.running)
                        .lineLimit(1)
                }
            }
            Heatmap(calendar: calendar, weeks: 26)
            HStack(spacing: 14) {
                legend(Theme.Tint.running, "Run")
                legend(TrainingCalendar.Day.gym, "Gym")
                legend(TrainingCalendar.Day.otherCardioColor, "Other")
                Spacer(minLength: 0)
                if longest > 0 { Text("Longest \(longest) wk") }
            }
            .font(.caption2)
            .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
            Text(label)
        }
    }
}

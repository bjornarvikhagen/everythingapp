import Charts
import SwiftUI

enum ConsistencyModule {
    static let module = DashboardModule(
        id: "consistency",
        title: "Consistency",
        subtitle: "Training days heatmap and weekly streaks",
        icon: "square.grid.3x3.fill",
        tint: Theme.Tint.running,
        size: .wide,
        section: .training,
        briefing: ConsistencyBriefing.module,
        card: { ConsistencyCard() },
        detail: { ConsistencyDetail() }
    )

    /// A week counts towards the streak with this many training days.
    static let streakDays = 2
}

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

struct ConsistencyCard: View {
    @Environment(TrainingStore.self) private var training

    var body: some View {
        let calendar = training.calendar
        let last30 = DateInterval(start: Date.now.addingTimeInterval(-30 * 86_400), end: .now)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                BigValue(text: "\(calendar.activeDays(in: last30))", size: 26)
                Text("days in the last 30").font(.footnote).foregroundStyle(Theme.textSecondary)
                Spacer(minLength: 4)
                let streak = calendar.weekStreak(minDays: ConsistencyModule.streakDays)
                if streak > 0 {
                    Label("\(streak) wk streak", systemImage: "flame.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.Tint.running)
                        .lineLimit(1)
                }
            }
            Heatmap(calendar: calendar, weeks: 26)
        }
    }
}

struct ConsistencyDetail: View {
    @Environment(TrainingStore.self) private var training

    var body: some View {
        let calendar = training.calendar
        let thisMonth = Calendar.current.dateInterval(of: .month, for: .now)!
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: Theme.spacing) {
                stat("\(calendar.weekStreak(minDays: ConsistencyModule.streakDays))", "week streak")
                stat("\(calendar.longestWeekStreak(minDays: ConsistencyModule.streakDays))", "longest")
                stat("\(calendar.activeDays(in: thisMonth))", "this month")
            }

            SectionLabel(title: "Last year")
            ScrollView(.horizontal) {
                Heatmap(calendar: calendar, weeks: 53, cell: 13)
                    .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.trailing)
            .card()

            HStack(spacing: 14) {
                legend(Theme.Tint.running, "Run")
                legend(TrainingCalendar.Day.gym, "Gym")
                legend(TrainingCalendar.Day.otherCardioColor, "Other cardio")
            }
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)

            SectionLabel(title: "When you train, last 12 weeks")
            WeekdayChart(counts: calendar.weekdayCounts(weeks: 12))
                .card()

            Text("A week counts towards the streak with \(ConsistencyModule.streakDays) or more training days. This week keeps last week's streak alive until it gets there.")
                .font(.footnote)
                .foregroundStyle(Theme.textTertiary)
        }
    }

    private func stat(_ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            BigValue(text: value, size: 26)
            Text(caption).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
    }

    private func legend(_ color: Color, _ label: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 11, height: 11)
            Text(label)
        }
    }
}

private struct WeekdayChart: View {
    let counts: [Int]
    private let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

    var body: some View {
        Chart(Array(counts.enumerated()), id: \.offset) { index, count in
            BarMark(x: .value("Day", names[index]), y: .value("Days", count))
                .cornerRadius(4)
                .foregroundStyle(Theme.Tint.running.opacity(count == counts.max() ? 1 : 0.4))
        }
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks { AxisValueLabel().foregroundStyle(Theme.textTertiary) }
        }
        .frame(height: 120)
    }
}

import Foundation

/// The numbers behind a weekly review: one week, compared with the week before, as
/// contributed by each dashboard module (see `ModuleBriefing`).
struct WeeklyBriefing {
    let context: BriefingContext

    var text: String {
        var lines = ["Week: \(LocalDateTime.describe(context.week.start)) to \(LocalDateTime.describe(context.week.end))"]
        for module in ModuleRegistry.all {
            let section = module.briefing.weekly?(context) ?? []
            if !section.isEmpty {
                lines.append("")
                lines += section
            }
        }
        return lines.joined(separator: "\n")
    }
}

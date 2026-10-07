import SwiftUI

extension TrainingLoad {
    var tint: Color {
        if recentPain.contains(where: { $0.level >= 5 }) { return Theme.negative }
        switch status {
        case .building: return Theme.textSecondary
        case .low: return Theme.Tint.steps
        case .optimal: return Theme.positive
        case .caution: return Theme.Tint.energy
        case .high: return Theme.negative
        }
    }

    /// The single most important thing to flag on the dashboard card.
    var headline: String? {
        if status.isWarning, let ratio {
            return "Load \(ratio.formatted(.number.precision(.fractionLength(1))))× your usual week"
        }
        if let pain = recentPain.first(where: { $0.level >= 3 }) {
            let label = pain.label
            return "\(label.prefix(1).uppercased())\(label.dropFirst()) · \(Fmt.day(pain.run.date))"
        }
        return pattern?.label
    }
}

/// One warning line for the Running card.
struct LoadWarningLine: View {
    let load: TrainingLoad

    var body: some View {
        if let headline = load.headline {
            Label(headline, systemImage: "exclamationmark.triangle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(load.status.isWarning || load.recentPain.contains { $0.level >= 5 } ? load.tint : Theme.Tint.energy)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// Injury guard section in the Running detail: the ratio on a zoned gauge, the numbers
/// behind it, advice, and logged pain.
struct TrainingLoadCard: View {
    let load: TrainingLoad

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(load.status.label)
                        .font(.headline)
                        .foregroundStyle(load.tint)
                    Text("Last 7 days \(Fmt.km(load.acuteKm)) · usual week \(Fmt.km(load.chronicKm))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                if let ratio = load.ratio {
                    BigValue(text: "\(ratio.formatted(.number.precision(.fractionLength(2))))×", size: 26)
                }
            }

            if let ratio = load.ratio {
                LoadGauge(ratio: ratio)
            }

            Text(load.advice)
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if load.pattern != nil || !load.recentPain.isEmpty {
                Divider().overlay(Theme.hairline)
                VStack(alignment: .leading, spacing: 8) {
                    if let pattern = load.pattern {
                        Label(pattern.label, systemImage: "waveform.path.ecg")
                            .foregroundStyle(Theme.Tint.energy)
                    }
                    ForEach(load.recentPain, id: \.run.id) { pain in
                        Label("\(Fmt.day(pain.run.date)) · \(Fmt.km(pain.run.distanceKm)) · \(pain.label)", systemImage: "bandage")
                            .foregroundStyle(pain.level >= 5 ? Theme.negative : Theme.textSecondary)
                    }
                }
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

/// 0.5× to 2× with the low / sweet-spot / caution / spike zones, and a marker.
private struct LoadGauge: View {
    let ratio: Double
    private let range = 0.5...2.0
    private let zones: [(upTo: Double, color: Color)] = [
        (0.8, Theme.Tint.steps), (1.3, Theme.positive), (1.5, Theme.Tint.energy), (2.0, Theme.negative),
    ]

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .leading) {
                HStack(spacing: 2) {
                    ForEach(zones.indices, id: \.self) { index in
                        let from = index == 0 ? range.lowerBound : zones[index - 1].upTo
                        Capsule()
                            .fill(zones[index].color.opacity(0.35))
                            .frame(width: max(0, x(zones[index].upTo, width) - x(from, width) - 2))
                    }
                }
                Circle()
                    .fill(Theme.textPrimary)
                    .frame(width: 12, height: 12)
                    .offset(x: x(min(max(ratio, range.lowerBound), range.upperBound), width) - 6)
            }
        }
        .frame(height: 12)
    }

    private func x(_ value: Double, _ width: CGFloat) -> CGFloat {
        CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound)) * width
    }
}

import SwiftUI
import Charts

// MARK: - Surfaces

/// Near-black card, faintly lit from above: a barely-there gradient fill and a hairline
/// edge that catches the light at the top and fades out towards the bottom.
private struct CardBackground: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
        shape
            .fill(LinearGradient(
                colors: [Color(white: 0.05), Theme.surface, Color(white: 0.02)],
                startPoint: .top,
                endPoint: .bottom
            ))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.11), .white.opacity(0.04), .white.opacity(0.015)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            )
    }
}

extension View {
    func card(padding: CGFloat = 18) -> some View {
        self.padding(padding).background(CardBackground())
    }

    /// Pill-shaped surface with a hairline edge: chips, notices, secondary buttons.
    func capsuleSurface() -> some View {
        background(Capsule().fill(Theme.surface))
            .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

/// Uniform chrome around every dashboard module: a quiet icon + title, then the content.
struct ModuleCard<Content: View>: View {
    let title: String
    let icon: String
    var tint: Color = Theme.glow
    /// Tighter chrome for third-width tiles.
    var compact = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 8 : 14) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint.opacity(0.85))
                Text(title)
                    .font(compact ? .caption.weight(.medium) : .footnote.weight(.medium))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
            }
            content
        }
        .padding(compact ? 14 : 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(CardBackground())
    }
}

/// Content of a third-width dashboard tile: one value and one short line under it.
struct StatTile<Caption: View>: View {
    let value: String
    @ViewBuilder var caption: Caption

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            BigValue(text: value, size: 22)
            caption
                .font(.caption2)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

struct SectionLabel: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.footnote.weight(.medium))
            .foregroundStyle(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Rounded square with an SF Symbol, used for list rows and settings.
struct IconTile: View {
    let systemName: String
    let tint: Color
    var size: CGFloat = 34

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
    }
}

// MARK: - Typography helpers

struct BigValue: View {
    let text: String
    var size: CGFloat = 30

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

/// Up/down arrow with coloured text. `lowerIsBetter` flips the colours (e.g. body weight).
struct DeltaLabel: View {
    let value: Double
    let text: String
    var lowerIsBetter = false

    var body: some View {
        let isGood = lowerIsBetter ? value <= 0 : value >= 0
        HStack(spacing: 4) {
            Image(systemName: value >= 0 ? "arrow.up.right" : "arrow.down.right")
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(value == 0 ? Theme.textSecondary : (isGood ? Theme.positive : Theme.negative))
    }
}

struct EmptyModuleText: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Stand-in for modules whose data source isn't wired up yet.
struct IntegrationPlaceholder: View {
    let icon: String
    let title: String
    let message: String
    var tint: Color = Theme.glow

    var body: some View {
        VStack(spacing: 12) {
            IconTile(systemName: icon, tint: tint, size: 52)
            Text(title)
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text(message)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .padding(.horizontal, 20)
        .background(CardBackground())
    }
}

// MARK: - Data viz

extension View {
    /// The app's y axis: leading labels over faint grid lines.
    func gridYAxis() -> some View {
        chartYAxis {
            AxisMarks(position: .leading) {
                AxisGridLine().foregroundStyle(.white.opacity(0.06))
                AxisValueLabel().foregroundStyle(Theme.textTertiary)
            }
        }
    }

    /// One weekday label a day: "Mon", "Tue"…
    func weekdayXAxis() -> some View {
        chartXAxis {
            AxisMarks(values: .stride(by: .day)) {
                AxisValueLabel(format: .dateTime.weekday(.abbreviated))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }
}

/// "Average ......... 7h 32m"
struct StatRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label).foregroundStyle(Theme.textSecondary)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(Theme.textPrimary)
        }
    }
}

struct Sparkline: View {
    let values: [Double]
    var tint: Color = Theme.glow

    private struct Point: Identifiable {
        let id: Int
        let value: Double
    }

    var body: some View {
        let points = values.enumerated().map { Point(id: $0.offset, value: $0.element) }
        let lo = values.min() ?? 0
        let hi = values.max() ?? 1
        let pad = max((hi - lo) * 0.12, 0.0001)
        let floor = lo - pad

        Chart(points) { point in
            AreaMark(
                x: .value("Index", point.id),
                yStart: .value("Floor", floor),
                yEnd: .value("Value", point.value)
            )
            .interpolationMethod(.catmullRom)
            .foregroundStyle(LinearGradient(
                colors: [tint.opacity(0.16), tint.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            ))
            LineMark(x: .value("Index", point.id), y: .value("Value", point.value))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(tint)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: floor...(hi + pad))
    }
}

struct ProgressRing: View {
    let progress: Double
    var tint: Color = Theme.glow
    var lineWidth: CGFloat = 8

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.07), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

struct ProgressBar: View {
    let progress: Double
    var tint: Color = Theme.glow
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.07))
                Capsule()
                    .fill(tint)
                    .frame(width: geo.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: height)
    }
}

// MARK: - Buttons

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(Color.white.opacity(isEnabled ? 1 : 0.25), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(Theme.textPrimary)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .capsuleSurface()
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

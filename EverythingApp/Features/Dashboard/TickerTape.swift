import SwiftUI

/// A slowly scrolling ticker tape of prices with their daily change. Refreshes every
/// minute while visible; holds still when Reduce Motion is on.
struct TickerTape: View {
    @Environment(MarketStore.self) private var market
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Points per second.
    private let speed: CGFloat = 30
    @State private var rowWidth: CGFloat = 0
    @State private var scrolling = false

    var body: some View {
        // The tape is drawn in an overlay so neither its width nor its bleed past the
        // dashboard's side padding ever affects the layout around it.
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 24)
            .overlay {
                tape.padding(.horizontal, -Theme.gutter)
            }
            .task {
                while !Task.isCancelled {
                    await market.refresh()
                    try? await Task.sleep(for: .seconds(60))
                }
            }
            .accessibilityElement(children: .combine)
    }

    private var tape: some View {
        Color.clear
            .overlay(alignment: .leading) {
                if market.quotes.isEmpty {
                    EmptyView()
                } else if reduceMotion {
                    ScrollView(.horizontal) { row }
                        .scrollIndicators(.hidden)
                } else {
                    // Two copies side by side; sliding left by one row's width loops seamlessly.
                    HStack(spacing: 0) {
                        row.onGeometryChange(for: CGFloat.self) { $0.size.width } action: { rowWidth = $0 }
                        row
                    }
                    .fixedSize()
                    .offset(x: scrolling ? -rowWidth : 0)
                    .onChange(of: rowWidth) { restart() }
                }
            }
            .clipped()
            .mask(
                LinearGradient(
                    stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                            .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
    }

    private var row: some View {
        HStack(spacing: 0) {
            ForEach(market.quotes) { quote in
                QuoteChip(quote: quote)
                    .padding(.horizontal, 14)
            }
        }
    }

    private func restart() {
        guard rowWidth > 0 else { return }
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) { scrolling = false }
        Task { @MainActor in
            withAnimation(.linear(duration: rowWidth / speed).repeatForever(autoreverses: false)) {
                scrolling = true
            }
        }
    }
}

private struct QuoteChip: View {
    let quote: MarketQuote

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(quote.label)
                .foregroundStyle(Theme.textTertiary)
            Text(Self.price(quote.price))
                .foregroundStyle(Theme.textPrimary)
            Text(Fmt.signedPercent(quote.change))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(quote.change >= 0 ? Theme.positive : Theme.negative)
        }
        .font(.caption.weight(.medium))
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
    }

    /// Big numbers without decimals (BTC 86 274), smaller ones with two (SOL 120,35).
    static func price(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(value >= 10_000 ? 0 : 2)))
    }
}

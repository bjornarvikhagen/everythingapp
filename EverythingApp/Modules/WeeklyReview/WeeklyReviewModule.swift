import SwiftUI

enum WeeklyReviewModule {
    static let module = DashboardModule(
        id: "weekly-review",
        title: "Weekly review",
        subtitle: "Luna looks back at your week",
        icon: "calendar",
        tint: Theme.glow,
        size: .wide,
        section: .week,
        card: { WeeklyReviewCard() },
        detail: { WeeklyReviewDetail() }
    )
}

/// Writes this week's review the first time it's needed.
private struct ReviewRefresher: ViewModifier {
    @Environment(WeeklyReviewStore.self) private var reviews
    @Environment(EntryStore.self) private var store
    @Environment(PortfolioStore.self) private var portfolio
    @Environment(HealthStore.self) private var health
    @Environment(ProfileStore.self) private var profile

    func body(content: Content) -> some View {
        content.task {
            await reviews.refreshIfNeeded(entries: store, portfolio: portfolio, health: health, profile: profile)
        }
    }
}

private func weekLabel(_ review: WeeklyReviewStore.Review) -> String {
    let start = review.weekStart.formatted(.dateTime.day().month(.abbreviated))
    let end = review.weekEnd.addingTimeInterval(-1).formatted(.dateTime.day().month(.abbreviated))
    return "\(start) – \(end)"
}

struct WeeklyReviewCard: View {
    @Environment(WeeklyReviewStore.self) private var reviews

    var body: some View {
        Group {
            if let review = reviews.review {
                VStack(alignment: .leading, spacing: 6) {
                    Text(weekLabel(review))
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                    Text(review.headline)
                        .font(.headline)
                        .foregroundStyle(Theme.textPrimary)
                    Text(Fmt.keepingNumbersTogether(review.summary))
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                }
            } else {
                EmptyModuleText(text: reviews.isWriting
                    ? "Luna is looking back at your week…"
                    : reviews.isEnabled ? "Your first review arrives soon." : "Needs an OpenAI key (see Settings).")
            }
        }
        .modifier(ReviewRefresher())
    }
}

struct WeeklyReviewDetail: View {
    @Environment(WeeklyReviewStore.self) private var reviews
    @Environment(EntryStore.self) private var store
    @Environment(PortfolioStore.self) private var portfolio
    @Environment(HealthStore.self) private var health
    @Environment(ProfileStore.self) private var profile

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let review = reviews.review {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Luna · \(weekLabel(review))", systemImage: "sparkle")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.glow)
                    Text(review.headline)
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Text(Fmt.keepingNumbersTogether(review.summary))
                        .foregroundStyle(Theme.textSecondary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if !review.highlights.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(review.highlights, id: \.self) { highlight in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Circle().fill(Theme.glow).frame(width: 5, height: 5)
                                Text(Fmt.keepingNumbersTogether(highlight))
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.textPrimary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card()
                }
            } else {
                WeeklyReviewCard().card()
            }

            Button {
                Task {
                    await reviews.refreshIfNeeded(entries: store, portfolio: portfolio, health: health, profile: profile, force: true)
                }
            } label: {
                Label(reviews.isWriting ? "Writing…" : "Write it again", systemImage: "arrow.clockwise")
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(reviews.isWriting || !reviews.isEnabled)
        }
    }
}

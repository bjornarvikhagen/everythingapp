import SafariServices
import SwiftUI

/// Luna's markets briefing: her full message, then one or two FT stories retold in her
/// own words, each linking to the original article. Opened from the dashboard header.
struct BriefingView: View {
    @Environment(LunaStore.self) private var luna
    @Environment(EntryStore.self) private var store
    @Environment(PortfolioStore.self) private var portfolio
    @Environment(HealthStore.self) private var health
    @Environment(ProfileStore.self) private var profile
    @State private var reading: WebPage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let greeting = luna.greeting {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Luna · \(Fmt.time(greeting.createdAt))", systemImage: "sparkle")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Theme.glow)
                        Text(greeting.headline)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text(Fmt.keepingNumbersTogether(greeting.message))
                            .font(.body)
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let stories = greeting.stories, !stories.isEmpty {
                        ForEach(stories) { story in
                            StoryCard(story: story) { reading = WebPage(url: $0) }
                        }
                    } else {
                        EmptyModuleText(text: luna.isThinking
                            ? "Luna is reading the markets…"
                            : "No market stories in this briefing. Pull down to ask Luna for a fresh one.")
                            .card()
                    }
                }

                Text("Based on Financial Times headlines. Luna works from the headline and summary; the full article may need an FT subscription.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .animation(.easeInOut, value: luna.greeting)
        }
        .scrollIndicators(.hidden)
        .background(AppBackground())
        .navigationTitle("Markets briefing")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .refreshable {
            await luna.refresh(entries: store, portfolio: portfolio, health: health, profile: profile, force: true)
        }
        .sheet(item: $reading) { page in
            SafariView(url: page.url).ignoresSafeArea()
        }
    }
}

private struct StoryCard: View {
    let story: LunaStore.BriefingStory
    var open: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(story.title)
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
            Text(Fmt.keepingNumbersTogether(story.body))
                .font(.body)
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if let link = story.link {
                Divider().overlay(Theme.hairline)
                Button {
                    open(link)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("FT")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Theme.textTertiary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(story.sourceTitle)
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .multilineTextAlignment(.leading)
                            if let published = story.published {
                                Text(published.formatted(.relative(presentation: .named)))
                                    .font(.caption2)
                                    .foregroundStyle(Theme.textTertiary)
                            }
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.glow)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

private struct WebPage: Identifiable {
    let url: URL
    var id: URL { url }
}

/// In-app browser, so reading an article doesn't leave the app.
private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.preferredControlTintColor = UIColor(Theme.glow)
        controller.preferredBarTintColor = .black
        return controller
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

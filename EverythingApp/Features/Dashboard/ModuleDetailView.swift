import SwiftUI

struct ModuleDetailView: View {
    let module: DashboardModule

    var body: some View {
        ScrollView {
            module.detail()
                .padding(.horizontal, Theme.gutter)
                .padding(.top, 8)
                .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(AppBackground())
        .navigationTitle(module.title)
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(Theme.background, for: .navigationBar)
    }
}

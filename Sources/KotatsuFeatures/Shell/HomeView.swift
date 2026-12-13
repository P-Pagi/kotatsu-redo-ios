import SwiftUI
import KotatsuCore

public struct HomeView: View {
	private let router: AppRouter

	public init(router: AppRouter) {
		self.router = router
	}

	public var body: some View {
		VStack(spacing: 0) {
			AppNavigationBar(title: "Home", subtitle: "Updates & Continue Reading") {
				Button {
					router.push(.search(query: nil))
				} label: {
					Image(systemName: "magnifyingglass")
						.font(.system(size: 16, weight: .medium))
						.foregroundStyle(AppTheme.textPrimary)
				}
				.buttonStyle(.plain)
				.accessibilityIdentifier("home.searchButton")
			}

			EmptyStateView(
				systemImage: "house",
				title: "No Recent Updates",
				message: "Chapter updates and reading feeds will appear here once sources are configured in Phase 2."
			)
			.accessibilityIdentifier("home.emptyState")
		}
		.background(AppTheme.backgroundPrimary)
		.accessibilityIdentifier("home.root")
	}
}

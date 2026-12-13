import SwiftUI

public struct HistoryView: View {
	@Bindable private var appState: AppState

	public init(appState: AppState) {
		self.appState = appState
	}

	public var body: some View {
		VStack(spacing: 0) {
			AppNavigationBar(
				title: "History",
				subtitle: appState.isIncognitoActive ? "Incognito Mode Active" : nil
			) {
				Button {
					appState.toggleIncognito()
				} label: {
					Image(systemName: appState.isIncognitoActive ? "eye.slash.fill" : "eye")
						.font(.system(size: 16, weight: .medium))
						.foregroundStyle(AppTheme.textPrimary)
				}
				.buttonStyle(.plain)
			}

			EmptyStateView(
				systemImage: "clock",
				title: "No Reading History",
				message: "Manga you open and read will be recorded here unless incognito mode is enabled."
			)
		}
		.background(AppTheme.backgroundPrimary)
	}
}

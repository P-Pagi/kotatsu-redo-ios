import SwiftUI
import KotatsuCore

public struct SettingsView: View {
	@Bindable private var appState: AppState
	private let router: AppRouter

	public init(appState: AppState, router: AppRouter) {
		self.appState = appState
		self.router = router
	}

	public var body: some View {
		VStack(spacing: 0) {
			AppNavigationBar(title: "Settings")

			ScrollView {
				VStack(spacing: AppSpacing.sm) {
					ForEach(SettingsSection.allCases, id: \.self) { section in
						Button {
							router.push(.settingsSection(section))
						} label: {
							HStack {
								Text(section.displayTitle)
									.font(AppTypography.bodyMedium)
									.foregroundStyle(AppTheme.textPrimary)
								Spacer()
								Image(systemName: "chevron.right")
									.font(.system(size: 13, weight: .medium))
									.foregroundStyle(AppTheme.textTertiary)
							}
							.padding(.horizontal, AppSpacing.md)
							.padding(.vertical, 14)
							.background(AppTheme.backgroundSecondary)
							.overlay(
								RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall)
									.stroke(AppTheme.separator, lineWidth: 1)
							)
							.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
						}
						.buttonStyle(.plain)
						.accessibilityIdentifier("settings.section.\(section.rawValue.lowercased())")
					}
				}
				.padding(AppSpacing.md)
			}
		}
		.background(AppTheme.backgroundPrimary)
		.accessibilityIdentifier("settings.root")
	}
}

public struct SettingsDetailPlaceholderView: View {
	private let section: SettingsSection

	public init(section: SettingsSection) {
		self.section = section
	}

	public var body: some View {
		EmptyStateView(
			systemImage: "slider.horizontal.3",
			title: section.displayTitle,
			message: "Configuration options for \(section.displayTitle) will be added in upcoming phases."
		)
		.navigationTitle(section.displayTitle)
	}
}

private extension SettingsSection {
	var displayTitle: String {
		switch self {
		case .appearance: return "Appearance"
		case .reader: return "Reader"
		case .sources: return "Sources"
		case .tracker: return "Chapter Tracker"
		case .sync: return "Synchronization"
		case .backups: return "Backups"
		case .network: return "Network & Proxy"
		case .storage: return "Storage & Downloads"
		case .security: return "Privacy & Security"
		case .about: return "About"
		}
	}
}

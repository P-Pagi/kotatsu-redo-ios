import SwiftUI
import KotatsuCore

public struct SettingsView: View {
	@Bindable private var appState: AppState
	private let router: AppRouter
	@State private var showDiagnosticsSheet = false
	@State private var diagnosticsText = ""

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

					VStack(alignment: .leading, spacing: AppSpacing.xs) {
						Text("Diagnostics")
							.font(AppTypography.caption)
							.foregroundStyle(AppTheme.textSecondary)
							.padding(.top, AppSpacing.sm)

						HStack(spacing: AppSpacing.sm) {
							Button {
								diagnosticsText = DiagnosticLogStore.shared.readAll()
								showDiagnosticsSheet = true
							} label: {
								Label("View Logs", systemImage: "doc.text.magnifyingglass")
									.font(AppTypography.bodyMedium)
									.frame(maxWidth: .infinity)
									.padding(.vertical, 12)
									.background(AppTheme.backgroundSecondary)
									.foregroundStyle(AppTheme.textPrimary)
									.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
							}
							.buttonStyle(.plain)
							.accessibilityIdentifier("settings.diagnostics.view")

							ShareLink(item: DiagnosticLogStore.shared.exportFileURL()) {
								Label("Export Logs", systemImage: "square.and.arrow.up")
									.font(AppTypography.bodyMedium)
									.frame(maxWidth: .infinity)
									.padding(.vertical, 12)
									.background(AppTheme.backgroundSecondary)
									.foregroundStyle(AppTheme.textPrimary)
									.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
							}
							.accessibilityIdentifier("settings.diagnostics.export")
						}
					}
				}
				.padding(AppSpacing.md)
			}
		}
		.background(AppTheme.backgroundPrimary)
		.sheet(isPresented: $showDiagnosticsSheet) {
			NavigationStack {
				ScrollView {
					Text(diagnosticsText.isEmpty ? "No diagnostic logs recorded yet." : diagnosticsText)
						.font(.system(.caption, design: .monospaced))
						.foregroundStyle(AppTheme.textPrimary)
						.frame(maxWidth: .infinity, alignment: .leading)
						.padding(AppSpacing.md)
						.textSelection(.enabled)
				}
				.navigationTitle("Diagnostic Logs")
				.toolbar {
					ToolbarItem(placement: .topBarLeading) {
						Button("Clear", role: .destructive) {
							DiagnosticLogStore.shared.clear()
							diagnosticsText = ""
						}
					}
					ToolbarItem(placement: .topBarTrailing) {
						Button("Done") { showDiagnosticsSheet = false }
					}
				}
			}
		}
	}
}

public struct AppearanceSettingsView: View {
	@Bindable private var appState: AppState

	public init(appState: AppState) {
		self.appState = appState
	}

	public var body: some View {
		Form {
			Section {
				Picker(
					"Appearance",
					selection: Binding(
						get: { appState.themeMode },
						set: { appState.setThemeMode($0) }
					)
				) {
					Text("System").tag(ThemeModePreference.system)
					Text("Light").tag(ThemeModePreference.light)
					Text("Dark").tag(ThemeModePreference.dark)
				}
				.pickerStyle(.segmented)
				.accessibilityIdentifier("settings.appearance.themePicker")
			} header: {
				Text("Theme")
			} footer: {
				Text("Choose between System, Light, or Dark appearance across the app.")
			}
		}
		.navigationTitle("Appearance")
		.preferredColorScheme(appState.preferredColorScheme)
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

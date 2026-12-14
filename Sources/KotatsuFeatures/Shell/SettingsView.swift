import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
import KotatsuCore
import KotatsuDatabase
import KotatsuIntegrations
import KotatsuNetwork
import KotatsuParsers
import KotatsuReader

public struct SettingsView: View {
	@Bindable private var appState: AppState
	private let router: AppRouter
	@State private var showDiagnosticsSheet = false
	@State private var diagnosticsText = ""
	@State private var notificationStatusText = "Checking..."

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
						Text("Notifications")
							.font(AppTypography.caption)
							.foregroundStyle(AppTheme.textSecondary)
							.padding(.top, AppSpacing.sm)

						HStack {
							VStack(alignment: .leading, spacing: 2) {
								Text("Chapter Update Alerts")
									.font(AppTypography.bodyMedium)
									.foregroundStyle(AppTheme.textPrimary)
								Text("Status: \(notificationStatusText)")
									.font(AppTypography.micro)
									.foregroundStyle(AppTheme.textSecondary)
							}
							Spacer()
							Button("Enable") {
								Task {
									let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
									notificationStatusText = granted ? "Enabled" : "Denied (check iOS Settings)"
								}
							}
							.font(AppTypography.caption)
						}
						.padding(.horizontal, AppSpacing.md)
						.padding(.vertical, 12)
						.background(AppTheme.backgroundSecondary)
						.overlay(
							RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall)
								.stroke(AppTheme.separator, lineWidth: 1)
						)
						.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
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
		.task {
			let settings = await UNUserNotificationCenter.current().notificationSettings()
			switch settings.authorizationStatus {
			case .authorized, .provisional, .ephemeral:
				notificationStatusText = "Enabled"
			case .denied:
				notificationStatusText = "Denied (check iOS Settings)"
			case .notDetermined:
				notificationStatusText = "Not Enabled"
			@unknown default:
				notificationStatusText = "Unknown"
			}
		}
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

public struct GlobalReaderSettingsView: View {
	private let settings: AppSettings
	@State private var defaultMode: ReaderModePreference
	@State private var autoDetect: Bool
	@State private var autoNext: Bool
	@State private var doubleInLandscape: Bool
	@State private var zoomMode: ZoomModePreference
	@State private var background: ReaderBackgroundPreference
	@State private var showPageNumbers: Bool
	@State private var keepScreenOn: Bool
	@State private var fullscreen: Bool
	@State private var tapZonesEnabled: Bool
	@State private var doubleTapZoom: Double
	@State private var maxZoom: Double

	public init(settings: AppSettings) {
		self.settings = settings
		_defaultMode = State(initialValue: settings.defaultReaderMode)
		_autoDetect = State(initialValue: settings.isReaderModeAutoDetectEnabled)
		_autoNext = State(initialValue: settings.autoNextChapter)
		_doubleInLandscape = State(initialValue: settings.isReaderDoubleOnLandscape)
		_zoomMode = State(initialValue: settings.readerZoomMode)
		_background = State(initialValue: settings.readerBackground)
		_showPageNumbers = State(initialValue: settings.showPageNumbers)
		_keepScreenOn = State(initialValue: settings.isReaderKeepScreenOn)
		_fullscreen = State(initialValue: settings.isReaderFullscreen)
		_tapZonesEnabled = State(initialValue: settings.isTapZonesEnabled)
		_doubleTapZoom = State(initialValue: settings.readerDoubleTapZoomScale)
		_maxZoom = State(initialValue: settings.readerMaxZoomScale)
	}

	public var body: some View {
		Form {
			Section("Reading Mode") {
				Picker("Default Mode", selection: $defaultMode) {
					Text("Standard (LTR)").tag(ReaderModePreference.standard)
					Text("Reversed (RTL)").tag(ReaderModePreference.reversed)
					Text("Webtoon").tag(ReaderModePreference.webtoon)
					Text("Vertical").tag(ReaderModePreference.vertical)
				}
				.onChange(of: defaultMode) { _, val in settings.defaultReaderMode = val }

				Toggle("Auto-Detect Webtoon", isOn: $autoDetect)
					.onChange(of: autoDetect) { _, val in settings.isReaderModeAutoDetectEnabled = val }
				Toggle("Auto-Next Chapter", isOn: $autoNext)
					.onChange(of: autoNext) { _, val in settings.autoNextChapter = val }
				Toggle("Double Page in Landscape", isOn: $doubleInLandscape)
					.onChange(of: doubleInLandscape) { _, val in settings.isReaderDoubleOnLandscape = val }
			}

			Section("Display & Controls") {
				Picker("Page Scaling", selection: $zoomMode) {
					Text("Fit Center").tag(ZoomModePreference.fitCenter)
					Text("Fit Width").tag(ZoomModePreference.fitWidth)
					Text("Fit Height").tag(ZoomModePreference.fitHeight)
					Text("Fit Screen").tag(ZoomModePreference.fitScreen)
				}
				.onChange(of: zoomMode) { _, val in settings.readerZoomMode = val }

				Picker("Background", selection: $background) {
					Text("System Default").tag(ReaderBackgroundPreference.systemDefault)
					Text("White").tag(ReaderBackgroundPreference.white)
					Text("Black").tag(ReaderBackgroundPreference.black)
					Text("Warm Paper").tag(ReaderBackgroundPreference.sepia)
				}
				.onChange(of: background) { _, val in settings.readerBackground = val }

				Toggle("Show Page Numbers", isOn: $showPageNumbers)
					.onChange(of: showPageNumbers) { _, val in settings.showPageNumbers = val }
				Toggle("Keep Screen Awake", isOn: $keepScreenOn)
					.onChange(of: keepScreenOn) { _, val in settings.isReaderKeepScreenOn = val }
				Toggle("Fullscreen", isOn: $fullscreen)
					.onChange(of: fullscreen) { _, val in settings.isReaderFullscreen = val }
				Toggle("Tap Zones", isOn: $tapZonesEnabled)
					.onChange(of: tapZonesEnabled) { _, val in settings.isTapZonesEnabled = val }
			}

			Section("Zoom") {
				HStack {
					Text("Double-Tap Zoom")
					Spacer()
					Text(String(format: "%.1fx", doubleTapZoom))
						.foregroundStyle(AppTheme.textSecondary)
				}
				Slider(value: $doubleTapZoom, in: 1.5...4.0, step: 0.5)
					.onChange(of: doubleTapZoom) { _, val in settings.readerDoubleTapZoomScale = val }

				HStack {
					Text("Max Zoom")
					Spacer()
					Text(String(format: "%.1fx", maxZoom))
						.foregroundStyle(AppTheme.textSecondary)
				}
				Slider(value: $maxZoom, in: 2.0...8.0, step: 0.5)
					.onChange(of: maxZoom) { _, val in settings.readerMaxZoomScale = val }
			}

			Section {
				Button("Reset Reader Defaults", role: .destructive) {
					settings.resetReaderDefaults()
					defaultMode = settings.defaultReaderMode
					autoDetect = settings.isReaderModeAutoDetectEnabled
					autoNext = settings.autoNextChapter
					doubleInLandscape = settings.isReaderDoubleOnLandscape
					zoomMode = settings.readerZoomMode
					background = settings.readerBackground
					showPageNumbers = settings.showPageNumbers
					keepScreenOn = settings.isReaderKeepScreenOn
					fullscreen = settings.isReaderFullscreen
					tapZonesEnabled = settings.isTapZonesEnabled
					doubleTapZoom = settings.readerDoubleTapZoomScale
					maxZoom = settings.readerMaxZoomScale
				}
			}
		}
		.navigationTitle("Reader")
	}
}

public struct SourcesSettingsView: View {
	private let sourcesRepository: MangaSourcesRepository
	@State private var sources: [MangaSourceInfo] = []
	@State private var isLoading = false

	public init(sourcesRepository: MangaSourcesRepository) {
		self.sourcesRepository = sourcesRepository
	}

	public var body: some View {
		List {
			if isLoading && sources.isEmpty {
				ProgressView("Loading sources...")
			} else if sources.isEmpty {
				Text("No sources registered.")
					.foregroundStyle(AppTheme.textSecondary)
			} else {
				ForEach(sources) { info in
					sourceRow(info)
				}
			}
		}
		.navigationTitle("Sources")
		.task {
			await load()
		}
	}

	@ViewBuilder
	private func sourceRow(_ info: MangaSourceInfo) -> some View {
		Toggle(isOn: Binding(
			get: { info.isEnabled },
			set: { newValue in
				Task {
					try? await sourcesRepository.setEnabled(info.source.name, enabled: newValue)
					await load()
				}
			}
		)) {
			VStack(alignment: .leading, spacing: 2) {
				Text(info.source.title)
					.font(AppTypography.bodyMedium)
				Text("\((info.source.localeIdentifier ?? "multi").uppercased()) • \(info.source.contentType.rawValue.capitalized)")
					.font(AppTypography.micro)
					.foregroundStyle(AppTheme.textSecondary)
			}
		}
	}

	@MainActor
	private func load() async {
		isLoading = true
		sources = (try? await sourcesRepository.getAllSourcesInfo()) ?? []
		isLoading = false
	}
}

public struct BackupSettingsView: View {
	private let backupService: any BackupServiceProtocol
	@State private var exportedURL: URL?
	@State private var showRestoreImporter = false
	@State private var statusMessage: String?
	@State private var isBusy = false

	public init(backupService: any BackupServiceProtocol) {
		self.backupService = backupService
	}

	public var body: some View {
		Form {
			Section("Export Backup (.bk.zip)") {
				Button {
					Task { await exportBackup() }
				} label: {
					Label(isBusy ? "Exporting..." : "Create Backup Archive", systemImage: "square.and.arrow.up")
				}
				.disabled(isBusy)

				if let exportedURL {
					ShareLink(item: exportedURL) {
						Label("Share \(exportedURL.lastPathComponent)", systemImage: "arrow.up.doc")
					}
				}
			}

			Section("Restore Backup (.bk.zip)") {
				Button {
					showRestoreImporter = true
				} label: {
					Label("Import Backup Archive", systemImage: "square.and.arrow.down")
				}
				.disabled(isBusy)
			}

			if let statusMessage {
				Section("Status") {
					Text(statusMessage)
						.font(AppTypography.caption)
						.foregroundStyle(AppTheme.textSecondary)
				}
			}
		}
		.navigationTitle("Backups")
		.fileImporter(
			isPresented: $showRestoreImporter,
			allowedContentTypes: [UTType.zip, UTType(filenameExtension: "bk.zip")].compactMap { $0 },
			allowsMultipleSelection: false
		) { result in
			switch result {
			case .success(let urls):
				if let url = urls.first {
					Task { await restoreBackup(from: url) }
				}
			case .failure(let error):
				statusMessage = "Import failed: \(error.localizedDescription)"
			}
		}
	}

	@MainActor
	private func exportBackup() async {
		guard let service = backupService as? KotatsuBackupService else {
			statusMessage = "Backup service is unavailable."
			return
		}
		isBusy = true
		statusMessage = nil
		do {
			let outURL = FileManager.default.temporaryDirectory
				.appendingPathComponent("kotatsu-backup-\(Int(Date().timeIntervalSince1970)).bk.zip")
			try await service.exportBackup(to: outURL, progress: nil)
			exportedURL = outURL
			statusMessage = "Backup created: \(outURL.lastPathComponent)"
		} catch {
			statusMessage = "Export failed: \(error.localizedDescription)"
		}
		isBusy = false
	}

	@MainActor
	private func restoreBackup(from url: URL) async {
		guard let service = backupService as? KotatsuBackupService else {
			statusMessage = "Backup service is unavailable."
			return
		}
		isBusy = true
		statusMessage = nil
		let accessed = url.startAccessingSecurityScopedResource()
		defer {
			if accessed { url.stopAccessingSecurityScopedResource() }
		}
		do {
			try await service.restoreBackup(from: url, progress: nil)
			statusMessage = "Backup restored successfully."
		} catch {
			statusMessage = "Restore failed: \(error.localizedDescription)"
		}
		isBusy = false
	}
}

public struct NetworkSettingsView: View {
	private let settings: AppSettings
	private let imageLoader: any ImageLoading
	@State private var dohProvider: DoHProviderPreference
	@State private var diskCacheBytes: Int64 = 0

	public init(settings: AppSettings, imageLoader: any ImageLoading) {
		self.settings = settings
		self.imageLoader = imageLoader
		_dohProvider = State(initialValue: settings.dohProvider)
	}

	public var body: some View {
		Form {
			Section("DNS over HTTPS") {
				Picker("DoH Provider", selection: $dohProvider) {
					Text("Disabled").tag(DoHProviderPreference.none)
					Text("Google").tag(DoHProviderPreference.google)
					Text("Cloudflare").tag(DoHProviderPreference.cloudflare)
					Text("AdGuard").tag(DoHProviderPreference.adguard)
					Text("ZeroMS").tag(DoHProviderPreference.zeroMs)
				}
				.onChange(of: dohProvider) { _, val in
					settings.dohProvider = val
					DoHConfigurator.configurePrivacyContext(for: val)
				}
			}

			Section("Image Cache") {
				HStack {
					Text("Disk Cache Size")
					Spacer()
					Text(ByteCountFormatter.string(fromByteCount: diskCacheBytes, countStyle: .file))
						.foregroundStyle(AppTheme.textSecondary)
				}
				Button("Clear Image Cache", role: .destructive) {
					Task {
						await imageLoader.clearMemoryCache()
						await imageLoader.clearDiskCache()
						diskCacheBytes = await imageLoader.diskCacheSizeBytes()
					}
				}
			}
		}
		.navigationTitle("Network & Proxy")
		.task {
			diskCacheBytes = await imageLoader.diskCacheSizeBytes()
		}
	}
}

public struct SecuritySettingsView: View {
	@Bindable private var appState: AppState
	private let historyStore: any HistoryStoreProtocol
	@State private var showClearedAlert = false

	public init(appState: AppState, historyStore: any HistoryStoreProtocol) {
		self.appState = appState
		self.historyStore = historyStore
	}

	public var body: some View {
		Form {
			Section {
				Toggle(
					"Incognito Mode",
					isOn: Binding(
						get: { appState.isIncognitoActive },
						set: { newValue in
							if newValue != appState.isIncognitoActive {
								appState.toggleIncognito()
							}
						}
					)
				)
			} header: {
				Text("Privacy")
			} footer: {
				Text("When enabled, reading progress and history are not recorded.")
			}

			Section("Data") {
				Button("Clear Reading History", role: .destructive) {
					Task {
						try? await historyStore.clearAll()
						showClearedAlert = true
					}
				}
			}
		}
		.navigationTitle("Privacy & Security")
		.alert("History Cleared", isPresented: $showClearedAlert) {
			Button("OK", role: .cancel) {}
		}
	}
}

public struct AboutSettingsView: View {
	private var versionString: String {
		let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
		let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
		return "\(short) (\(build))"
	}

	public init() {}

	public var body: some View {
		Form {
			Section("Application") {
				HStack {
					Text("Name")
					Spacer()
					Text("Kotatsu Redo iOS")
						.foregroundStyle(AppTheme.textSecondary)
				}
				HStack {
					Text("Version")
					Spacer()
					Text(versionString)
						.foregroundStyle(AppTheme.textSecondary)
				}
			}

			Section("Attribution & Privacy") {
				Text("Inspired by Kotatsu-Redo (GPL-3.0). All reading history, library data, and diagnostic logs stay local on your device.")
					.font(AppTypography.caption)
					.foregroundStyle(AppTheme.textSecondary)
			}
		}
		.navigationTitle("About")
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
			message: "\(section.displayTitle) uses local-only storage in this build. External account integrations are not enabled."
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

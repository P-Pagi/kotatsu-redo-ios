import SwiftUI
import KotatsuCore
import KotatsuFeatures

@main
struct KotatsuApp: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
	@State private var container: AppContainer?
	@State private var initError: Error?

	var body: some Scene {
		WindowGroup {
			Group {
				if let container {
					MainShellView(container: container)
						.onOpenURL { url in
							container.router.handleDeepLink(url)
						}
				} else if let initError {
					ErrorStateView(
						title: "Startup Failure",
						message: initError.localizedDescription
					) {
						bootstrap()
					}
				} else {
					LoadingView(message: "Initializing Kotatsu...")
						.task {
							bootstrap()
						}
				}
			}
		}
	}

	@MainActor
	private func bootstrap() {
		do {
			initError = nil
			let args = ProcessInfo.processInfo.arguments
			let isUITesting = args.contains("--uitesting")
			let initialized: AppContainer
			if isUITesting {
				let suiteName = "kotatsu.uitesting.\(UUID().uuidString)"
				let defaults = UserDefaults(suiteName: suiteName)
				initialized = try AppContainer(userDefaults: defaults, inMemoryDatabase: true)
				if args.contains("--uitesting-open-reader-fixture") {
					initialized.router.push(.reader(mangaId: 999_001, chapterId: 999_002, page: 0))
				}
			} else {
				initialized = try AppContainer()
			}
			appDelegate.backgroundCoordinator = initialized.backgroundDownloadCoordinator
			container = initialized
		} catch {
			initError = error
		}
	}
}

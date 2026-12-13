import UIKit
import KotatsuStorage

final class AppDelegate: NSObject, UIApplicationDelegate {
	private var pendingBackgroundHandlers: [String: () -> Void] = [:]

	weak var backgroundCoordinator: BackgroundDownloadCoordinator? {
		didSet {
			flushPendingHandlersIfNeeded()
		}
	}

	func application(
		_ application: UIApplication,
		handleEventsForBackgroundURLSession identifier: String,
		completionHandler: @escaping () -> Void
	) {
		guard identifier == BackgroundDownloadCoordinator.sessionIdentifier else {
			completionHandler()
			return
		}
		if let backgroundCoordinator {
			backgroundCoordinator.setBackgroundCompletionHandler(completionHandler)
		} else {
			pendingBackgroundHandlers[identifier] = completionHandler
		}
	}

	private func flushPendingHandlersIfNeeded() {
		guard let backgroundCoordinator,
		      let handler = pendingBackgroundHandlers.removeValue(forKey: BackgroundDownloadCoordinator.sessionIdentifier) else {
			return
		}
		backgroundCoordinator.setBackgroundCompletionHandler(handler)
	}
}

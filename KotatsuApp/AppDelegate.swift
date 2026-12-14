import UIKit
import UserNotifications
import KotatsuStorage

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
	private var pendingBackgroundHandlers: [String: () -> Void] = [:]
	var onOpenMangaId: ((Int64) -> Void)?

	weak var backgroundCoordinator: BackgroundDownloadCoordinator? {
		didSet {
			flushPendingHandlersIfNeeded()
		}
	}

	func application(
		_ application: UIApplication,
		didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
	) -> Bool {
		UNUserNotificationCenter.current().delegate = self
		return true
	}

	func userNotificationCenter(
		_ center: UNUserNotificationCenter,
		willPresent notification: UNNotification
	) async -> UNNotificationPresentationOptions {
		[.banner, .sound, .badge]
	}

	func userNotificationCenter(
		_ center: UNUserNotificationCenter,
		didReceive response: UNNotificationResponse
	) async {
		let userInfo = response.notification.request.content.userInfo
		if let mangaId = userInfo["mangaId"] as? Int64 {
			await MainActor.run {
				onOpenMangaId?(mangaId)
			}
		} else if let num = userInfo["mangaId"] as? NSNumber {
			await MainActor.run {
				onOpenMangaId?(num.int64Value)
			}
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

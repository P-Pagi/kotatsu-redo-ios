import Foundation
import Observation
import KotatsuCore
import KotatsuParsers

@Observable
@MainActor
public final class ErrorResolutionCoordinator: ErrorResolutionHandling {
	public struct PendingPrompt: Identifiable, Sendable {
		public let id = UUID()
		public let title: String
		public let message: String
		public let actionLabel: String
	}

	public var activePrompt: PendingPrompt?
	private var continuation: CheckedContinuation<Bool, Never>?
	private weak var router: AppRouter?
	private let logger = AppLogger(subsystem: .ui, category: "ErrorResolutionCoordinator")

	public init(router: AppRouter? = nil) {
		self.router = router
	}

	public func attachRouter(_ router: AppRouter) {
		self.router = router
	}

	public func resolve(_ error: Error) async -> Bool {
		logger.warning("Resolving error: \(error.localizedDescription)")
		if let appError = error as? AppError {
			switch appError {
			case .cancelled:
				return false
			case .cloudFlareProtected(let urlString, let sourceName):
				if let url = URL(string: urlString), let router {
					router.presentedSheet = .cloudFlare(url: url, sourceName: sourceName)
				}
				return await presentPrompt(
					title: "Verification Required",
					message: "Cloudflare protection blocked \(sourceName). Complete verification and retry.",
					actionLabel: "Retry"
				)
			case .authRequired(let sourceName):
				return await presentPrompt(
					title: "Sign In Required",
					message: "\(sourceName) requires authentication to continue.",
					actionLabel: "Retry"
				)
			case .proxyConfig(let message):
				router?.selectTab(.settings)
				router?.push(.settingsSection(.network), on: .settings)
				return await presentPrompt(
					title: "Proxy Configuration Error",
					message: message,
					actionLabel: "Retry"
				)
			case .notFound(let urlString):
				if let url = URL(string: urlString), let router {
					router.presentedSheet = .browser(url: url)
				}
				return false
			case .unsupportedSource(let sourceName):
				return await presentPrompt(
					title: "Source Unavailable",
					message: "\(sourceName) is currently unavailable or unsupported.",
					actionLabel: "OK"
				)
			case .scrobblerAuthRequired(let serviceId):
				return await presentPrompt(
					title: "Tracker Sign-In Required",
					message: "Please re-authenticate tracker service #\(serviceId).",
					actionLabel: "Retry"
				)
			case .parser(let sourceName, let message):
				return await presentPrompt(
					title: "Parser Error (\(sourceName))",
					message: message,
					actionLabel: "Retry"
				)
			case .network(let underlying, let statusCode):
				let title = statusCode.map { "Network Error (\($0))" } ?? "Network Error"
				return await presentPrompt(
					title: title,
					message: underlying,
					actionLabel: "Retry"
				)
			case .database(_, let message), .storage(let message):
				return await presentPrompt(
					title: "Storage Error",
					message: message,
					actionLabel: "OK"
				)
			}
		}
		return await presentPrompt(
			title: "Unexpected Error",
			message: error.localizedDescription,
			actionLabel: "Retry"
		)
	}

	public func completePrompt(retry: Bool) {
		activePrompt = nil
		continuation?.resume(returning: retry)
		continuation = nil
	}

	private func presentPrompt(title: String, message: String, actionLabel: String) async -> Bool {
		await withCheckedContinuation { cont in
			self.continuation = cont
			self.activePrompt = PendingPrompt(title: title, message: message, actionLabel: actionLabel)
		}
	}
}

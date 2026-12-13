import Foundation
import Observation
import SwiftUI
import KotatsuCore

public struct ReaderLaunchTarget: Identifiable, Hashable, Sendable {
	public let id = UUID()
	public let mangaId: Int64
	public let chapterId: Int64?
	public let page: Int?

	public init(mangaId: Int64, chapterId: Int64? = nil, page: Int? = nil) {
		self.mangaId = mangaId
		self.chapterId = chapterId
		self.page = page
	}
}

@Observable
@MainActor
public final class AppRouter {
	public var selectedTab: NavItem
	public var paths: [NavItem: NavigationPath]
	public var presentedSheet: ModalSheetRoute?
	public var presentedReader: ReaderLaunchTarget?

	private let logger = AppLogger(subsystem: .ui, category: "AppRouter")

	public init(initialTabs: [NavItem] = NavItem.phase1Defaults) {
		self.selectedTab = initialTabs.first ?? .home
		var initialPaths: [NavItem: NavigationPath] = [:]
		for item in NavItem.allCases {
			initialPaths[item] = NavigationPath()
		}
		self.paths = initialPaths
	}

	public func bindingForPath(of tab: NavItem) -> Binding<NavigationPath> {
		Binding(
			get: { self.paths[tab] ?? NavigationPath() },
			set: { self.paths[tab] = $0 }
		)
	}

	public func push(_ route: AppRoute, on tab: NavItem? = nil) {
		if case .reader(let mangaId, let chapterId, let page) = route {
			presentedReader = ReaderLaunchTarget(mangaId: mangaId, chapterId: chapterId, page: page)
			return
		}
		let targetTab = tab ?? selectedTab
		var path = paths[targetTab] ?? NavigationPath()
		path.append(route)
		paths[targetTab] = path
	}

	public func dismissReader() {
		presentedReader = nil
	}

	public func popToRoot(on tab: NavItem? = nil) {
		let targetTab = tab ?? selectedTab
		paths[targetTab] = NavigationPath()
	}

	public func selectTab(_ tab: NavItem) {
		if selectedTab == tab {
			popToRoot(on: tab)
		} else {
			selectedTab = tab
		}
	}

	public func handleDeepLink(_ url: URL) {
		let target = DeepLinkParser.parse(url)
		logger.info("Handling deep link: \(url.absoluteString)")
		switch target {
		case .manga(let id):
			push(.mangaDetails(mangaId: id))
		case .about:
			selectTab(.settings)
			push(.settingsSection(.about), on: .settings)
		case .syncSettings:
			selectTab(.settings)
			push(.settingsSection(.sync), on: .settings)
		case .resetPassword, .scrobblerAuth, .unsupported:
			break
		}
	}
}

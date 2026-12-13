import XCTest
@testable import KotatsuCore
@testable import KotatsuFeatures

@MainActor
final class KotatsuFeaturesTests: XCTestCase {
	func testAppContainerInitializesWithInMemoryDatabases() throws {
		let suiteName = "test.kotatsu.container.\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suiteName)!
		defer { defaults.removePersistentDomain(forName: suiteName) }

		let container = try AppContainer(userDefaults: defaults, inMemoryDatabase: true)
		XCTAssertEqual(container.appState.preferredColorScheme, .light)
		XCTAssertEqual(container.router.selectedTab, .home)
		XCTAssertEqual(container.backupService.supportedSectionCount(), 17)
	}

	func testRouterNavigationAndDeepLinkState() {
		let router = AppRouter(initialTabs: NavItem.phase1Defaults)
		XCTAssertEqual(router.selectedTab, .home)

		router.push(.mangaDetails(mangaId: 99))
		XCTAssertEqual(router.paths[.home]?.count, 1)

		router.selectTab(.home)
		XCTAssertEqual(router.paths[.home]?.count, 0)

		router.handleDeepLink(URL(string: "kotatsu://sync-settings")!)
		XCTAssertEqual(router.selectedTab, .settings)
		XCTAssertEqual(router.paths[.settings]?.count, 1)
	}
}

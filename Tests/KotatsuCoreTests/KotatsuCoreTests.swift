import XCTest
@testable import KotatsuCore

final class KotatsuCoreTests: XCTestCase {
	func testAppSettingsDefaultsToLightThemeAndPhase1NavItems() {
		let suiteName = "test.kotatsu.settings.\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suiteName)!
		defer { defaults.removePersistentDomain(forName: suiteName) }

		let settings = AppSettings(userDefaults: defaults)
		XCTAssertEqual(settings.themeMode, .light)
		XCTAssertEqual(settings.listMode, .grid)
		XCTAssertEqual(settings.gridSizePercent, 100)
		XCTAssertEqual(settings.mainNavItems, NavItem.phase1Defaults)
		XCTAssertFalse(settings.isIncognitoModeEnabled)
		XCTAssertTrue(settings.isTrackerEnabled)
	}

	func testAppConfigurationDatabaseURLs() {
		let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
		let config = AppConfiguration(
			databaseDirectoryURL: tempDir.appendingPathComponent("Main"),
			communityDatabaseDirectoryURL: tempDir.appendingPathComponent("Community")
		)
		XCTAssertEqual(config.mangaDatabaseURL.lastPathComponent, "kotatsu.sqlite")
		XCTAssertEqual(config.communityDatabaseURL.lastPathComponent, "community.sqlite")
	}

	func testDeepLinkParserRoutes() {
		let mangaURL = URL(string: "kotatsu://manga?id=12345")!
		XCTAssertEqual(DeepLinkParser.parse(mangaURL), .manga(id: 12345))

		let webURL = URL(string: "https://kotatsuredo.app/manga?id=98765")!
		XCTAssertEqual(DeepLinkParser.parse(webURL), .manga(id: 98765))

		let aboutURL = URL(string: "kotatsu://about")!
		XCTAssertEqual(DeepLinkParser.parse(aboutURL), .about)

		let syncURL = URL(string: "kotatsu://sync-settings")!
		XCTAssertEqual(DeepLinkParser.parse(syncURL), .syncSettings)
	}
}

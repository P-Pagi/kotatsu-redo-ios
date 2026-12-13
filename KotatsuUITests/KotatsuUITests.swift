import XCTest

@MainActor
final class KotatsuUITests: XCTestCase {
	override func setUpWithError() throws {
		continueAfterFailure = false
	}

	private func launchApp(extraArguments: [String] = []) -> XCUIApplication {
		let app = XCUIApplication()
		app.launchArguments = ["--uitesting"] + extraArguments
		app.launch()
		return app
	}

	func testAppLaunchesWithEmptyDatabaseAndShowsHomeScreen() {
		let app = launchApp()

		XCTAssertTrue(app.otherElements["home.root"].waitForExistence(timeout: 10), "Home root should appear on launch")
		XCTAssertTrue(app.staticTexts["No Recent Updates"].waitForExistence(timeout: 5), "Empty state should render cleanly")
		XCTAssertTrue(app.buttons["tab.home"].exists)
		XCTAssertTrue(app.buttons["tab.discover"].exists)
		XCTAssertTrue(app.buttons["tab.library"].exists)
		XCTAssertTrue(app.buttons["tab.history"].exists)
		XCTAssertTrue(app.buttons["tab.settings"].exists)
	}

	func testTabNavigationSwitchesBetweenAllPrimaryTabsWithoutCrash() {
		let app = launchApp()
		XCTAssertTrue(app.otherElements["home.root"].waitForExistence(timeout: 10))

		app.buttons["tab.discover"].tap()
		XCTAssertTrue(app.otherElements["discover.root"].waitForExistence(timeout: 5), "Discover screen should appear")

		app.buttons["tab.library"].tap()
		XCTAssertTrue(app.staticTexts["Library"].waitForExistence(timeout: 5), "Library screen should appear")

		app.buttons["tab.history"].tap()
		XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: 5), "History screen should appear")

		app.buttons["tab.settings"].tap()
		XCTAssertTrue(app.otherElements["settings.root"].waitForExistence(timeout: 5), "Settings screen should appear")

		app.buttons["tab.home"].tap()
		XCTAssertTrue(app.otherElements["home.root"].waitForExistence(timeout: 5), "Home screen should reappear")
	}

	func testSearchInterfaceOpensFromHomeAndDiscover() {
		let app = launchApp()
		XCTAssertTrue(app.buttons["home.searchButton"].waitForExistence(timeout: 10))

		app.buttons["home.searchButton"].tap()
		XCTAssertTrue(app.textFields["search.queryField"].waitForExistence(timeout: 5), "Search input should appear")
		XCTAssertTrue(app.buttons["search.sourceFilterButton"].exists)

		// Navigate back to Home, switch to Discover, and open Search from Discover
		app.navigationBars.buttons.element(boundBy: 0).tap()
		app.buttons["tab.discover"].tap()
		XCTAssertTrue(app.buttons["discover.searchButton"].waitForExistence(timeout: 5))
		app.buttons["discover.searchButton"].tap()
		XCTAssertTrue(app.textFields["search.queryField"].waitForExistence(timeout: 5))
	}

	func testLibraryLayoutToggleAndSettingsSectionNavigation() {
		let app = launchApp()
		XCTAssertTrue(app.buttons["tab.library"].waitForExistence(timeout: 10))

		app.buttons["tab.library"].tap()
		XCTAssertTrue(app.buttons["library.layoutToggleButton"].waitForExistence(timeout: 5))
		app.buttons["library.layoutToggleButton"].tap()
		XCTAssertTrue(app.staticTexts["Library"].exists)

		app.buttons["tab.settings"].tap()
		let firstSection = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings.section.")).firstMatch
		XCTAssertTrue(firstSection.waitForExistence(timeout: 5))
		firstSection.tap()
		XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 5) || app.navigationBars.count > 0)
	}

	func testReaderFixtureErrorStateAndDismissal() {
		let app = launchApp(extraArguments: ["--uitesting-open-reader-fixture"])

		// Reader opens with missing/offline fixture manga and renders error state + close button cleanly
		XCTAssertTrue(app.buttons["reader.closeButton"].waitForExistence(timeout: 10), "Reader close button should appear")
		XCTAssertTrue(
			app.otherElements["reader.errorState"].waitForExistence(timeout: 10)
				|| app.staticTexts["Unable to Load"].waitForExistence(timeout: 10),
			"Reader should present safe error state for missing offline fixture"
		)

		app.buttons["reader.closeButton"].tap()
		XCTAssertTrue(app.otherElements["home.root"].waitForExistence(timeout: 5), "Dismissing reader should return to Home")
	}
}

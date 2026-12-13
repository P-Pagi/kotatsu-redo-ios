import XCTest

@MainActor
final class KotatsuUITests: XCTestCase {
	override func setUpWithError() throws {
		continueAfterFailure = false
		executionTimeAllowance = 60
	}

	override func tearDownWithError() throws {
		if testRun?.hasSucceeded == false {
			let screenshot = XCUIScreen.main.screenshot()
			let attachment = XCTAttachment(screenshot: screenshot)
			attachment.name = "FailureScreenshot-\(name)"
			attachment.lifetime = .keepAlways
			add(attachment)
		}
	}

	private func launchApp(extraArguments: [String] = []) -> XCUIApplication {
		let app = XCUIApplication()
		app.launchArguments = ["--uitesting"] + extraArguments
		app.launch()
		XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15), "App should launch to foreground within 15s")
		return app
	}

	func testAppLaunchesWithEmptyDatabaseAndShowsHomeScreen() {
		let app = launchApp()

		XCTAssertTrue(app.staticTexts["No Recent Updates"].waitForExistence(timeout: 10), "Home empty state should appear on launch")
		XCTAssertTrue(app.buttons["home.searchButton"].exists)
		XCTAssertTrue(app.buttons["tab.home"].exists)
		XCTAssertTrue(app.buttons["tab.discover"].exists)
		XCTAssertTrue(app.buttons["tab.library"].exists)
		XCTAssertTrue(app.buttons["tab.history"].exists)
		XCTAssertTrue(app.buttons["tab.settings"].exists)
	}

	func testTabNavigationSwitchesBetweenAllPrimaryTabsWithoutCrash() {
		let app = launchApp()
		XCTAssertTrue(app.buttons["tab.discover"].waitForExistence(timeout: 10))

		app.buttons["tab.discover"].tap()
		XCTAssertTrue(app.staticTexts["Discover"].waitForExistence(timeout: 5), "Discover screen should appear")

		app.buttons["tab.library"].tap()
		XCTAssertTrue(app.staticTexts["Library"].waitForExistence(timeout: 5), "Library screen should appear")

		app.buttons["tab.history"].tap()
		XCTAssertTrue(app.staticTexts["History"].waitForExistence(timeout: 5), "History screen should appear")

		app.buttons["tab.settings"].tap()
		XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 5), "Settings screen should appear")

		app.buttons["tab.home"].tap()
		XCTAssertTrue(app.staticTexts["No Recent Updates"].waitForExistence(timeout: 5), "Home screen should reappear")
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
		XCTAssertTrue(app.navigationBars.count > 0)
	}

	func testReaderFixtureErrorStateAndDismissal() {
		let app = launchApp(extraArguments: ["--uitesting-open-reader-fixture"])

		// Reader opens with missing/offline fixture manga and renders error state + close button cleanly
		XCTAssertTrue(app.buttons["reader.closeButton"].waitForExistence(timeout: 10), "Reader close button should appear")
		XCTAssertTrue(app.staticTexts["Unable to Load"].waitForExistence(timeout: 10), "Reader should present safe error state")

		app.buttons["reader.closeButton"].tap()
		XCTAssertTrue(app.staticTexts["No Recent Updates"].waitForExistence(timeout: 5), "Dismissing reader should return to Home")
	}

	func testSeededLibraryDisplaysMangaAndNavigatesToDetails() {
		let app = launchApp(extraArguments: ["--uitesting-seed-fixture"])
		XCTAssertTrue(app.buttons["tab.library"].waitForExistence(timeout: 10))

		app.buttons["tab.library"].tap()
		let mangaButton = app.buttons["library.item.888001"]
		XCTAssertTrue(mangaButton.waitForExistence(timeout: 8), "Seeded fixture manga should appear in Library")
		XCTAssertTrue(app.staticTexts["Fixture E2E Manga"].exists)

		mangaButton.tap()
		XCTAssertTrue(app.buttons["Start Reading"].waitForExistence(timeout: 8), "MangaDetailsView should display Start Reading button")
		XCTAssertTrue(
			app.buttons["Chapter 1: Awakening"].waitForExistence(timeout: 5)
				|| app.staticTexts["Chapter 1: Awakening"].exists,
			"MangaDetailsView should display seeded chapter"
		)
	}

	func testSeededReaderNavigatesPagesAndChaptersWithProgressRestoration() {
		let app = launchApp(extraArguments: ["--uitesting-seed-fixture"])
		XCTAssertTrue(app.buttons["tab.library"].waitForExistence(timeout: 10))

		app.buttons["tab.library"].tap()
		let mangaButton = app.buttons["library.item.888001"]
		XCTAssertTrue(mangaButton.waitForExistence(timeout: 8))
		mangaButton.tap()

		let startButton = app.buttons["Start Reading"]
		XCTAssertTrue(startButton.waitForExistence(timeout: 8))
		startButton.tap()

		// Wait for Reader pages to load (bottom page pill button displays "1 / 3")
		let pagePill = app.buttons["reader.pagePill"]
		XCTAssertTrue(pagePill.waitForExistence(timeout: 10), "Reader should load 3 fixture pages and display page pill")
		XCTAssertEqual(pagePill.label, "1 / 3")

		// Swipe left in LTR mode to advance to page 2
		app.swipeLeft()
		let page2Expectation = XCTNSPredicateExpectation(
			predicate: NSPredicate(format: "label == %@", "2 / 3"),
			object: pagePill
		)
		let page2Result = XCTWaiter.wait(for: [page2Expectation], timeout: 5)
		XCTAssertEqual(page2Result, .completed, "Swiping left should advance page pill to 2 / 3")

		// Tap the bottom page pill to toggle Reader toolbar & progress slider
		pagePill.tap()
		let closeBtn = app.buttons["reader.closeButton"]
		XCTAssertTrue(closeBtn.waitForExistence(timeout: 5), "Tapping page pill should reveal Reader toolbar and closeButton")

		// Switch to next chapter via toolbar button
		let nextChapterBtn = app.buttons["reader.nextChapterButton"]
		if nextChapterBtn.waitForExistence(timeout: 3) && nextChapterBtn.isEnabled {
			nextChapterBtn.tap()
			XCTAssertTrue(app.staticTexts["Chapter 2: Rising"].waitForExistence(timeout: 5), "Should switch to Chapter 2")
		}

		// Close Reader and verify progress is saved (Continue Reading appears on details)
		closeBtn.tap()
		XCTAssertTrue(app.buttons["Continue Reading"].waitForExistence(timeout: 8), "Closing Reader should flush progress so Continue Reading appears")
	}
}

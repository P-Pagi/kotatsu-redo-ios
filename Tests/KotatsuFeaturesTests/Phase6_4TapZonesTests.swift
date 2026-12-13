import XCTest
import UIKit
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuNetwork
@testable import KotatsuParsers
@testable import KotatsuReader
@testable import KotatsuFeatures

final class Phase6_4TapZonesTests: XCTestCase {
	func testTapGridLTRAndRTLMapping() {
		// Standard LTR: left -> prev, center -> toggleToolbar, right -> next
		XCTAssertEqual(
			TapGridDispatcher.resolveAction(
				normalizedPoint: CGPoint(x: 0.1, y: 0.5),
				mode: .standard,
				isZoomed: false,
				isTapZonesEnabled: true,
				edgeWidth: 0.25,
				centerAction: .toggleToolbar
			),
			.previousPage
		)
		XCTAssertEqual(
			TapGridDispatcher.resolveAction(
				normalizedPoint: CGPoint(x: 0.5, y: 0.5),
				mode: .standard,
				isZoomed: false,
				isTapZonesEnabled: true,
				edgeWidth: 0.25,
				centerAction: .toggleToolbar
			),
			.toggleToolbar
		)
		XCTAssertEqual(
			TapGridDispatcher.resolveAction(
				normalizedPoint: CGPoint(x: 0.9, y: 0.5),
				mode: .standard,
				isZoomed: false,
				isTapZonesEnabled: true,
				edgeWidth: 0.25,
				centerAction: .toggleToolbar
			),
			.nextPage
		)

		// Reversed RTL: left -> next, right -> prev
		XCTAssertEqual(
			TapGridDispatcher.resolveAction(
				normalizedPoint: CGPoint(x: 0.1, y: 0.5),
				mode: .reversed,
				isZoomed: false,
				isTapZonesEnabled: true,
				edgeWidth: 0.25,
				centerAction: .toggleToolbar
			),
			.nextPage
		)
		XCTAssertEqual(
			TapGridDispatcher.resolveAction(
				normalizedPoint: CGPoint(x: 0.9, y: 0.5),
				mode: .reversed,
				isZoomed: false,
				isTapZonesEnabled: true,
				edgeWidth: 0.25,
				centerAction: .toggleToolbar
			),
			.previousPage
		)
	}

	func testZoomedWebtoonAndDisabledTapZonesBehavior() {
		// Zoomed in: edge tap must NOT flip page
		XCTAssertEqual(
			TapGridDispatcher.resolveAction(
				normalizedPoint: CGPoint(x: 0.95, y: 0.5),
				mode: .standard,
				isZoomed: true,
				isTapZonesEnabled: true,
				edgeWidth: 0.25,
				centerAction: .toggleToolbar
			),
			.toggleToolbar
		)

		// Webtoon: single tap anywhere toggles toolbar, never jumps pages
		XCTAssertEqual(
			TapGridDispatcher.resolveAction(
				normalizedPoint: CGPoint(x: 0.95, y: 0.5),
				mode: .webtoon,
				isZoomed: false,
				isTapZonesEnabled: true,
				edgeWidth: 0.25,
				centerAction: .toggleToolbar
			),
			.toggleToolbar
		)

		// Disabled tap zones: single tap toggles toolbar
		XCTAssertEqual(
			TapGridDispatcher.resolveAction(
				normalizedPoint: CGPoint(x: 0.05, y: 0.5),
				mode: .standard,
				isZoomed: false,
				isTapZonesEnabled: false,
				edgeWidth: 0.25,
				centerAction: .toggleToolbar
			),
			.toggleToolbar
		)
	}

	@MainActor
	func testZoomableImageScrollViewGestureRecognizerPriority() {
		let image = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 200)).image { _ in }
		let representable = ZoomableImageScrollView(image: image, zoomMode: .fitCenter)
		let coordinator = representable.makeCoordinator()
		let scrollView = representable.makeConfiguredScrollView(coordinator: coordinator)

		let taps = scrollView.gestureRecognizers?.compactMap { $0 as? UITapGestureRecognizer } ?? []
		let singleTap = taps.first(where: { $0.numberOfTapsRequired == 1 })
		let doubleTap = taps.first(where: { $0.numberOfTapsRequired == 2 })

		XCTAssertNotNil(singleTap)
		XCTAssertNotNil(doubleTap)
		XCTAssertTrue(singleTap?.delaysTouchesBegan == false)
		XCTAssertEqual(scrollView.isScrollEnabled, false)
	}

	func testTapZoneSettingsPersistInAppSettings() {
		let suite = "test.p64.tap.\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }

		let settings = AppSettings(userDefaults: defaults)
		XCTAssertTrue(settings.isTapZonesEnabled)
		XCTAssertEqual(settings.tapZoneEdgeWidth, 0.25, accuracy: 0.001)
		XCTAssertEqual(settings.tapZoneCenterActionRaw, "TOGGLE_UI")

		settings.isTapZonesEnabled = false
		settings.tapZoneEdgeWidth = 0.35
		settings.tapZoneCenterActionRaw = "NONE"

		let reloaded = AppSettings(userDefaults: defaults)
		XCTAssertFalse(reloaded.isTapZonesEnabled)
		XCTAssertEqual(reloaded.tapZoneEdgeWidth, 0.35, accuracy: 0.001)
		XCTAssertEqual(reloaded.tapZoneCenterActionRaw, "NONE")
	}
}

import XCTest
import UIKit
@testable import KotatsuCore
@testable import KotatsuNetwork
@testable import KotatsuReader

final class Phase6_3ZoomTests: XCTestCase {
	func testAspectFitGeometryInPortraitAndLandscape() {
		// Portrait image (1000x2000) in portrait viewport (400x800) -> fills 400x800
		let r1 = ImageCoordinateSystem.aspectFitRect(
			imageSize: CGSize(width: 1000, height: 2000),
			in: CGSize(width: 400, height: 800)
		)
		XCTAssertEqual(r1.width, 400, accuracy: 0.01)
		XCTAssertEqual(r1.height, 800, accuracy: 0.01)

		// Landscape image (2000x1000) in portrait viewport (400x800) -> 400x200
		let r2 = ImageCoordinateSystem.aspectFitRect(
			imageSize: CGSize(width: 2000, height: 1000),
			in: CGSize(width: 400, height: 800)
		)
		XCTAssertEqual(r2.width, 400, accuracy: 0.01)
		XCTAssertEqual(r2.height, 200, accuracy: 0.01)

		// Portrait image (1000x2000) in landscape viewport (800x400) -> 200x400
		let r3 = ImageCoordinateSystem.aspectFitRect(
			imageSize: CGSize(width: 1000, height: 2000),
			in: CGSize(width: 800, height: 400)
		)
		XCTAssertEqual(r3.width, 200, accuracy: 0.01)
		XCTAssertEqual(r3.height, 400, accuracy: 0.01)
	}

	func testCenteredContentInsetAndPanClamping() {
		let viewport = CGSize(width: 400, height: 800)
		let smallContent = CGSize(width: 400, height: 200)
		let inset = ImageCoordinateSystem.centeredContentInset(viewportSize: viewport, contentSize: smallContent)
		XCTAssertEqual(inset.left, 0, accuracy: 0.01)
		XCTAssertEqual(inset.top, 300, accuracy: 0.01)

		// At 3x zoom on 400x800 content -> 1200x2400
		let zoomedContent = CGSize(width: 1200, height: 2400)
		let zoomedInset = ImageCoordinateSystem.centeredContentInset(viewportSize: viewport, contentSize: zoomedContent)
		XCTAssertEqual(zoomedInset, .zero)

		let clampedNegative = ImageCoordinateSystem.clampedContentOffset(
			CGPoint(x: -100, y: -50),
			viewportSize: viewport,
			contentSize: zoomedContent,
			contentInset: zoomedInset
		)
		XCTAssertEqual(clampedNegative, .zero)

		let clampedMax = ImageCoordinateSystem.clampedContentOffset(
			CGPoint(x: 9999, y: 9999),
			viewportSize: viewport,
			contentSize: zoomedContent,
			contentInset: zoomedInset
		)
		XCTAssertEqual(clampedMax.x, 800, accuracy: 0.01)
		XCTAssertEqual(clampedMax.y, 1600, accuracy: 0.01)
	}

	func testDoubleTapAnchorAndNormalizedCoordinateRoundTrip() {
		let viewport = CGSize(width: 400, height: 800)
		let imageSize = CGSize(width: 1000, height: 2000)

		let targetRect = ImageCoordinateSystem.doubleTapTargetRect(
			at: CGPoint(x: 200, y: 400),
			viewportSize: viewport,
			targetScale: 2.5
		)
		XCTAssertEqual(targetRect.width, 160, accuracy: 0.01)
		XCTAssertEqual(targetRect.height, 320, accuracy: 0.01)
		XCTAssertEqual(targetRect.midX, 200, accuracy: 0.01)
		XCTAssertEqual(targetRect.midY, 400, accuracy: 0.01)

		// Zoomed 3.0x and panned to (300, 500)
		let state = ZoomViewportState(
			viewportSize: viewport,
			imageSize: imageSize,
			zoomScale: 3.0,
			contentOffset: CGPoint(x: 300, y: 500),
			contentInset: .zero
		)

		let screenPoint = CGPoint(x: 150, y: 250)
		let normalized = ImageCoordinateSystem.screenToNormalized(screenPoint, state: state)
		XCTAssertNotNil(normalized)
		if let normalized {
			XCTAssertEqual(normalized.x, (150.0 + 300.0) / 3.0 / 400.0, accuracy: 0.0001)
			XCTAssertEqual(normalized.y, (250.0 + 500.0) / 3.0 / 800.0, accuracy: 0.0001)

			let backToScreen = ImageCoordinateSystem.normalizedToScreen(normalized, state: state)
			XCTAssertEqual(backToScreen.x, screenPoint.x, accuracy: 0.01)
			XCTAssertEqual(backToScreen.y, screenPoint.y, accuracy: 0.01)
		}
	}

	func testImageDownsamplerCapsOversizedImages() throws {
		let largeData = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 300)).pngData { _ in }
		let decoded = ImageDownsampler.decodeImage(from: largeData, maxPixelDimension: 200)
		XCTAssertNotNil(decoded)
		if let decoded {
			XCTAssertLessThanOrEqual(max(decoded.size.width, decoded.size.height), 200.5)
		}
	}

	func testAppSettingsZoomPreferencesPersist() {
		let suite = "test.p63.zoom.\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }

		let settings = AppSettings(userDefaults: defaults)
		XCTAssertEqual(settings.readerMaxZoomScale, 5.0)
		XCTAssertEqual(settings.readerDoubleTapZoomScale, 2.5)
		XCTAssertTrue(settings.resetZoomOnPageChange)

		settings.readerMaxZoomScale = 6.5
		settings.readerDoubleTapZoomScale = 3.0
		settings.resetZoomOnPageChange = false

		let reloaded = AppSettings(userDefaults: defaults)
		XCTAssertEqual(reloaded.readerMaxZoomScale, 6.5)
		XCTAssertEqual(reloaded.readerDoubleTapZoomScale, 3.0)
		XCTAssertFalse(reloaded.resetZoomOnPageChange)
	}
}

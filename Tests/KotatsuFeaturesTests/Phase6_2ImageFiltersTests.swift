import XCTest
import UIKit
@testable import KotatsuCore
@testable import KotatsuReader
@testable import KotatsuFeatures

final class Phase6_2ImageFiltersTests: XCTestCase {
	private func makeSampleImage(width: Int = 64, height: Int = 64) -> UIImage {
		let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
		return renderer.image { ctx in
			UIColor(red: 0.8, green: 0.4, blue: 0.2, alpha: 1.0).setFill()
			ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
		}
	}

	func testIdentityFilterReturnsOriginalImageWithoutModification() async throws {
		let pipeline = ImageFilterPipeline()
		let original = makeSampleImage()

		let disabled = ImageFilterConfiguration(isEnabled: false, brightness: 0.3, isInverted: true)
		XCTAssertTrue(disabled.isIdentity)
		let resultDisabled = try await pipeline.apply(disabled, to: original, pageId: 1)
		XCTAssertTrue(resultDisabled === original)

		let neutral = ImageFilterConfiguration(isEnabled: true)
		XCTAssertTrue(neutral.isIdentity)
		let resultNeutral = try await pipeline.apply(neutral, to: original, pageId: 1)
		XCTAssertTrue(resultNeutral === original)
	}

	func testFilterCacheKeysDifferByParameters() {
		let a = ImageFilterConfiguration(isEnabled: true, brightness: 0.2)
		let b = ImageFilterConfiguration(isEnabled: true, brightness: 0.3)
		let c = ImageFilterConfiguration(isEnabled: true, isGrayscale: true, isInverted: true)

		XCTAssertNotEqual(a.cacheKey(for: 10), b.cacheKey(for: 10))
		XCTAssertNotEqual(a.cacheKey(for: 10), c.cacheKey(for: 10))
		XCTAssertNotEqual(a.cacheKey(for: 10), a.cacheKey(for: 11))
	}

	func testAllFiltersAndCombinationsPreserveImageDimensions() async throws {
		let pipeline = ImageFilterPipeline()
		let original = makeSampleImage(width: 80, height: 120)

		let configs: [ImageFilterConfiguration] = [
			ImageFilterConfiguration(isEnabled: true, brightness: 0.25),
			ImageFilterConfiguration(isEnabled: true, contrast: 1.5),
			ImageFilterConfiguration(isEnabled: true, saturation: 0.5),
			ImageFilterConfiguration(isEnabled: true, isGrayscale: true),
			ImageFilterConfiguration(isEnabled: true, isSepia: true),
			ImageFilterConfiguration(isEnabled: true, isInverted: true),
			ImageFilterConfiguration(
				isEnabled: true,
				brightness: -0.1,
				contrast: 1.3,
				saturation: 0.8,
				isGrayscale: true,
				isSepia: false,
				isInverted: true
			),
		]

		for (idx, cfg) in configs.enumerated() {
			let filtered = try await pipeline.apply(cfg, to: original, pageId: Int64(idx + 1))
			XCTAssertEqual(filtered.size.width, original.size.width, accuracy: 0.5)
			XCTAssertEqual(filtered.size.height, original.size.height, accuracy: 0.5)
		}
	}

	func testFilterTaskCancellation() async {
		let pipeline = ImageFilterPipeline()
		let original = makeSampleImage()
		let cfg = ImageFilterConfiguration(isEnabled: true, isInverted: true)

		let task = Task {
			try await pipeline.apply(cfg, to: original, pageId: 99)
		}
		task.cancel()
		_ = try? await task.value
		await pipeline.clearCache()
	}

	@MainActor
	func testAppSettingsImageFilterPersistence() {
		let suite = "test.p62.filter.\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }

		let settings = AppSettings(userDefaults: defaults)
		XCTAssertFalse(settings.isImageFilterEnabled)
		XCTAssertEqual(settings.imageFilterBrightness, 0.0, accuracy: 0.001)
		XCTAssertEqual(settings.imageFilterContrast, 1.0, accuracy: 0.001)
		XCTAssertEqual(settings.imageFilterSaturation, 1.0, accuracy: 0.001)

		settings.isImageFilterEnabled = true
		settings.imageFilterBrightness = 0.2
		settings.imageFilterContrast = 1.4
		settings.imageFilterSaturation = 0.7
		settings.imageFilterGrayscale = true
		settings.imageFilterSepia = true
		settings.imageFilterInverted = true

		let reloaded = AppSettings(userDefaults: defaults)
		XCTAssertTrue(reloaded.isImageFilterEnabled)
		XCTAssertEqual(reloaded.imageFilterBrightness, 0.2, accuracy: 0.001)
		XCTAssertEqual(reloaded.imageFilterContrast, 1.4, accuracy: 0.001)
		XCTAssertEqual(reloaded.imageFilterSaturation, 0.7, accuracy: 0.001)
		XCTAssertTrue(reloaded.imageFilterGrayscale)
		XCTAssertTrue(reloaded.imageFilterSepia)
		XCTAssertTrue(reloaded.imageFilterInverted)
	}
}

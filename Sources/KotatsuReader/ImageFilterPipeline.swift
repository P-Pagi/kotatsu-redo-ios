import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import Metal
import UIKit

public struct ImageFilterConfiguration: Equatable, Hashable, Codable, Sendable {
	public var isEnabled: Bool
	public var brightness: Double
	public var contrast: Double
	public var saturation: Double
	public var isGrayscale: Bool
	public var isSepia: Bool
	public var isInverted: Bool

	public static let `default` = ImageFilterConfiguration()

	public init(
		isEnabled: Bool = false,
		brightness: Double = 0.0,
		contrast: Double = 1.0,
		saturation: Double = 1.0,
		isGrayscale: Bool = false,
		isSepia: Bool = false,
		isInverted: Bool = false
	) {
		self.isEnabled = isEnabled
		self.brightness = min(0.5, max(-0.5, brightness))
		self.contrast = min(2.0, max(0.5, contrast))
		self.saturation = min(2.0, max(0.0, saturation))
		self.isGrayscale = isGrayscale
		self.isSepia = isSepia
		self.isInverted = isInverted
	}

	public var isIdentity: Bool {
		guard isEnabled else { return true }
		return abs(brightness) < 0.001
			&& abs(contrast - 1.0) < 0.001
			&& abs(saturation - 1.0) < 0.001
			&& !isGrayscale
			&& !isSepia
			&& !isInverted
	}

	public var parameterSignature: String {
		guard !isIdentity else { return "identity" }
		return String(
			format: "b=%.2f|c=%.2f|s=%.2f|g=%d|p=%d|i=%d",
			brightness,
			contrast,
			saturation,
			isGrayscale ? 1 : 0,
			isSepia ? 1 : 0,
			isInverted ? 1 : 0
		)
	}

	public func cacheKey(for pageId: Int64) -> String {
		"\(pageId):\(parameterSignature)"
	}
}

public actor ImageFilterPipeline {
	private let context: CIContext
	private let cache: NSCache<NSString, UIImage>

	public init(
		maxCachedPages: Int = 4,
		memoryLimitBytes: Int = 48 * 1024 * 1024
	) {
		if let device = MTLCreateSystemDefaultDevice() {
			self.context = CIContext(mtlDevice: device, options: [
				.cacheIntermediates: false,
				.priorityRequestLow: false,
			])
		} else {
			self.context = CIContext(options: [
				.useSoftwareRenderer: false,
				.cacheIntermediates: false,
			])
		}

		let lru = NSCache<NSString, UIImage>()
		lru.countLimit = maxCachedPages
		lru.totalCostLimit = memoryLimitBytes
		self.cache = lru
	}

	public func clearCache() {
		cache.removeAllObjects()
	}

	public func apply(
		_ config: ImageFilterConfiguration,
		to image: UIImage,
		pageId: Int64
	) async throws -> UIImage {
		if config.isIdentity {
			return image
		}

		let key = config.cacheKey(for: pageId) as NSString
		if let cached = cache.object(forKey: key) {
			return cached
		}

		try Task.checkCancellation()

		guard let inputCI = CIImage(image: image) else {
			return image
		}

		var current = inputCI

		// 1. Color controls (brightness, contrast, saturation)
		if abs(config.brightness) >= 0.001 || abs(config.contrast - 1.0) >= 0.001 || abs(config.saturation - 1.0) >= 0.001 {
			let controls = CIFilter.colorControls()
			controls.inputImage = current
			controls.brightness = Float(config.brightness)
			controls.contrast = Float(config.contrast)
			controls.saturation = Float(config.saturation)
			if let output = controls.outputImage {
				current = output
			}
		}

		// 2. Grayscale
		if config.isGrayscale {
			let mono = CIFilter.colorMonochrome()
			mono.inputImage = current
			mono.color = CIColor(red: 0.5, green: 0.5, blue: 0.5)
			mono.intensity = 1.0
			if let output = mono.outputImage {
				current = output
			}
		}

		// 3. Sepia
		if config.isSepia {
			let sepia = CIFilter.sepiaTone()
			sepia.inputImage = current
			sepia.intensity = 0.8
			if let output = sepia.outputImage {
				current = output
			}
		}

		// 4. Invert
		if config.isInverted {
			let invert = CIFilter.colorInvert()
			invert.inputImage = current
			if let output = invert.outputImage {
				current = output
			}
		}

		try Task.checkCancellation()

		guard let cgImage = context.createCGImage(current, from: inputCI.extent) else {
			return image
		}

		try Task.checkCancellation()

		let result = UIImage(cgImage: cgImage, scale: image.scale, orientation: image.imageOrientation)
		let cost = cgImage.bytesPerRow * cgImage.height
		cache.setObject(result, forKey: key, cost: cost)
		return result
	}
}

import Foundation
import ImageIO
import UIKit

public enum ImageDownsampler {
	/// Default maximum pixel dimension on either axis before downsampling is applied,
	/// balancing crispness at 5x zoom with iOS memory limits.
	public static let defaultMaxPixelDimension: CGFloat = 4096

	public static func decodeImage(
		from data: Data,
		maxPixelDimension: CGFloat = defaultMaxPixelDimension
	) -> UIImage? {
		let options: [CFString: Any] = [
			kCGImageSourceShouldCache: false,
		]
		guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary) else {
			return UIImage(data: data)
		}
		return decodeFromSource(source, maxPixelDimension: maxPixelDimension) ?? UIImage(data: data)
	}

	public static func decodeImage(
		at fileURL: URL,
		maxPixelDimension: CGFloat = defaultMaxPixelDimension
	) -> UIImage? {
		let options: [CFString: Any] = [
			kCGImageSourceShouldCache: false,
		]
		guard let source = CGImageSourceCreateWithURL(fileURL as CFURL, options as CFDictionary) else {
			return nil
		}
		return decodeFromSource(source, maxPixelDimension: maxPixelDimension)
	}

	private static func decodeFromSource(
		_ source: CGImageSource,
		maxPixelDimension: CGFloat
	) -> UIImage? {
		if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
		   let width = props[kCGImagePropertyPixelWidth] as? CGFloat,
		   let height = props[kCGImagePropertyPixelHeight] as? CGFloat {
			let maxDim = max(width, height)
			let pixelCount = width * height
			let isTallWebtoonStrip = width > 0 && height >= width * 1.8 && width <= 2400 && pixelCount <= 20_000_000 && maxDim <= 16_384
			if maxDim <= maxPixelDimension || (maxPixelDimension == defaultMaxPixelDimension && isTallWebtoonStrip) {
				let fullOptions: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: true]
				if let cgImage = CGImageSourceCreateImageAtIndex(source, 0, fullOptions as CFDictionary) {
					return UIImage(cgImage: cgImage)
				}
			}
		}

		let downsampleOptions: [CFString: Any] = [
			kCGImageSourceCreateThumbnailFromImageAlways: true,
			kCGImageSourceShouldCacheImmediately: true,
			kCGImageSourceCreateThumbnailWithTransform: true,
			kCGImageSourceThumbnailMaxPixelSize: maxPixelDimension,
		]
		guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, downsampleOptions as CFDictionary) else {
			return nil
		}
		return UIImage(cgImage: cgImage)
	}
}

import CoreGraphics
import Foundation
import UIKit

/// Snapshot of a zoomable image viewport used for deterministic coordinate conversions
/// across Advanced Zoom, Tap Zones, Scribble-to-Erase, and Image Filters.
public struct ZoomViewportState: Equatable, Sendable {
	public let viewportSize: CGSize
	public let imageSize: CGSize
	public let zoomScale: CGFloat
	public let contentOffset: CGPoint
	public let contentInset: UIEdgeInsets

	public init(
		viewportSize: CGSize,
		imageSize: CGSize,
		zoomScale: CGFloat = 1.0,
		contentOffset: CGPoint = .zero,
		contentInset: UIEdgeInsets = .zero
	) {
		self.viewportSize = viewportSize
		self.imageSize = imageSize
		self.zoomScale = max(0.01, zoomScale)
		self.contentOffset = contentOffset
		self.contentInset = contentInset
	}
}

public enum ImageCoordinateSystem {
	/// Computes the unscaled aspect-fit rect of an image inside a viewport.
	public static func aspectFitRect(imageSize: CGSize, in viewportSize: CGSize) -> CGRect {
		guard imageSize.width > 0, imageSize.height > 0,
		      viewportSize.width > 0, viewportSize.height > 0 else {
			return .zero
		}
		let widthRatio = viewportSize.width / imageSize.width
		let heightRatio = viewportSize.height / imageSize.height
		let scale = min(widthRatio, heightRatio)
		let fittedWidth = imageSize.width * scale
		let fittedHeight = imageSize.height * scale
		return CGRect(x: 0, y: 0, width: fittedWidth, height: fittedHeight)
	}

	/// Computes `UIEdgeInsets` that center `contentSize` inside `viewportSize`
	/// whenever the scaled image is smaller than the viewport on either axis.
	public static func centeredContentInset(viewportSize: CGSize, contentSize: CGSize) -> UIEdgeInsets {
		let horizontal = max(0, (viewportSize.width - contentSize.width) * 0.5)
		let vertical = max(0, (viewportSize.height - contentSize.height) * 0.5)
		return UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
	}

	/// Clamps a `contentOffset` so panning never exposes invalid empty space beyond image bounds.
	public static func clampedContentOffset(
		_ offset: CGPoint,
		viewportSize: CGSize,
		contentSize: CGSize,
		contentInset: UIEdgeInsets
	) -> CGPoint {
		let minX = -contentInset.left
		let maxX = max(minX, contentSize.width - viewportSize.width + contentInset.right)
		let minY = -contentInset.top
		let maxY = max(minY, contentSize.height - viewportSize.height + contentInset.bottom)
		return CGPoint(
			x: min(maxX, max(minX, offset.x)),
			y: min(maxY, max(minY, offset.y))
		)
	}

	/// Computes the target rect in unscaled image-view coordinates for `UIScrollView.zoom(to:animated:)`,
	/// keeping `anchorPoint` centered under the user's finger.
	public static func doubleTapTargetRect(
		at anchorPoint: CGPoint,
		viewportSize: CGSize,
		targetScale: CGFloat
	) -> CGRect {
		let safeScale = max(1.0, targetScale)
		let width = viewportSize.width / safeScale
		let height = viewportSize.height / safeScale
		return CGRect(
			x: anchorPoint.x - width * 0.5,
			y: anchorPoint.y - height * 0.5,
			width: width,
			height: height
		)
	}

	/// Converts a point in screen/viewport coordinates to `UIScrollView` content coordinates.
	public static func screenToScrollView(_ screenPoint: CGPoint, contentOffset: CGPoint) -> CGPoint {
		CGPoint(x: screenPoint.x + contentOffset.x, y: screenPoint.y + contentOffset.y)
	}

	/// Converts a point in `UIScrollView` content coordinates to unscaled image-space coordinates.
	public static func scrollViewToUnscaledImageSpace(_ scrollPoint: CGPoint, zoomScale: CGFloat) -> CGPoint {
		let safeScale = max(0.01, zoomScale)
		return CGPoint(x: scrollPoint.x / safeScale, y: scrollPoint.y / safeScale)
	}

	/// Converts a point in unscaled image-space coordinates to normalized `[0.0...1.0]` image coordinates.
	/// Returns `nil` if `unscaledImageRect` is empty or the point lies outside the image when `clamp == false`.
	public static func imageSpaceToNormalized(
		_ point: CGPoint,
		unscaledImageRect: CGRect,
		clamp: Bool = false
	) -> CGPoint? {
		guard unscaledImageRect.width > 0, unscaledImageRect.height > 0 else { return nil }
		let nx = (point.x - unscaledImageRect.minX) / unscaledImageRect.width
		let ny = (point.y - unscaledImageRect.minY) / unscaledImageRect.height
		if clamp {
			return CGPoint(x: min(1.0, max(0.0, nx)), y: min(1.0, max(0.0, ny)))
		}
		guard nx >= 0, nx <= 1, ny >= 0, ny <= 1 else { return nil }
		return CGPoint(x: nx, y: ny)
	}

	/// Converts normalized `[0.0...1.0]` image coordinates back into unscaled image-space coordinates.
	public static func normalizedToImageSpace(
		_ normalized: CGPoint,
		unscaledImageRect: CGRect
	) -> CGPoint {
		CGPoint(
			x: unscaledImageRect.minX + normalized.x * unscaledImageRect.width,
			y: unscaledImageRect.minY + normalized.y * unscaledImageRect.height
		)
	}

	/// End-to-end conversion from viewport/screen coordinates to normalized `[0.0...1.0]` image coordinates.
	public static func screenToNormalized(
		_ screenPoint: CGPoint,
		state: ZoomViewportState,
		clamp: Bool = false
	) -> CGPoint? {
		let unscaledRect = aspectFitRect(imageSize: state.imageSize, in: state.viewportSize)
		let scrollPoint = screenToScrollView(screenPoint, contentOffset: state.contentOffset)
		let unscaledPoint = scrollViewToUnscaledImageSpace(scrollPoint, zoomScale: state.zoomScale)
		return imageSpaceToNormalized(unscaledPoint, unscaledImageRect: unscaledRect, clamp: clamp)
	}

	/// End-to-end conversion from normalized `[0.0...1.0]` image coordinates to viewport/screen coordinates.
	public static func normalizedToScreen(
		_ normalized: CGPoint,
		state: ZoomViewportState
	) -> CGPoint {
		let unscaledRect = aspectFitRect(imageSize: state.imageSize, in: state.viewportSize)
		let unscaledPoint = normalizedToImageSpace(normalized, unscaledImageRect: unscaledRect)
		return CGPoint(
			x: unscaledPoint.x * state.zoomScale - state.contentOffset.x,
			y: unscaledPoint.y * state.zoomScale - state.contentOffset.y
		)
	}
}

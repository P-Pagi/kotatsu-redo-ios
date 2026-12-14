import CoreGraphics
import Foundation

public enum TapAction: String, Codable, Sendable, CaseIterable {
	case previousPage = "PREV_PAGE"
	case nextPage = "NEXT_PAGE"
	case scrollUp = "SCROLL_UP"
	case scrollDown = "SCROLL_DOWN"
	case previousChapter = "PREV_CHAPTER"
	case nextChapter = "NEXT_CHAPTER"
	case toggleToolbar = "TOGGLE_UI"
	case none = "NONE"

	public var displayTitle: String {
		switch self {
		case .previousPage: return "Previous Page"
		case .nextPage: return "Next Page"
		case .scrollUp: return "Scroll Up"
		case .scrollDown: return "Scroll Down"
		case .previousChapter: return "Previous Chapter"
		case .nextChapter: return "Next Chapter"
		case .toggleToolbar: return "Toggle Controls"
		case .none: return "Disabled"
		}
	}
}

public enum TapZoneRegion: Equatable, Sendable {
	case left
	case center
	case right
}

public enum TapGridDispatcher {
	public static func region(
		forNormalizedX x: CGFloat,
		edgeWidth: CGFloat
	) -> TapZoneRegion {
		let clampedEdge = min(0.4, max(0.1, edgeWidth))
		if x < clampedEdge {
			return .left
		} else if x > (1.0 - clampedEdge) {
			return .right
		} else {
			return .center
		}
	}

	public static func resolveAction(
		normalizedPoint: CGPoint,
		mode: ReaderMode,
		isZoomed: Bool,
		isTapZonesEnabled: Bool,
		edgeWidth: CGFloat,
		centerAction: TapAction
	) -> TapAction {
		// In Webtoon continuous scroll or when Tap Zones are disabled, single tap only toggles toolbar
		guard isTapZonesEnabled, mode != .webtoon else {
			return .toggleToolbar
		}

		// When zoomed in, prevent accidental page turns on tap; only allow toolbar toggle
		if isZoomed {
			return centerAction == .toggleToolbar ? .toggleToolbar : .none
		}

		let zone = region(forNormalizedX: normalizedPoint.x, edgeWidth: edgeWidth)
		switch zone {
		case .center:
			return centerAction
		case .left:
			return mode == .reversed ? .nextPage : .previousPage
		case .right:
			return mode == .reversed ? .previousPage : .nextPage
		}
	}

	public static func resolveWebtoonAction(
		normalizedPoint: CGPoint,
		isZoomed: Bool,
		isTapZonesEnabled: Bool,
		edgeWidth: CGFloat,
		centerAction: TapAction
	) -> TapAction {
		guard isTapZonesEnabled else {
			return .toggleToolbar
		}
		if isZoomed {
			return centerAction == .toggleToolbar ? .toggleToolbar : .none
		}
		let zone = region(forNormalizedX: normalizedPoint.x, edgeWidth: edgeWidth)
		switch zone {
		case .left:
			return .scrollUp
		case .right:
			return .scrollDown
		case .center:
			return centerAction
		}
	}
}

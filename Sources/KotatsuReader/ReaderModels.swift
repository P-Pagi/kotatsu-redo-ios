import Foundation
import UIKit
import KotatsuCore

public enum ReaderDirection: String, Codable, Sendable {
	case ltr
	case rtl
	case vertical
}

public extension ReaderMode {
	var direction: ReaderDirection {
		switch self {
		case .standard: return .ltr
		case .reversed: return .rtl
		case .webtoon, .vertical: return .vertical
		}
	}

	var displayTitle: String {
		switch self {
		case .standard: return "Left to Right"
		case .reversed: return "Right to Left"
		case .vertical: return "Vertical Paged"
		case .webtoon: return "Webtoon"
		}
	}
}

public struct ReaderPageItem: Identifiable, Hashable, Sendable {
	public var id: Int64 { page.id }
	public let chapterId: Int64
	public let index: Int
	public let page: MangaPage
	public let resolvedURL: URL?

	public init(chapterId: Int64, index: Int, page: MangaPage, resolvedURL: URL?) {
		self.chapterId = chapterId
		self.index = index
		self.page = page
		self.resolvedURL = resolvedURL
	}
}

public struct ReaderSpreadItem: Identifiable, Hashable, Sendable {
	public let id: String
	public let pages: [ReaderPageItem]

	public init(pages: [ReaderPageItem]) {
		self.pages = pages
		self.id = pages.map { "\($0.chapterId):\($0.index)" }.joined(separator: "-")
	}

	public var primaryPage: ReaderPageItem? {
		pages.first
	}
}

public enum ReaderSpreadBuilder {
	/// Builds single-page or double-page spreads, keeping cover/first page solo,
	/// wide pages solo (when aspect ratio is known), and ordering pairs by reading direction.
	public static func buildSpreads(
		from pages: [ReaderPageItem],
		isDoublePage: Bool,
		isRTL: Bool,
		knownAspectRatios: [Int64: CGFloat] = [:]
	) -> [ReaderSpreadItem] {
		guard !pages.isEmpty else { return [] }
		guard isDoublePage else {
			return pages.map { ReaderSpreadItem(pages: [$0]) }
		}

		var spreads: [ReaderSpreadItem] = []
		var index = 0

		// Keep first page (cover) solo when there are multiple pages
		if pages.count > 1 {
			spreads.append(ReaderSpreadItem(pages: [pages[0]]))
			index = 1
		}

		while index < pages.count {
			let first = pages[index]
			if let ratio = knownAspectRatios[first.id], ratio > 1.05 {
				// Landscape / double-wide scan stays solo
				spreads.append(ReaderSpreadItem(pages: [first]))
				index += 1
				continue
			}

			if index + 1 < pages.count {
				let second = pages[index + 1]
				if let secondRatio = knownAspectRatios[second.id], secondRatio > 1.05 {
					spreads.append(ReaderSpreadItem(pages: [first]))
					spreads.append(ReaderSpreadItem(pages: [second]))
					index += 2
					continue
				}
				let pair = isRTL ? [second, first] : [first, second]
				spreads.append(ReaderSpreadItem(pages: pair))
				index += 2
			} else {
				spreads.append(ReaderSpreadItem(pages: [first]))
				index += 1
			}
		}

		return spreads
	}
}

public struct ReaderSettingsSnapshot: Equatable, Sendable {
	public var mode: ReaderMode
	public var zoomMode: ZoomModePreference
	public var background: ReaderBackgroundPreference
	public var doublePageOnLandscape: Bool
	public var pageGap: Double
	public var preloadCount: Int
	public var showPageNumbers: Bool
	public var keepScreenAwake: Bool
	public var isFullscreen: Bool
	public var brightness: Double?
	public var maxZoomScale: Double
	public var doubleTapZoomScale: Double
	public var resetZoomOnPageChange: Bool
	public var isTapZonesEnabled: Bool
	public var tapZoneEdgeWidth: Double
	public var tapZoneCenterAction: TapAction
	public var imageFilter: ImageFilterConfiguration

	public init(
		mode: ReaderMode,
		zoomMode: ZoomModePreference,
		background: ReaderBackgroundPreference,
		doublePageOnLandscape: Bool,
		pageGap: Double,
		preloadCount: Int,
		showPageNumbers: Bool,
		keepScreenAwake: Bool,
		isFullscreen: Bool,
		brightness: Double?,
		maxZoomScale: Double = 5.0,
		doubleTapZoomScale: Double = 2.5,
		resetZoomOnPageChange: Bool = true,
		isTapZonesEnabled: Bool = true,
		tapZoneEdgeWidth: Double = 0.25,
		tapZoneCenterAction: TapAction = .toggleToolbar,
		imageFilter: ImageFilterConfiguration = .default
	) {
		self.mode = mode
		self.zoomMode = zoomMode
		self.background = background
		self.doublePageOnLandscape = doublePageOnLandscape
		self.pageGap = pageGap
		self.preloadCount = preloadCount
		self.showPageNumbers = showPageNumbers
		self.keepScreenAwake = keepScreenAwake
		self.isFullscreen = isFullscreen
		self.brightness = brightness
		self.maxZoomScale = maxZoomScale
		self.doubleTapZoomScale = doubleTapZoomScale
		self.resetZoomOnPageChange = resetZoomOnPageChange
		self.isTapZonesEnabled = isTapZonesEnabled
		self.tapZoneEdgeWidth = tapZoneEdgeWidth
		self.tapZoneCenterAction = tapZoneCenterAction
		self.imageFilter = imageFilter
	}
}

public struct ZoomCommand: Equatable, Sendable {
	public enum Kind: Sendable {
		case zoomIn
		case zoomOut
		case reset
	}

	public let id: UUID
	public let kind: Kind

	public init(kind: Kind) {
		self.id = UUID()
		self.kind = kind
	}
}

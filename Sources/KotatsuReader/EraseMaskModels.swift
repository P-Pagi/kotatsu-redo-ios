import CoreGraphics
import Foundation

public struct NormalizedPoint: Codable, Equatable, Hashable, Sendable {
	public let x: Double
	public let y: Double

	public init(x: Double, y: Double) {
		let safeX = x.isFinite ? min(1.0, max(0.0, x)) : 0.0
		let safeY = y.isFinite ? min(1.0, max(0.0, y)) : 0.0
		self.x = safeX
		self.y = safeY
	}

	public init(_ cgPoint: CGPoint) {
		self.init(x: Double(cgPoint.x), y: Double(cgPoint.y))
	}

	public var cgPoint: CGPoint {
		CGPoint(x: x, y: y)
	}
}

public enum EraseMaskColorMode: Int, Codable, Sendable, CaseIterable {
	case backgroundMatch = 0
	case black = 1
	case white = 2

	public var displayTitle: String {
		switch self {
		case .backgroundMatch: return "Auto"
		case .black: return "Black"
		case .white: return "White"
		}
	}
}

public struct EraseStroke: Identifiable, Codable, Equatable, Sendable {
	public let id: UUID
	public let points: [NormalizedPoint]
	public let normalizedBrushWidth: Double
	public let colorMode: EraseMaskColorMode
	public let isVisible: Bool

	public init(
		id: UUID = UUID(),
		points: [NormalizedPoint],
		normalizedBrushWidth: Double = 0.035,
		colorMode: EraseMaskColorMode = .backgroundMatch,
		isVisible: Bool = true
	) {
		self.id = id
		self.points = points
		self.normalizedBrushWidth = Self.clampedBrushWidth(normalizedBrushWidth)
		self.colorMode = colorMode
		self.isVisible = isVisible
	}

	public static func clampedBrushWidth(_ value: Double) -> Double {
		guard value.isFinite else { return 0.035 }
		return min(0.15, max(0.005, value))
	}

	public static func encodePoints(_ points: [NormalizedPoint]) -> String? {
		guard let data = try? JSONEncoder().encode(points) else { return nil }
		return String(data: data, encoding: .utf8)
	}

	public static func decodePoints(from json: String) -> [NormalizedPoint]? {
		guard let data = json.data(using: .utf8),
		      let raw = try? JSONDecoder().decode([NormalizedPoint].self, from: data) else {
			return nil
		}
		return raw
	}
}

public struct ErasePageKey: Hashable, Sendable {
	public let mangaId: Int64
	public let chapterId: Int64
	public let pageIndex: Int

	public init(mangaId: Int64, chapterId: Int64, pageIndex: Int) {
		self.mangaId = mangaId
		self.chapterId = chapterId
		self.pageIndex = pageIndex
	}
}

public struct PageEraseMaskState: Equatable, Sendable {
	public var strokes: [EraseStroke]
	public var isPageHidden: Bool
	public var isMaskVisible: Bool

	public init(
		strokes: [EraseStroke] = [],
		isPageHidden: Bool = false,
		isMaskVisible: Bool = true
	) {
		self.strokes = strokes
		self.isPageHidden = isPageHidden
		self.isMaskVisible = isMaskVisible
	}

	public var isEmpty: Bool {
		strokes.isEmpty && !isPageHidden
	}

	public static let empty = PageEraseMaskState()
}

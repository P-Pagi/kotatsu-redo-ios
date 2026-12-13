import Foundation
import GRDB

public struct EraseMaskRecord: Codable, FetchableRecord, MutablePersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "erase_masks"

	public var id: Int64?
	public var mangaId: Int64
	public var chapterId: Int64
	public var pageIndex: Int
	public var pageUrlHash: String
	public var strokeId: String
	public var strokeJson: String
	public var brushSize: Double
	public var colorMode: Int
	public var isPageHidden: Bool
	public var isVisible: Bool
	public var createdAt: Int64
	public var updatedAt: Int64

	enum CodingKeys: String, CodingKey {
		case id
		case mangaId = "manga_id"
		case chapterId = "chapter_id"
		case pageIndex = "page_index"
		case pageUrlHash = "page_url_hash"
		case strokeId = "stroke_id"
		case strokeJson = "stroke_json"
		case brushSize = "brush_size"
		case colorMode = "color_mode"
		case isPageHidden = "is_page_hidden"
		case isVisible = "is_visible"
		case createdAt = "created_at"
		case updatedAt = "updated_at"
	}

	public init(
		id: Int64? = nil,
		mangaId: Int64,
		chapterId: Int64,
		pageIndex: Int,
		pageUrlHash: String = "",
		strokeId: String,
		strokeJson: String,
		brushSize: Double = 0.035,
		colorMode: Int = 0,
		isPageHidden: Bool = false,
		isVisible: Bool = true,
		createdAt: Int64,
		updatedAt: Int64
	) {
		self.id = id
		self.mangaId = mangaId
		self.chapterId = chapterId
		self.pageIndex = pageIndex
		self.pageUrlHash = pageUrlHash
		self.strokeId = strokeId
		self.strokeJson = strokeJson
		self.brushSize = brushSize
		self.colorMode = colorMode
		self.isPageHidden = isPageHidden
		self.isVisible = isVisible
		self.createdAt = createdAt
		self.updatedAt = updatedAt
	}

	public mutating func didInsert(_ inserted: InsertionSuccess) {
		id = inserted.rowID
	}
}

import Foundation
import GRDB

public struct TextHighlightRecord: Codable, FetchableRecord, MutablePersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "text_highlights"

	public var id: Int64?
	public var mangaId: Int64
	public var chapterId: Int64
	public var startBlock: Int
	public var startOffset: Int
	public var endBlock: Int
	public var endOffset: Int
	public var color: Int
	public var note: String?
	public var quote: String
	public var createdAt: Int64

	enum CodingKeys: String, CodingKey {
		case id
		case mangaId = "manga_id"
		case chapterId = "chapter_id"
		case startBlock = "start_block"
		case startOffset = "start_offset"
		case endBlock = "end_block"
		case endOffset = "end_offset"
		case color
		case note
		case quote
		case createdAt = "created_at"
	}

	public init(
		id: Int64? = nil,
		mangaId: Int64,
		chapterId: Int64,
		startBlock: Int,
		startOffset: Int,
		endBlock: Int,
		endOffset: Int,
		color: Int,
		note: String? = nil,
		quote: String,
		createdAt: Int64
	) {
		self.id = id
		self.mangaId = mangaId
		self.chapterId = chapterId
		self.startBlock = startBlock
		self.startOffset = startOffset
		self.endBlock = endBlock
		self.endOffset = endOffset
		self.color = color
		self.note = note
		self.quote = quote
		self.createdAt = createdAt
	}

	public mutating func didInsert(_ inserted: InsertionSuccess) {
		id = inserted.rowID
	}
}

public struct TextBookSettingsRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "text_book_settings"

	public var mangaId: Int64
	public var settings: String
	public var version: Int
	public var updatedAt: Int64

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case settings
		case version
		case updatedAt = "updated_at"
	}

	public init(mangaId: Int64, settings: String, version: Int = 1, updatedAt: Int64) {
		self.mangaId = mangaId
		self.settings = settings
		self.version = version
		self.updatedAt = updatedAt
	}
}

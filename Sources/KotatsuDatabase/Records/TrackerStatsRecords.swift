import Foundation
import GRDB

public struct TrackRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "tracks"

	public var mangaId: Int64
	public var lastChapterId: Int64
	public var chaptersNew: Int
	public var lastCheckTime: Int64
	public var lastChapterDate: Int64
	public var lastResult: Int
	public var lastError: String?

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case lastChapterId = "last_chapter_id"
		case chaptersNew = "chapters_new"
		case lastCheckTime = "last_check_time"
		case lastChapterDate = "last_chapter_date"
		case lastResult = "last_result"
		case lastError = "last_error"
	}

	public init(
		mangaId: Int64,
		lastChapterId: Int64,
		chaptersNew: Int = 0,
		lastCheckTime: Int64 = 0,
		lastChapterDate: Int64 = 0,
		lastResult: Int = 0,
		lastError: String? = nil
	) {
		self.mangaId = mangaId
		self.lastChapterId = lastChapterId
		self.chaptersNew = chaptersNew
		self.lastCheckTime = lastCheckTime
		self.lastChapterDate = lastChapterDate
		self.lastResult = lastResult
		self.lastError = lastError
	}
}

public struct TrackLogRecord: Codable, FetchableRecord, MutablePersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "track_logs"

	public var id: Int64?
	public var mangaId: Int64
	public var chapters: String
	public var createdAt: Int64
	public var unread: Bool

	enum CodingKeys: String, CodingKey {
		case id
		case mangaId = "manga_id"
		case chapters
		case createdAt = "created_at"
		case unread
	}

	public init(id: Int64? = nil, mangaId: Int64, chapters: String, createdAt: Int64, unread: Bool = true) {
		self.id = id
		self.mangaId = mangaId
		self.chapters = chapters
		self.createdAt = createdAt
		self.unread = unread
	}

	public mutating func didInsert(_ inserted: InsertionSuccess) {
		id = inserted.rowID
	}
}

public struct StatsRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "stats"

	public var mangaId: Int64
	public var startedAt: Int64
	public var duration: Int64
	public var pages: Int

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case startedAt = "started_at"
		case duration
		case pages
	}

	public init(mangaId: Int64, startedAt: Int64, duration: Int64, pages: Int) {
		self.mangaId = mangaId
		self.startedAt = startedAt
		self.duration = duration
		self.pages = pages
	}
}

public struct SuggestionRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "suggestions"

	public var mangaId: Int64
	public var relevance: Float
	public var createdAt: Int64

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case relevance
		case createdAt = "created_at"
	}

	public init(mangaId: Int64, relevance: Float, createdAt: Int64) {
		self.mangaId = mangaId
		self.relevance = relevance
		self.createdAt = createdAt
	}
}

public struct ScrobblingRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "scrobblings"

	public var scrobbler: Int
	public var id: Int
	public var mangaId: Int64
	public var targetId: Int64
	public var status: String?
	public var chapter: Int
	public var comment: String?
	public var rating: Float

	enum CodingKeys: String, CodingKey {
		case scrobbler
		case id
		case mangaId = "manga_id"
		case targetId = "target_id"
		case status
		case chapter
		case comment
		case rating
	}

	public init(
		scrobbler: Int,
		id: Int,
		mangaId: Int64,
		targetId: Int64,
		status: String? = nil,
		chapter: Int = 0,
		comment: String? = nil,
		rating: Float = 0
	) {
		self.scrobbler = scrobbler
		self.id = id
		self.mangaId = mangaId
		self.targetId = targetId
		self.status = status
		self.chapter = chapter
		self.comment = comment
		self.rating = rating
	}
}

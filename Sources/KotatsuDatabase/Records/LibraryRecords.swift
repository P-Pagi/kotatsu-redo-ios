import Foundation
import GRDB

public struct FavouriteCategoryRecord: Codable, FetchableRecord, MutablePersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "favourite_categories"

	public var categoryId: Int64?
	public var createdAt: Int64
	public var sortKey: Int
	public var title: String
	public var order: String
	public var track: Bool
	public var showInLib: Bool
	public var deletedAt: Int64

	enum CodingKeys: String, CodingKey {
		case categoryId = "category_id"
		case createdAt = "created_at"
		case sortKey = "sort_key"
		case title
		case order
		case track
		case showInLib = "show_in_lib"
		case deletedAt = "deleted_at"
	}

	public init(
		categoryId: Int64? = nil,
		createdAt: Int64,
		sortKey: Int,
		title: String,
		order: String,
		track: Bool = true,
		showInLib: Bool = true,
		deletedAt: Int64 = 0
	) {
		self.categoryId = categoryId
		self.createdAt = createdAt
		self.sortKey = sortKey
		self.title = title
		self.order = order
		self.track = track
		self.showInLib = showInLib
		self.deletedAt = deletedAt
	}

	public mutating func didInsert(_ inserted: InsertionSuccess) {
		categoryId = inserted.rowID
	}
}

public struct FavouriteRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "favourites"

	public var mangaId: Int64
	public var categoryId: Int64
	public var sortKey: Int
	public var pinned: Bool
	public var createdAt: Int64
	public var deletedAt: Int64

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case categoryId = "category_id"
		case sortKey = "sort_key"
		case pinned
		case createdAt = "created_at"
		case deletedAt = "deleted_at"
	}

	public init(
		mangaId: Int64,
		categoryId: Int64,
		sortKey: Int = 0,
		pinned: Bool = false,
		createdAt: Int64,
		deletedAt: Int64 = 0
	) {
		self.mangaId = mangaId
		self.categoryId = categoryId
		self.sortKey = sortKey
		self.pinned = pinned
		self.createdAt = createdAt
		self.deletedAt = deletedAt
	}
}

public struct BookmarkRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "bookmarks"

	public var mangaId: Int64
	public var pageId: Int64
	public var chapterId: Int64
	public var page: Int
	public var scroll: Int
	public var image: String
	public var createdAt: Int64
	public var percent: Float

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case pageId = "page_id"
		case chapterId = "chapter_id"
		case page
		case scroll
		case image
		case createdAt = "created_at"
		case percent
	}

	public init(
		mangaId: Int64,
		pageId: Int64,
		chapterId: Int64,
		page: Int,
		scroll: Int = 0,
		image: String,
		createdAt: Int64,
		percent: Float
	) {
		self.mangaId = mangaId
		self.pageId = pageId
		self.chapterId = chapterId
		self.page = page
		self.scroll = scroll
		self.image = image
		self.createdAt = createdAt
		self.percent = percent
	}
}

public struct HistoryRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "history"

	public var mangaId: Int64
	public var createdAt: Int64
	public var updatedAt: Int64
	public var chapterId: Int64
	public var page: Int
	public var scroll: Float
	public var percent: Float
	public var deletedAt: Int64
	public var chapters: Int

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case createdAt = "created_at"
		case updatedAt = "updated_at"
		case chapterId = "chapter_id"
		case page
		case scroll
		case percent
		case deletedAt = "deleted_at"
		case chapters
	}

	public init(
		mangaId: Int64,
		createdAt: Int64,
		updatedAt: Int64,
		chapterId: Int64,
		page: Int,
		scroll: Float,
		percent: Float,
		deletedAt: Int64 = 0,
		chapters: Int = 0
	) {
		self.mangaId = mangaId
		self.createdAt = createdAt
		self.updatedAt = updatedAt
		self.chapterId = chapterId
		self.page = page
		self.scroll = scroll
		self.percent = percent
		self.deletedAt = deletedAt
		self.chapters = chapters
	}
}

public struct LocalMangaIndexRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "local_index"

	public var mangaId: Int64
	public var path: String

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case path
	}

	public init(mangaId: Int64, path: String) {
		self.mangaId = mangaId
		self.path = path
	}
}

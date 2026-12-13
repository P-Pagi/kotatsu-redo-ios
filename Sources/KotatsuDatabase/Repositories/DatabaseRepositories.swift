import Foundation
import GRDB
import KotatsuCore

public protocol MangaStoreProtocol: Sendable {
	func upsert(_ manga: MangaRecord) async throws
	func find(mangaId: Int64) async throws -> MangaRecord?
	func delete(mangaId: Int64) async throws
	func upsertMangaWithTags(_ manga: Manga) async throws
	func findDomain(mangaId: Int64) async throws -> Manga?
}

public protocol FavouritesStoreProtocol: Sendable {
	func observeCategories() -> AsyncThrowingStream<[FavouriteCategoryRecord], Error>
	func getCategories(includeHidden: Bool) async throws -> [FavouriteCategoryRecord]
	func createCategory(title: String, order: ListSortOrder, track: Bool, showInLib: Bool) async throws -> FavouriteCategoryRecord
	func addToCategory(mangaId: Int64, categoryId: Int64) async throws
	func softDelete(mangaId: Int64, categoryId: Int64) async throws
	func restore(mangaId: Int64, categoryId: Int64) async throws
	func getCategoryIds(mangaId: Int64) async throws -> Set<Int64>
	func setCategories(mangaId: Int64, categoryIds: Set<Int64>) async throws
	func renameCategory(categoryId: Int64, title: String) async throws
	func deleteCategory(categoryId: Int64) async throws
	func fetchLibraryEntries(categoryId: Int64?) async throws -> [LibraryMangaEntry]
}

public struct HistoryEntry: Identifiable, Hashable, Sendable {
	public var id: Int64 { mangaId }
	public let mangaId: Int64
	public let mangaTitle: String
	public let coverUrl: String?
	public let sourceName: String
	public let chapterId: Int64
	public let chapterLabel: String?
	public let page: Int
	public let percent: Float
	public let updatedAt: Int64

	public init(
		mangaId: Int64,
		mangaTitle: String,
		coverUrl: String?,
		sourceName: String,
		chapterId: Int64,
		chapterLabel: String?,
		page: Int,
		percent: Float,
		updatedAt: Int64
	) {
		self.mangaId = mangaId
		self.mangaTitle = mangaTitle
		self.coverUrl = coverUrl
		self.sourceName = sourceName
		self.chapterId = chapterId
		self.chapterLabel = chapterLabel
		self.page = page
		self.percent = percent
		self.updatedAt = updatedAt
	}
}

public protocol HistoryStoreProtocol: Sendable {
	func upsert(_ record: HistoryRecord) async throws
	func find(mangaId: Int64) async throws -> HistoryRecord?
	func listRecentEntries(limit: Int) async throws -> [HistoryEntry]
	func softDelete(mangaId: Int64) async throws
	func clearAll() async throws
	func restore(mangaId: Int64) async throws
}

public protocol BookmarksStoreProtocol: Sendable {
	func upsert(_ record: BookmarkRecord) async throws
	func getBookmarks(mangaId: Int64) async throws -> [BookmarkRecord]
	func fetchAllEntries(mangaIdFilter: Int64?) async throws -> [BookmarkEntry]
	func delete(mangaId: Int64, pageId: Int64) async throws
}

public protocol CommunityStoreProtocol: Sendable {
	func upsertScore(_ score: SourceScoreRecord) async throws
	func getScore(source: String) async throws -> SourceScoreRecord?
}

public actor GRDBMangaStore: MangaStoreProtocol {
	let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func upsert(_ manga: MangaRecord) throws {
		try database.write { db in
			try manga.save(db)
		}
	}

	public func find(mangaId: Int64) throws -> MangaRecord? {
		try database.read { db in
			try MangaRecord.fetchOne(db, key: mangaId)
		}
	}

	public func delete(mangaId: Int64) throws {
		_ = try database.write { db in
			try MangaRecord.deleteOne(db, key: mangaId)
		}
	}
}

public actor GRDBFavouritesStore: FavouritesStoreProtocol {
	let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public nonisolated func observeCategories() -> AsyncThrowingStream<[FavouriteCategoryRecord], Error> {
		let observation = ValueObservation.tracking { db in
			try FavouriteCategoryRecord
				.filter(Column("deleted_at") == 0)
				.order(Column("sort_key").asc)
				.fetchAll(db)
		}
		return AsyncThrowingStream { continuation in
			let cancellable = observation.start(
				in: database.dbWriter,
				onError: { continuation.finish(throwing: $0) },
				onChange: { continuation.yield($0) }
			)
			continuation.onTermination = { _ in cancellable.cancel() }
		}
	}

	public func getCategories(includeHidden: Bool) throws -> [FavouriteCategoryRecord] {
		try database.read { db in
			var query = FavouriteCategoryRecord.filter(Column("deleted_at") == 0)
			if !includeHidden {
				query = query.filter(Column("show_in_lib") == true)
			}
			return try query.order(Column("sort_key").asc).fetchAll(db)
		}
	}

	public func createCategory(title: String, order: ListSortOrder, track: Bool, showInLib: Bool) throws -> FavouriteCategoryRecord {
		try database.write { db in
			let maxSort = try Int.fetchOne(db, sql: "SELECT COALESCE(MAX(sort_key), 0) FROM favourite_categories") ?? 0
			let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
			var record = FavouriteCategoryRecord(
				createdAt: nowMs,
				sortKey: maxSort + 1,
				title: title,
				order: order.rawValue,
				track: track,
				showInLib: showInLib,
				deletedAt: 0
			)
			try record.insert(db)
			return record
		}
	}

	public func addToCategory(mangaId: Int64, categoryId: Int64) throws {
		try database.write { db in
			let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
			let record = FavouriteRecord(
				mangaId: mangaId,
				categoryId: categoryId,
				sortKey: 0,
				pinned: false,
				createdAt: nowMs,
				deletedAt: 0
			)
			try record.save(db)
		}
	}

	public func softDelete(mangaId: Int64, categoryId: Int64) throws {
		try database.write { db in
			let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
			try db.execute(
				sql: "UPDATE favourites SET deleted_at = ? WHERE manga_id = ? AND category_id = ?",
				arguments: [nowMs, mangaId, categoryId]
			)
		}
	}

	public func restore(mangaId: Int64, categoryId: Int64) throws {
		try database.write { db in
			try db.execute(
				sql: "UPDATE favourites SET deleted_at = 0 WHERE manga_id = ? AND category_id = ?",
				arguments: [mangaId, categoryId]
			)
		}
	}
}

public actor GRDBHistoryStore: HistoryStoreProtocol {
	private let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func upsert(_ record: HistoryRecord) throws {
		try database.write { db in
			try record.save(db)
		}
	}

	public func find(mangaId: Int64) throws -> HistoryRecord? {
		try database.read { db in
			try HistoryRecord
				.filter(Column("manga_id") == mangaId && Column("deleted_at") == 0)
				.fetchOne(db)
		}
	}

	public func listRecentEntries(limit: Int = 50) throws -> [HistoryEntry] {
		try database.read { db in
			let records = try HistoryRecord
				.filter(Column("deleted_at") == 0)
				.order(Column("updated_at").desc)
				.limit(max(1, limit))
				.fetchAll(db)
			return try records.compactMap { record in
				guard let manga = try MangaRecord.fetchOne(db, key: record.mangaId) else {
					return nil
				}
				let chapter = try ChapterRecord
					.filter(Column("manga_id") == record.mangaId && Column("chapter_id") == record.chapterId)
					.fetchOne(db)
				let label = chapter.map { MangaChapter.formatShortTitle(number: $0.number) }
				return HistoryEntry(
					mangaId: record.mangaId,
					mangaTitle: manga.title,
					coverUrl: manga.coverUrl,
					sourceName: manga.source,
					chapterId: record.chapterId,
					chapterLabel: label,
					page: record.page,
					percent: record.percent,
					updatedAt: record.updatedAt
				)
			}
		}
	}

	public func softDelete(mangaId: Int64) throws {
		try database.write { db in
			let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
			try db.execute(
				sql: "UPDATE history SET deleted_at = ? WHERE manga_id = ?",
				arguments: [nowMs, mangaId]
			)
		}
	}

	public func clearAll() throws {
		try database.write { db in
			let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
			try db.execute(
				sql: "UPDATE history SET deleted_at = ? WHERE deleted_at = 0",
				arguments: [nowMs]
			)
		}
	}

	public func restore(mangaId: Int64) throws {
		try database.write { db in
			try db.execute(
				sql: "UPDATE history SET deleted_at = 0 WHERE manga_id = ?",
				arguments: [mangaId]
			)
		}
	}
}

public actor GRDBBookmarksStore: BookmarksStoreProtocol {
	let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func upsert(_ record: BookmarkRecord) throws {
		try database.write { db in
			try record.save(db)
		}
	}

	public func getBookmarks(mangaId: Int64) throws -> [BookmarkRecord] {
		try database.read { db in
			try BookmarkRecord
				.filter(Column("manga_id") == mangaId)
				.order(Column("percent").asc)
				.fetchAll(db)
		}
	}

	public func delete(mangaId: Int64, pageId: Int64) throws {
		_ = try database.write { db in
			try BookmarkRecord
				.filter(Column("manga_id") == mangaId && Column("page_id") == pageId)
				.deleteAll(db)
		}
	}
}

public actor GRDBCommunityStore: CommunityStoreProtocol {
	private let database: CommunityDatabase

	public init(database: CommunityDatabase) {
		self.database = database
	}

	public func upsertScore(_ score: SourceScoreRecord) throws {
		try database.write { db in
			try score.save(db)
		}
	}

	public func getScore(source: String) throws -> SourceScoreRecord? {
		try database.read { db in
			try SourceScoreRecord.fetchOne(db, key: source)
		}
	}
}

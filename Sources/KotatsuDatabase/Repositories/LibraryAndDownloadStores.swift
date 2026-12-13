import Foundation
import GRDB
import KotatsuCore

public struct LibraryMangaEntry: Identifiable, Equatable, Sendable {
	public var id: Int64 { manga.id }
	public let manga: Manga
	public let categoryIds: Set<Int64>
	public let addedAt: Int64
	public let lastReadAt: Int64?
	public let readingPercent: Float
	public let totalChapters: Int
	public let latestChapterTitle: String?
	public let latestChapterUploadDate: Int64
	public let downloadedChaptersCount: Int

	public init(
		manga: Manga,
		categoryIds: Set<Int64>,
		addedAt: Int64,
		lastReadAt: Int64?,
		readingPercent: Float,
		totalChapters: Int,
		latestChapterTitle: String?,
		latestChapterUploadDate: Int64 = 0,
		downloadedChaptersCount: Int
	) {
		self.manga = manga
		self.categoryIds = categoryIds
		self.addedAt = addedAt
		self.lastReadAt = lastReadAt
		self.readingPercent = readingPercent
		self.totalChapters = totalChapters
		self.latestChapterTitle = latestChapterTitle
		self.latestChapterUploadDate = latestChapterUploadDate
		self.downloadedChaptersCount = downloadedChaptersCount
	}
}

public struct BookmarkEntry: Identifiable, Equatable, Sendable {
	public var id: String { "\(bookmark.mangaId):\(bookmark.pageId)" }
	public let bookmark: BookmarkRecord
	public let mangaTitle: String
	public let mangaSource: String
	public let chapterTitle: String?
	public let isChapterAvailable: Bool

	public init(
		bookmark: BookmarkRecord,
		mangaTitle: String,
		mangaSource: String,
		chapterTitle: String?,
		isChapterAvailable: Bool
	) {
		self.bookmark = bookmark
		self.mangaTitle = mangaTitle
		self.mangaSource = mangaSource
		self.chapterTitle = chapterTitle
		self.isChapterAvailable = isChapterAvailable
	}
}

public protocol DownloadStoreProtocol: Sendable {
	func upsert(_ record: DownloadChapterRecord) async throws
	func find(mangaId: Int64, chapterId: Int64) async throws -> DownloadChapterRecord?
	func fetchAll() async throws -> [DownloadChapterRecord]
	func fetchForManga(mangaId: Int64) async throws -> [DownloadChapterRecord]
	func deleteChapter(mangaId: Int64, chapterId: Int64) async throws
	func deleteForManga(mangaId: Int64) async throws
	func deleteAll() async throws
	func observeAll() -> AsyncThrowingStream<[DownloadChapterRecord], Error>
}

public actor GRDBDownloadStore: DownloadStoreProtocol {
	private let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func upsert(_ record: DownloadChapterRecord) throws {
		try database.write { db in
			try record.save(db)
		}
	}

	public func find(mangaId: Int64, chapterId: Int64) throws -> DownloadChapterRecord? {
		try database.read { db in
			try DownloadChapterRecord
				.filter(Column("manga_id") == mangaId && Column("chapter_id") == chapterId)
				.fetchOne(db)
		}
	}

	public func fetchAll() throws -> [DownloadChapterRecord] {
		try database.read { db in
			try DownloadChapterRecord
				.order(Column("updated_at").desc)
				.fetchAll(db)
		}
	}

	public func fetchForManga(mangaId: Int64) throws -> [DownloadChapterRecord] {
		try database.read { db in
			try DownloadChapterRecord
				.filter(Column("manga_id") == mangaId)
				.fetchAll(db)
		}
	}

	public func deleteChapter(mangaId: Int64, chapterId: Int64) throws {
		_ = try database.write { db in
			try DownloadChapterRecord
				.filter(Column("manga_id") == mangaId && Column("chapter_id") == chapterId)
				.deleteAll(db)
		}
	}

	public func deleteForManga(mangaId: Int64) throws {
		_ = try database.write { db in
			try DownloadChapterRecord
				.filter(Column("manga_id") == mangaId)
				.deleteAll(db)
		}
	}

	public func deleteAll() throws {
		_ = try database.write { db in
			try DownloadChapterRecord.deleteAll(db)
		}
	}

	public nonisolated func observeAll() -> AsyncThrowingStream<[DownloadChapterRecord], Error> {
		let observation = ValueObservation.tracking { db in
			try DownloadChapterRecord
				.order(Column("updated_at").desc)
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
}

public extension GRDBFavouritesStore {
	func renameCategory(categoryId: Int64, title: String) throws {
		try database.write { db in
			try db.execute(
				sql: "UPDATE favourite_categories SET title = ? WHERE category_id = ?",
				arguments: [title, categoryId]
			)
		}
	}

	func deleteCategory(categoryId: Int64) throws {
		try database.write { db in
			let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
			try db.execute(
				sql: "UPDATE favourites SET deleted_at = ? WHERE category_id = ? AND deleted_at = 0",
				arguments: [nowMs, categoryId]
			)
			try db.execute(
				sql: "UPDATE favourite_categories SET deleted_at = ? WHERE category_id = ?",
				arguments: [nowMs, categoryId]
			)
		}
	}

	func fetchLibraryEntries(categoryId: Int64?) throws -> [LibraryMangaEntry] {
		try database.read { db in
			let favSql: String
			let args: StatementArguments
			if let categoryId {
				favSql = "SELECT * FROM favourites WHERE deleted_at = 0 AND category_id = ?"
				args = [categoryId]
			} else {
				favSql = "SELECT * FROM favourites WHERE deleted_at = 0"
				args = []
			}

			let favRows = try FavouriteRecord.fetchAll(db, sql: favSql, arguments: args)
			let groupedByManga = Dictionary(grouping: favRows, by: \.mangaId)
			var entries: [LibraryMangaEntry] = []

			for (mangaId, rows) in groupedByManga {
				guard let mangaRecord = try MangaRecord.fetchOne(db, key: mangaId) else { continue }
				let history = try HistoryRecord
					.filter(Column("manga_id") == mangaId && Column("deleted_at") == 0)
					.fetchOne(db)
				let chapters = try ChapterRecord
					.filter(Column("manga_id") == mangaId)
					.order(Column("index").asc)
					.fetchAll(db)
				let downloadedCount = try DownloadChapterRecord
					.filter(Column("manga_id") == mangaId && Column("status") == DownloadStatus.completed.rawValue)
					.fetchCount(db)

				let domainManga = Manga(
					id: mangaRecord.mangaId,
					title: mangaRecord.title,
					altTitles: mangaRecord.altTitle.map { [$0] } ?? [],
					url: mangaRecord.url,
					publicUrl: mangaRecord.publicUrl,
					rating: mangaRecord.rating,
					contentRating: mangaRecord.contentRating.flatMap(ContentRating.init(rawValue:)),
					coverUrl: mangaRecord.coverUrl.isEmpty ? nil : mangaRecord.coverUrl,
					largeCoverUrl: mangaRecord.largeCoverUrl,
					tags: [],
					state: mangaRecord.state.flatMap(MangaState.init(rawValue:)),
					authors: mangaRecord.author.map { [$0] } ?? [],
					description: nil,
					chapters: nil,
					sourceName: mangaRecord.source
				)

				entries.append(
					LibraryMangaEntry(
						manga: domainManga,
						categoryIds: Set(rows.map(\.categoryId)),
						addedAt: rows.map(\.createdAt).min() ?? 0,
						lastReadAt: history?.updatedAt,
						readingPercent: history?.percent ?? 0,
						totalChapters: chapters.count,
						latestChapterTitle: chapters.last.map { MangaChapter.formatShortTitle(number: $0.number) },
						latestChapterUploadDate: chapters.map(\.uploadDate).max() ?? 0,
						downloadedChaptersCount: downloadedCount
					)
				)
			}
			return entries
		}
	}
}

public protocol LocalIndexStoreProtocol: Sendable {
	func upsert(mangaId: Int64, path: String) async throws
	func delete(mangaId: Int64) async throws
	func deleteAll() async throws
	func find(mangaId: Int64) async throws -> LocalMangaIndexRecord?
}

public actor GRDBLocalIndexStore: LocalIndexStoreProtocol {
	private let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func upsert(mangaId: Int64, path: String) throws {
		try database.write { db in
			try LocalMangaIndexRecord(mangaId: mangaId, path: path).save(db)
		}
	}

	public func delete(mangaId: Int64) throws {
		_ = try database.write { db in
			try LocalMangaIndexRecord.deleteOne(db, key: mangaId)
		}
	}

	public func deleteAll() throws {
		_ = try database.write { db in
			try LocalMangaIndexRecord.deleteAll(db)
		}
	}

	public func find(mangaId: Int64) throws -> LocalMangaIndexRecord? {
		try database.read { db in
			try LocalMangaIndexRecord.fetchOne(db, key: mangaId)
		}
	}
}

public extension GRDBBookmarksStore {
	func fetchAllEntries(mangaIdFilter: Int64? = nil) throws -> [BookmarkEntry] {
		try database.read { db in
			var query = BookmarkRecord.order(Column("created_at").desc)
			if let mangaIdFilter {
				query = query.filter(Column("manga_id") == mangaIdFilter)
			}
			let records = try query.fetchAll(db)
			return try records.map { b in
				let manga = try MangaRecord.fetchOne(db, key: b.mangaId)
				let chapter = try ChapterRecord
					.filter(Column("manga_id") == b.mangaId && Column("chapter_id") == b.chapterId)
					.fetchOne(db)
				return BookmarkEntry(
					bookmark: b,
					mangaTitle: manga?.title ?? "Unknown Manga",
					mangaSource: manga?.source ?? "UNKNOWN",
					chapterTitle: chapter.map { MangaChapter.formatShortTitle(number: $0.number) },
					isChapterAvailable: chapter != nil || b.chapterId == 0
				)
			}
		}
	}
}

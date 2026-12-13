import Foundation
import GRDB

public protocol BackgroundDownloadTaskStoreProtocol: Sendable {
	func upsert(_ record: BackgroundDownloadTaskRecord) async throws
	func find(taskIdentifier: Int) async throws -> BackgroundDownloadTaskRecord?
	func find(mangaId: Int64, chapterId: Int64, pageIndex: Int) async throws -> BackgroundDownloadTaskRecord?
	func fetchForChapter(mangaId: Int64, chapterId: Int64) async throws -> [BackgroundDownloadTaskRecord]
	func fetchAll() async throws -> [BackgroundDownloadTaskRecord]
	func delete(taskIdentifier: Int) async throws
	func deleteForChapter(mangaId: Int64, chapterId: Int64) async throws
	func deleteAll() async throws
}

public actor GRDBBackgroundDownloadTaskStore: BackgroundDownloadTaskStoreProtocol {
	private let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func upsert(_ record: BackgroundDownloadTaskRecord) throws {
		try database.write { db in
			try record.save(db)
		}
	}

	public func find(taskIdentifier: Int) throws -> BackgroundDownloadTaskRecord? {
		try database.read { db in
			try BackgroundDownloadTaskRecord.fetchOne(db, key: taskIdentifier)
		}
	}

	public func find(mangaId: Int64, chapterId: Int64, pageIndex: Int) throws -> BackgroundDownloadTaskRecord? {
		try database.read { db in
			try BackgroundDownloadTaskRecord
				.filter(
					Column("manga_id") == mangaId
						&& Column("chapter_id") == chapterId
						&& Column("page_index") == pageIndex
				)
				.fetchOne(db)
		}
	}

	public func fetchForChapter(mangaId: Int64, chapterId: Int64) throws -> [BackgroundDownloadTaskRecord] {
		try database.read { db in
			try BackgroundDownloadTaskRecord
				.filter(Column("manga_id") == mangaId && Column("chapter_id") == chapterId)
				.order(Column("page_index").asc)
				.fetchAll(db)
		}
	}

	public func fetchAll() throws -> [BackgroundDownloadTaskRecord] {
		try database.read { db in
			try BackgroundDownloadTaskRecord.fetchAll(db)
		}
	}

	public func delete(taskIdentifier: Int) throws {
		_ = try database.write { db in
			try BackgroundDownloadTaskRecord.deleteOne(db, key: taskIdentifier)
		}
	}

	public func deleteForChapter(mangaId: Int64, chapterId: Int64) throws {
		_ = try database.write { db in
			try BackgroundDownloadTaskRecord
				.filter(Column("manga_id") == mangaId && Column("chapter_id") == chapterId)
				.deleteAll(db)
		}
	}

	public func deleteAll() throws {
		_ = try database.write { db in
			try BackgroundDownloadTaskRecord.deleteAll(db)
		}
	}
}

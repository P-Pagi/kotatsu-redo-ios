import Foundation
import GRDB

public protocol ReaderMangaPrefsStoreProtocol: Sendable {
	func find(mangaId: Int64) async throws -> ReaderMangaPrefsRecord?
	func upsert(_ record: ReaderMangaPrefsRecord) async throws
	func delete(mangaId: Int64) async throws
}

public actor GRDBReaderMangaPrefsStore: ReaderMangaPrefsStoreProtocol {
	private let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func find(mangaId: Int64) throws -> ReaderMangaPrefsRecord? {
		try database.read { db in
			try ReaderMangaPrefsRecord.fetchOne(db, key: mangaId)
		}
	}

	public func upsert(_ record: ReaderMangaPrefsRecord) throws {
		var updated = record
		let now = Int64(Date().timeIntervalSince1970 * 1000)
		updated.updatedAt = now
		try database.write { db in
			if let existing = try ReaderMangaPrefsRecord.fetchOne(db, key: record.mangaId) {
				updated.createdAt = existing.createdAt
			} else if updated.createdAt == 0 {
				updated.createdAt = now
			}
			try updated.save(db)
		}
	}

	public func delete(mangaId: Int64) throws {
		try database.write { db in
			_ = try ReaderMangaPrefsRecord.deleteOne(db, key: mangaId)
		}
	}
}

import Foundation
import GRDB

public protocol MangaPrefsStoreProtocol: Sendable {
	func find(mangaId: Int64) async throws -> MangaPrefsRecord?
	func upsert(_ record: MangaPrefsRecord) async throws
	func setReaderMode(mangaId: Int64, mode: Int) async throws
}

public actor GRDBMangaPrefsStore: MangaPrefsStoreProtocol {
	private let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func find(mangaId: Int64) throws -> MangaPrefsRecord? {
		try database.read { db in
			try MangaPrefsRecord.fetchOne(db, key: mangaId)
		}
	}

	public func upsert(_ record: MangaPrefsRecord) throws {
		try database.write { db in
			try record.save(db)
		}
	}

	public func setReaderMode(mangaId: Int64, mode: Int) throws {
		try database.write { db in
			var current = try MangaPrefsRecord.fetchOne(db, key: mangaId) ?? MangaPrefsRecord(mangaId: mangaId)
			current.mode = mode
			try current.save(db)
		}
	}
}

import Foundation
import GRDB

public protocol TracksStoreProtocol: Sendable {
	func fetchTrack(mangaId: Int64) async throws -> TrackRecord?
	func fetchAllTracks() async throws -> [TrackRecord]
	func upsertTrack(_ record: TrackRecord) async throws
	func insertTrackLog(_ record: TrackLogRecord) async throws
	func fetchRecentLogs(limit: Int) async throws -> [TrackLogRecord]
	func clearNewChapters(mangaId: Int64) async throws
}

public actor TracksStore: TracksStoreProtocol {
	private let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func fetchTrack(mangaId: Int64) throws -> TrackRecord? {
		try database.read { db in
			try TrackRecord.fetchOne(db, key: mangaId)
		}
	}

	public func fetchAllTracks() throws -> [TrackRecord] {
		try database.read { db in
			try TrackRecord.fetchAll(db)
		}
	}

	public func upsertTrack(_ record: TrackRecord) throws {
		try database.write { db in
			try record.save(db)
		}
	}

	public func insertTrackLog(_ record: TrackLogRecord) throws {
		try database.write { db in
			var mutable = record
			try mutable.insert(db)
		}
	}

	public func fetchRecentLogs(limit: Int = 50) throws -> [TrackLogRecord] {
		try database.read { db in
			try TrackLogRecord
				.order(Column("created_at").desc)
				.limit(limit)
				.fetchAll(db)
		}
	}

	public func clearNewChapters(mangaId: Int64) throws {
		try database.write { db in
			try db.execute(
				sql: "UPDATE tracks SET chapters_new = 0 WHERE manga_id = ?",
				arguments: [mangaId]
			)
			try db.execute(
				sql: "UPDATE track_logs SET unread = 0 WHERE manga_id = ?",
				arguments: [mangaId]
			)
		}
	}
}

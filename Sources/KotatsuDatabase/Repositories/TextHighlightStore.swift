import Foundation
import GRDB

public protocol TextHighlightStoreProtocol: Sendable {
	func fetch(mangaId: Int64, chapterId: Int64) async throws -> [TextHighlightRecord]
	func insert(_ record: TextHighlightRecord) async throws -> TextHighlightRecord
	func delete(id: Int64) async throws
	func deleteForChapter(mangaId: Int64, chapterId: Int64) async throws
}

public actor GRDBTextHighlightStore: TextHighlightStoreProtocol {
	private let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func fetch(mangaId: Int64, chapterId: Int64) throws -> [TextHighlightRecord] {
		try database.read { db in
			try TextHighlightRecord
				.filter(Column("manga_id") == mangaId && Column("chapter_id") == chapterId)
				.order(Column("start_block").asc, Column("start_offset").asc)
				.fetchAll(db)
		}
	}

	public func insert(_ record: TextHighlightRecord) throws -> TextHighlightRecord {
		var toSave = record
		try database.write { db in
			try toSave.insert(db)
		}
		return toSave
	}

	public func delete(id: Int64) throws {
		try database.write { db in
			_ = try TextHighlightRecord.deleteOne(db, key: id)
		}
	}

	public func deleteForChapter(mangaId: Int64, chapterId: Int64) throws {
		try database.write { db in
			_ = try TextHighlightRecord
				.filter(Column("manga_id") == mangaId && Column("chapter_id") == chapterId)
				.deleteAll(db)
		}
	}
}

import Foundation
import GRDB
import KotatsuCore

public protocol ChaptersStoreProtocol: Sendable {
	func findAll(mangaId: Int64) async throws -> [ChapterRecord]
	func replaceAll(mangaId: Int64, chapters: [ChapterRecord]) async throws
	func replaceDomainChapters(mangaId: Int64, chapters: [MangaChapter]) async throws
}

public actor GRDBChaptersStore: ChaptersStoreProtocol {
	let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func findAll(mangaId: Int64) throws -> [ChapterRecord] {
		try database.read { db in
			try ChapterRecord
				.filter(Column("manga_id") == mangaId)
				.order(Column("index").asc)
				.fetchAll(db)
		}
	}

	public func replaceAll(mangaId: Int64, chapters: [ChapterRecord]) throws {
		try database.write { db in
			try ChapterRecord
				.filter(Column("manga_id") == mangaId)
				.deleteAll(db)
			for chapter in chapters {
				try chapter.insert(db)
			}
		}
	}
}

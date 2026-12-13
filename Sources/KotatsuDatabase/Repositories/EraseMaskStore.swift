import Foundation
import GRDB

public protocol EraseMaskStoreProtocol: Sendable {
	func fetchMasks(mangaId: Int64, chapterId: Int64) async throws -> [EraseMaskRecord]
	func fetchMasks(mangaId: Int64, chapterId: Int64, pageIndex: Int) async throws -> [EraseMaskRecord]
	func fetchAllMasks() async throws -> [EraseMaskRecord]
	func replacePageMasks(mangaId: Int64, chapterId: Int64, pageIndex: Int, records: [EraseMaskRecord]) async throws
	func upsertMasks(_ records: [EraseMaskRecord]) async throws
	func restoreMasksAtomically(_ records: [EraseMaskRecord]) async throws
	func clearPageMasks(mangaId: Int64, chapterId: Int64, pageIndex: Int) async throws
	func clearChapterMasks(mangaId: Int64, chapterId: Int64) async throws
	func setPageVisibility(mangaId: Int64, chapterId: Int64, pageIndex: Int, isVisible: Bool) async throws
}

public actor GRDBEraseMaskStore: EraseMaskStoreProtocol {
	private let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func fetchMasks(mangaId: Int64, chapterId: Int64) throws -> [EraseMaskRecord] {
		try database.read { db in
			try EraseMaskRecord
				.filter(
					Column("manga_id") == mangaId &&
					Column("chapter_id") == chapterId
				)
				.order(Column("page_index").asc, Column("id").asc)
				.fetchAll(db)
		}
	}

	public func fetchMasks(mangaId: Int64, chapterId: Int64, pageIndex: Int) throws -> [EraseMaskRecord] {
		try database.read { db in
			try EraseMaskRecord
				.filter(
					Column("manga_id") == mangaId &&
					Column("chapter_id") == chapterId &&
					Column("page_index") == pageIndex
				)
				.order(Column("id").asc)
				.fetchAll(db)
		}
	}

	public func fetchAllMasks() throws -> [EraseMaskRecord] {
		try database.read { db in
			try EraseMaskRecord
				.order(Column("manga_id").asc, Column("chapter_id").asc, Column("page_index").asc, Column("id").asc)
				.fetchAll(db)
		}
	}

	public func replacePageMasks(
		mangaId: Int64,
		chapterId: Int64,
		pageIndex: Int,
		records: [EraseMaskRecord]
	) throws {
		try database.write { db in
			try EraseMaskRecord
				.filter(
					Column("manga_id") == mangaId &&
					Column("chapter_id") == chapterId &&
					Column("page_index") == pageIndex
				)
				.deleteAll(db)

			for var record in records {
				record.id = nil
				record.mangaId = mangaId
				record.chapterId = chapterId
				record.pageIndex = pageIndex
				try record.insert(db, onConflict: .replace)
			}
		}
	}

	public func upsertMasks(_ records: [EraseMaskRecord]) throws {
		guard !records.isEmpty else { return }
		try database.write { db in
			for var record in records {
				record.id = nil
				try record.insert(db, onConflict: .replace)
			}
		}
	}

	public func restoreMasksAtomically(_ records: [EraseMaskRecord]) throws {
		guard !records.isEmpty else { return }
		try database.write { db in
			for var record in records {
				record.id = nil
				try record.insert(db, onConflict: .replace)
			}
		}
	}

	public func clearPageMasks(mangaId: Int64, chapterId: Int64, pageIndex: Int) throws {
		try database.write { db in
			_ = try EraseMaskRecord
				.filter(
					Column("manga_id") == mangaId &&
					Column("chapter_id") == chapterId &&
					Column("page_index") == pageIndex
				)
				.deleteAll(db)
		}
	}

	public func clearChapterMasks(mangaId: Int64, chapterId: Int64) throws {
		try database.write { db in
			_ = try EraseMaskRecord
				.filter(
					Column("manga_id") == mangaId &&
					Column("chapter_id") == chapterId
				)
				.deleteAll(db)
		}
	}

	public func setPageVisibility(mangaId: Int64, chapterId: Int64, pageIndex: Int, isVisible: Bool) throws {
		let now = Int64(Date().timeIntervalSince1970 * 1000)
		try database.write { db in
			try db.execute(
				sql: """
				UPDATE erase_masks
				SET is_visible = ?, updated_at = ?
				WHERE manga_id = ? AND chapter_id = ? AND page_index = ?
				""",
				arguments: [isVisible, now, mangaId, chapterId, pageIndex]
			)
		}
	}
}

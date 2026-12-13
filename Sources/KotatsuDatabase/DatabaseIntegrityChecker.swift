import Foundation
import GRDB

public struct ForeignKeyViolationInfo: Equatable, Sendable {
	public let table: String
	public let rowId: Int64
	public let parentTable: String
	public let fkIndex: Int

	public init(table: String, rowId: Int64, parentTable: String, fkIndex: Int) {
		self.table = table
		self.rowId = rowId
		self.parentTable = parentTable
		self.fkIndex = fkIndex
	}
}

public struct DatabaseIntegrityReport: Equatable, Sendable {
	public let integrityCheckResult: String
	public let foreignKeyViolations: [ForeignKeyViolationInfo]
	public let orphanChaptersCount: Int
	public let orphanEraseMasksCount: Int
	public let orphanReaderPrefsCount: Int
	public let staleBackgroundTasksCount: Int
	public let archivedOrphanScrobblingsCount: Int

	public var isHealthy: Bool {
		integrityCheckResult.lowercased() == "ok"
			&& foreignKeyViolations.isEmpty
			&& orphanChaptersCount == 0
			&& orphanEraseMasksCount == 0
			&& orphanReaderPrefsCount == 0
	}
}

public enum DatabaseIntegrityChecker {
	public static func check(mangaDatabase: MangaDatabase) throws -> DatabaseIntegrityReport {
		try mangaDatabase.read { db in
			let integrity = try String.fetchOne(db, sql: "PRAGMA integrity_check") ?? "unknown"

			let fkRows = try Row.fetchAll(db, sql: "PRAGMA foreign_key_check")
			let violations: [ForeignKeyViolationInfo] = fkRows.map { row in
				ForeignKeyViolationInfo(
					table: row["table"] ?? "",
					rowId: row["rowid"] ?? 0,
					parentTable: row["parent"] ?? "",
					fkIndex: row["fkid"] ?? 0
				)
			}

			let orphanChapters = try Int.fetchOne(
				db,
				sql: "SELECT COUNT(*) FROM chapters WHERE manga_id NOT IN (SELECT manga_id FROM manga)"
			) ?? 0

			let orphanMasks = try Int.fetchOne(
				db,
				sql: "SELECT COUNT(*) FROM erase_masks WHERE manga_id NOT IN (SELECT manga_id FROM manga)"
			) ?? 0

			let orphanPrefs = try Int.fetchOne(
				db,
				sql: "SELECT COUNT(*) FROM reader_manga_preferences WHERE manga_id NOT IN (SELECT manga_id FROM manga)"
			) ?? 0

			let staleBgTasks = try Int.fetchOne(
				db,
				sql: """
				SELECT COUNT(*) FROM background_download_tasks b
				WHERE NOT EXISTS (
					SELECT 1 FROM download_chapters d
					WHERE d.manga_id = b.manga_id AND d.chapter_id = b.chapter_id
				)
				"""
			) ?? 0

			let hasOrphanArchive = try db.tableExists("scrobblings_orphans")
			let archivedScrobblings = hasOrphanArchive
				? (try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM scrobblings_orphans") ?? 0)
				: 0

			return DatabaseIntegrityReport(
				integrityCheckResult: integrity,
				foreignKeyViolations: violations,
				orphanChaptersCount: orphanChapters,
				orphanEraseMasksCount: orphanMasks,
				orphanReaderPrefsCount: orphanPrefs,
				staleBackgroundTasksCount: staleBgTasks,
				archivedOrphanScrobblingsCount: archivedScrobblings
			)
		}
	}

	public static func check(communityDatabase: CommunityDatabase) throws -> (integrityResult: String, foreignKeyViolations: Int) {
		try communityDatabase.read { db in
			let integrity = try String.fetchOne(db, sql: "PRAGMA integrity_check") ?? "unknown"
			let fkCount = try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").count
			return (integrity, fkCount)
		}
	}
}

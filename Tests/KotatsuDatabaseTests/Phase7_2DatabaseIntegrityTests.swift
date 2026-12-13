import XCTest
import GRDB
@testable import KotatsuCore
@testable import KotatsuDatabase

final class Phase7_2DatabaseIntegrityTests: XCTestCase {
	func testFreshDatabaseRunsAllMigrationsThroughV8AndIsHealthy() throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "db-v8-fresh-\(UUID().uuidString)"))
		let applied = try db.read { database in
			try MangaDatabase.migrator.appliedIdentifiers(database)
		}
		XCTAssertTrue(applied.contains("v8_scrobblings_fk_cascade"))

		let report = try DatabaseIntegrityChecker.check(mangaDatabase: db)
		XCTAssertTrue(report.isHealthy)
		XCTAssertEqual(report.integrityCheckResult.lowercased(), "ok")
		XCTAssertTrue(report.foreignKeyViolations.isEmpty)

		let community = try CommunityDatabase(storageMode: .inMemory(name: "comm-v8-\(UUID().uuidString)"))
		let commReport = try DatabaseIntegrityChecker.check(communityDatabase: community)
		XCTAssertEqual(commReport.integrityResult.lowercased(), "ok")
		XCTAssertEqual(commReport.foreignKeyViolations, 0)
	}

	func testMigrationFromV7PreservesValidAndArchivesOrphanScrobblings() throws {
		let tempURL = FileManager.default.temporaryDirectory
			.appendingPathComponent("manga-v7-to-v8-\(UUID().uuidString).sqlite")
		defer { try? FileManager.default.removeItem(at: tempURL) }

		// 1. Create a v7 database manually via migrator(upTo:)
		let config = DatabaseConfigurationFactory.makeGRDBConfiguration()
		let pool = try DatabasePool(path: tempURL.path, configuration: config)
		try MangaDatabase.migrator.migrate(pool, upTo: "v7_tts_preferences")

		try pool.write { db in
			try db.execute(
				sql: """
				INSERT INTO manga (manga_id, title, url, public_url, rating, nsfw, cover_url, source)
				VALUES (1, 'Valid Manga', '/m/1', 'https://example.com/1', 0.0, 0, '', 'TEST')
				"""
			)
			// Valid scrobbling
			try db.execute(
				sql: """
				INSERT INTO scrobblings (scrobbler, id, manga_id, target_id, status, chapter, comment, rating)
				VALUES (2, 100, 1, 500, 'READING', 12, 'Good', 8.5)
				"""
			)
			// Pre-existing orphan scrobbling (allowed in v1-v7 before FK existed)
			try db.execute(
				sql: """
				INSERT INTO scrobblings (scrobbler, id, manga_id, target_id, status, chapter, comment, rating)
				VALUES (2, 101, 9999, 501, 'COMPLETED', 50, NULL, 9.0)
				"""
			)
		}

		// 2. Open with MangaDatabase (migrates v7 -> v8)
		let migratedDB = try MangaDatabase(storageMode: .file(tempURL))
		let validCount = try migratedDB.read { db in
			try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM scrobblings WHERE manga_id = 1")
		}
		XCTAssertEqual(validCount, 1)

		let report = try DatabaseIntegrityChecker.check(mangaDatabase: migratedDB)
		XCTAssertTrue(report.isHealthy)
		XCTAssertEqual(report.archivedOrphanScrobblingsCount, 1)

		// 3. Re-open to verify migration v8 does not run twice
		let reopened = try MangaDatabase(storageMode: .file(tempURL))
		let appliedCount = try reopened.read { db in
			try MangaDatabase.migrator.appliedIdentifiers(db).filter { $0 == "v8_scrobblings_fk_cascade" }.count
		}
		XCTAssertEqual(appliedCount, 1)
	}

	func testScrobblingsForeignKeyEnforcementAndCascadeDelete() throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "db-scrobble-fk-\(UUID().uuidString)"))
		try db.write { database in
			for id in [10, 20] {
				try database.execute(
					sql: """
					INSERT INTO manga (manga_id, title, url, public_url, rating, nsfw, cover_url, source)
					VALUES (?, ?, ?, ?, 0.0, 0, '', 'TEST')
					""",
					arguments: [id, "Manga \(id)", "/m/\(id)", "https://example.com/\(id)"]
				)
			}
			try database.execute(
				sql: """
				INSERT INTO scrobblings (scrobbler, id, manga_id, target_id, status, chapter, comment, rating)
				VALUES (1, 1, 10, 100, 'READING', 5, NULL, 8.0),
				       (1, 2, 20, 200, 'READING', 9, NULL, 7.5)
				"""
			)
		}

		// Invalid parent manga_id must be rejected by foreign key constraint
		XCTAssertThrowsError(try db.write { database in
			try database.execute(
				sql: """
				INSERT INTO scrobblings (scrobbler, id, manga_id, target_id, status, chapter, comment, rating)
				VALUES (1, 3, 99999, 300, 'READING', 1, NULL, 0.0)
				"""
			)
		})

		// Deleting manga 10 cascades to its scrobbling while preserving manga 20's scrobbling
		try db.write { database in
			try database.execute(sql: "DELETE FROM manga WHERE manga_id = 10")
		}
		let count10 = try db.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM scrobblings WHERE manga_id = 10") }
		let count20 = try db.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM scrobblings WHERE manga_id = 20") }
		XCTAssertEqual(count10, 0)
		XCTAssertEqual(count20, 1)

		let report = try DatabaseIntegrityChecker.check(mangaDatabase: db)
		XCTAssertTrue(report.isHealthy)
	}

	func testTransactionRollbackLeavesNoPartialData() throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "db-rollback-\(UUID().uuidString)"))
		XCTAssertThrowsError(try db.write { database in
			try database.execute(
				sql: """
				INSERT INTO manga (manga_id, title, url, public_url, rating, nsfw, cover_url, source)
				VALUES (77, 'Rollback Manga', '/m/77', 'https://example.com/77', 0.0, 0, '', 'TEST')
				"""
			)
			// Trigger FK failure mid-transaction
			try database.execute(
				sql: """
				INSERT INTO scrobblings (scrobbler, id, manga_id, target_id, status, chapter, comment, rating)
				VALUES (1, 1, 88888, 1, NULL, 0, NULL, 0.0)
				"""
			)
		})

		let count = try db.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM manga WHERE manga_id = 77") }
		XCTAssertEqual(count, 0)
	}
}

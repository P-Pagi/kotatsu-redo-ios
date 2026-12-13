import XCTest
import ZIPFoundation
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuIntegrations
@testable import KotatsuReader
@testable import KotatsuStorage

final class Phase7_3BackupRestoreTests: XCTestCase {
	func testFullExportAndRestoreWithEPUBAssetsSettingsAndIntegrity() async throws {
		let sourceDB = try MangaDatabase(storageMode: .inMemory(name: "bak-src-\(UUID().uuidString)"))
		let targetDB = try MangaDatabase(storageMode: .inMemory(name: "bak-dst-\(UUID().uuidString)"))

		let srcRoot = FileManager.default.temporaryDirectory.appendingPathComponent("bak-src-dir-\(UUID().uuidString)", isDirectory: true)
		let dstRoot = FileManager.default.temporaryDirectory.appendingPathComponent("bak-dst-dir-\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: srcRoot, withIntermediateDirectories: true)
		try FileManager.default.createDirectory(at: dstRoot, withIntermediateDirectories: true)
		defer {
			try? FileManager.default.removeItem(at: srcRoot)
			try? FileManager.default.removeItem(at: dstRoot)
		}

		let srcStorage = LocalStorageManager(baseDirectoryURL: srcRoot)
		let dstStorage = LocalStorageManager(baseDirectoryURL: dstRoot)

		// Seed EPUB asset + cover + DB records in sourceDB
		let epubDir = srcStorage.mangaDirectoryURL.appendingPathComponent("epub", isDirectory: true)
		let coversDir = epubDir.appendingPathComponent("covers", isDirectory: true)
		try FileManager.default.createDirectory(at: coversDir, withIntermediateDirectories: true)

		let mangaId: Int64 = 777
		let epubURL = epubDir.appendingPathComponent("\(mangaId).epub")
		let coverURL = coversDir.appendingPathComponent("\(mangaId).jpg")
		try Data("PK\u{03}\u{04}dummy-epub".utf8).write(to: epubURL)
		try Data("JPEG-COVER".utf8).write(to: coverURL)

		try sourceDB.write { db in
			try db.execute(
				sql: """
				INSERT INTO manga (manga_id, title, url, public_url, rating, nsfw, cover_url, source, content_type)
				VALUES (?, 'Backup Novel', ?, ?, 0.0, 0, ?, 'LOCAL_EPUB', 'EPUB')
				""",
				arguments: [mangaId, epubURL.path, epubURL.absoluteString, coverURL.absoluteString]
			)
			try db.execute(
				sql: """
				INSERT INTO history (manga_id, created_at, updated_at, chapter_id, page, scroll, percent, deleted_at, chapters)
				VALUES (?, 1000, 2000, 1, 45, 0.5, 0.5, 0, 2)
				""",
				arguments: [mangaId]
			)
			try db.execute(
				sql: """
				INSERT INTO text_highlights (manga_id, chapter_id, start_block, start_offset, end_block, end_offset, color, quote, created_at)
				VALUES (?, 1, 0, 0, 0, 10, 0, 'Backup txt', 1000)
				""",
				arguments: [mangaId]
			)
		}

		let srcSuite = "bak-src-prefs-\(UUID().uuidString)"
		let dstSuite = "bak-dst-prefs-\(UUID().uuidString)"
		let srcDefaults = UserDefaults(suiteName: srcSuite)!
		let dstDefaults = UserDefaults(suiteName: dstSuite)!
		defer {
			srcDefaults.removePersistentDomain(forName: srcSuite)
			dstDefaults.removePersistentDomain(forName: dstSuite)
		}
		let srcSettings = await MainActor.run {
			let s = AppSettings(userDefaults: srcDefaults)
			s.novelFontSize = 24
			s.ttsSpeakingRate = 0.7
			return s
		}
		let dstSettings = await MainActor.run { AppSettings(userDefaults: dstDefaults) }

		let exporter = KotatsuBackupService(
			eraseMaskStore: GRDBEraseMaskStore(database: sourceDB),
			databaseStore: GRDBBackupDatabaseStore(database: sourceDB),
			storageManager: srcStorage,
			appSettings: srcSettings
		)
		let archiveData = try await exporter.exportBackupData()

		let archive = try Archive(data: archiveData, accessMode: .read)
		XCTAssertNotNil(archive["manifest.json"])
		XCTAssertNotNil(archive["index.json"])
		XCTAssertNotNil(archive["manga.json"])
		XCTAssertNotNil(archive["history.json"])
		XCTAssertNotNil(archive["text_highlights.json"])
		XCTAssertNotNil(archive["settings.json"])
		XCTAssertNotNil(archive["assets/epub/\(mangaId).epub"])
		XCTAssertNotNil(archive["assets/epub/covers/\(mangaId).jpg"])

		let restorer = KotatsuBackupService(
			eraseMaskStore: GRDBEraseMaskStore(database: targetDB),
			databaseStore: GRDBBackupDatabaseStore(database: targetDB),
			storageManager: dstStorage,
			appSettings: dstSettings
		)
		let report = try await restorer.restoreBackupData(archiveData)
		XCTAssertFalse(report.isLegacyBackup)
		XCTAssertEqual(report.restoredMangaCount, 1)
		XCTAssertEqual(report.restoredAssetsCount, 2)

		let expectedDstEPUB = dstStorage.mangaDirectoryURL.appendingPathComponent("epub/\(mangaId).epub")
		XCTAssertTrue(FileManager.default.fileExists(atPath: expectedDstEPUB.path))

		let restoredHistory = try await GRDBHistoryStore(database: targetDB).find(mangaId: mangaId)
		XCTAssertEqual(restoredHistory?.page, 45)
		let restoredHighlights = try await GRDBTextHighlightStore(database: targetDB).fetch(mangaId: mangaId, chapterId: 1)
		XCTAssertEqual(restoredHighlights.count, 1)

		let restoredFontSize = await MainActor.run { dstSettings.novelFontSize }
		XCTAssertEqual(restoredFontSize, 24)

		let health = try DatabaseIntegrityChecker.check(mangaDatabase: targetDB)
		XCTAssertTrue(health.isHealthy)
	}

	func testLegacyBackupsWithoutManifestStillRestore() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "bak-legacy-\(UUID().uuidString)"))
		let restorer = KotatsuBackupService(
			eraseMaskStore: GRDBEraseMaskStore(database: db),
			databaseStore: GRDBBackupDatabaseStore(database: db)
		)

		// Legacy .bk.zip with only index.json
		let zip = try Archive(accessMode: .create)
		let idxData = try JSONEncoder().encode(BackupIndex(version: 1, sections: []))
		try zip.addEntry(with: "index.json", type: .file, uncompressedSize: Int64(idxData.count)) { pos, size in
			idxData.subdata(in: Int(pos)..<min(idxData.count, Int(pos) + size))
		}
		let report = try await restorer.restoreBackupData(zip.data!)
		XCTAssertTrue(report.isLegacyBackup)
		XCTAssertEqual(report.restoredMangaCount, 0)
	}

	func testSecurityChecksumMismatchUnsupportedVersionAndZipSlip() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "bak-sec-\(UUID().uuidString)"))
		let restorer = KotatsuBackupService(
			eraseMaskStore: GRDBEraseMaskStore(database: db),
			databaseStore: GRDBBackupDatabaseStore(database: db),
			limits: BackupSecurityLimits(maxArchiveBytes: 1024 * 1024, maxSingleEntryBytes: 512 * 1024, maxJSONPayloadBytes: 512 * 1024, maxTotalExtractedBytes: 1024 * 1024, maxEntryCount: 50)
		)

		// 1. Checksum mismatch
		let badChecksumZip = try Archive(accessMode: .create)
		let emptyArray = Data("[]".utf8)
		let badManifest = BackupManifest(
			sections: [
				BackupManifestSectionEntry(section: "TAGS", fileName: "tags.json", byteSize: Int64(emptyArray.count), sha256: "0000deadbeef", recordCount: 0)
			]
		)
		let manifestData = try JSONEncoder().encode(badManifest)
		try badChecksumZip.addEntry(with: "manifest.json", type: .file, uncompressedSize: Int64(manifestData.count)) { p, s in manifestData.subdata(in: Int(p)..<min(manifestData.count, Int(p) + s)) }
		try badChecksumZip.addEntry(with: "tags.json", type: .file, uncompressedSize: Int64(emptyArray.count)) { p, s in emptyArray.subdata(in: Int(p)..<min(emptyArray.count, Int(p) + s)) }

		do {
			_ = try await restorer.restoreBackupData(badChecksumZip.data!)
			XCTFail("Expected checksumMismatch")
		} catch let err as BackupError {
			XCTAssertEqual(err, .checksumMismatch("tags.json"))
		}

		// 2. Unsupported version
		let badVerZip = try Archive(accessMode: .create)
		let verManifest = try JSONEncoder().encode(BackupManifest(formatVersion: 99, sections: []))
		try badVerZip.addEntry(with: "manifest.json", type: .file, uncompressedSize: Int64(verManifest.count)) { p, s in verManifest.subdata(in: Int(p)..<min(verManifest.count, Int(p) + s)) }
		do {
			_ = try await restorer.restoreBackupData(badVerZip.data!)
			XCTFail("Expected unsupportedVersion")
		} catch let err as BackupError {
			XCTAssertEqual(err, .unsupportedVersion(99))
		}

		// 3. Zip Slip
		XCTAssertThrowsError(try KotatsuBackupService.sanitizeArchivePath("../evil.json"))
		XCTAssertThrowsError(try KotatsuBackupService.sanitizeArchivePath("/abs/evil.json"))
	}

	func testAtomicRollbackOnMidRestoreDatabaseFailure() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "bak-rollback-\(UUID().uuidString)"))
		let store = GRDBBackupDatabaseStore(database: db)
		let restorer = KotatsuBackupService(
			eraseMaskStore: GRDBEraseMaskStore(database: db),
			databaseStore: store
		)

		// Valid tag + history referencing non-existent manga_id 88888 (FK violation)
		let tagsData = try JSONEncoder().encode([TagRecord(tagId: 1, title: "Action", key: "action", source: "TEST")])
		let historyData = try JSONEncoder().encode([HistoryRecord(mangaId: 88888, createdAt: 1, updatedAt: 1, chapterId: 1, page: 1, scroll: 0, percent: 0.1, chapters: 1)])

		let manifest = BackupManifest(sections: [
			BackupManifestSectionEntry(section: "TAGS", fileName: "tags.json", byteSize: Int64(tagsData.count), sha256: KotatsuBackupService.sha256Hex(of: tagsData), recordCount: 1),
			BackupManifestSectionEntry(section: "HISTORY", fileName: "history.json", byteSize: Int64(historyData.count), sha256: KotatsuBackupService.sha256Hex(of: historyData), recordCount: 1),
		])
		let manifestData = try JSONEncoder().encode(manifest)
		let zip = try Archive(accessMode: .create)
		try zip.addEntry(with: "manifest.json", type: .file, uncompressedSize: Int64(manifestData.count)) { p, s in manifestData.subdata(in: Int(p)..<min(manifestData.count, Int(p) + s)) }
		try zip.addEntry(with: "tags.json", type: .file, uncompressedSize: Int64(tagsData.count)) { p, s in tagsData.subdata(in: Int(p)..<min(tagsData.count, Int(p) + s)) }
		try zip.addEntry(with: "history.json", type: .file, uncompressedSize: Int64(historyData.count)) { p, s in historyData.subdata(in: Int(p)..<min(historyData.count, Int(p) + s)) }

		do {
			_ = try await restorer.restoreBackupData(zip.data!)
			XCTFail("Expected FK rollback")
		} catch {
			let tagCount = try db.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM tags") }
			XCTAssertEqual(tagCount, 0)
		}
	}
}

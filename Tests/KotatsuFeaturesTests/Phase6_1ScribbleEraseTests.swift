import XCTest
import CoreGraphics
import ZIPFoundation
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuIntegrations
@testable import KotatsuReader

final class Phase6_1ScribbleEraseTests: XCTestCase {
	func testNormalizedCoordinateConversionAcrossZoomAndPan() {
		let viewport = CGSize(width: 400, height: 800)
		let imageSize = CGSize(width: 800, height: 1200)
		let unscaledRect = ImageCoordinateSystem.aspectFitRect(imageSize: imageSize, in: viewport)

		let stateZoomed = ZoomViewportState(
			viewportSize: viewport,
			imageSize: imageSize,
			zoomScale: 2.0,
			contentOffset: CGPoint(x: 100, y: 150),
			contentInset: .zero
		)

		let normalized = NormalizedPoint(x: 0.5, y: 0.5)
		let screenPt = ImageCoordinateSystem.normalizedToScreen(normalized.cgPoint, state: stateZoomed)
		let roundTripped = ImageCoordinateSystem.screenToNormalized(screenPt, state: stateZoomed, clamp: false)

		XCTAssertNotNil(roundTripped)
		XCTAssertEqual(roundTripped!.x, normalized.x, accuracy: 0.001)
		XCTAssertEqual(roundTripped!.y, normalized.y, accuracy: 0.001)
		XCTAssertGreaterThan(unscaledRect.width, 0)
	}

	func testNormalizedCoordinateConversionPortraitAndLandscape() {
		let portraitRect = ImageCoordinateSystem.aspectFitRect(
			imageSize: CGSize(width: 800, height: 1200),
			in: CGSize(width: 390, height: 844)
		)
		let landscapeRect = ImageCoordinateSystem.aspectFitRect(
			imageSize: CGSize(width: 1600, height: 900),
			in: CGSize(width: 844, height: 390)
		)

		let pNorm = ImageCoordinateSystem.imageSpaceToNormalized(
			CGPoint(x: portraitRect.midX, y: portraitRect.midY),
			unscaledImageRect: portraitRect
		)
		let lNorm = ImageCoordinateSystem.imageSpaceToNormalized(
			CGPoint(x: landscapeRect.midX, y: landscapeRect.midY),
			unscaledImageRect: landscapeRect
		)

		XCTAssertEqual(pNorm?.x ?? -1, 0.5, accuracy: 0.001)
		XCTAssertEqual(pNorm?.y ?? -1, 0.5, accuracy: 0.001)
		XCTAssertEqual(lNorm?.x ?? -1, 0.5, accuracy: 0.001)
		XCTAssertEqual(lNorm?.y ?? -1, 0.5, accuracy: 0.001)
	}

	@MainActor
	func testUndoRedoAndClearMask() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "erase-undo-\(UUID().uuidString)"))
		try seedManga(db: db, mangaId: 10)
		let store = GRDBEraseMaskStore(database: db)
		let manager = EraseMaskManager(store: store)
		let key = ErasePageKey(mangaId: 10, chapterId: 100, pageIndex: 2)

		let stroke1 = EraseStroke(points: [NormalizedPoint(x: 0.1, y: 0.1), NormalizedPoint(x: 0.2, y: 0.2)])
		let stroke2 = EraseStroke(points: [NormalizedPoint(x: 0.3, y: 0.3), NormalizedPoint(x: 0.4, y: 0.4)])

		manager.commitStroke(stroke1, for: key)
		manager.commitStroke(stroke2, for: key)
		XCTAssertEqual(manager.state(for: key).strokes.count, 2)
		XCTAssertTrue(manager.canUndo(for: key))

		manager.undo(for: key)
		XCTAssertEqual(manager.state(for: key).strokes.count, 1)
		XCTAssertTrue(manager.canRedo(for: key))

		manager.redo(for: key)
		XCTAssertEqual(manager.state(for: key).strokes.count, 2)

		manager.clearMask(for: key)
		XCTAssertTrue(manager.state(for: key).isEmpty)
		XCTAssertTrue(manager.canUndo(for: key))
	}

	@MainActor
	func testMaskPersistenceAndIsolationAcrossMangaChapterPage() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "erase-persist-\(UUID().uuidString)"))
		try seedManga(db: db, mangaId: 1)
		try seedManga(db: db, mangaId: 2)
		let store = GRDBEraseMaskStore(database: db)

		let keyA = ErasePageKey(mangaId: 1, chapterId: 10, pageIndex: 0)
		let keyB = ErasePageKey(mangaId: 1, chapterId: 10, pageIndex: 1)
		let keyC = ErasePageKey(mangaId: 2, chapterId: 10, pageIndex: 0)

		let manager = EraseMaskManager(store: store)
		manager.commitStroke(
			EraseStroke(points: [NormalizedPoint(x: 0.2, y: 0.2)], normalizedBrushWidth: 0.05),
			for: keyA
		)
		try await Task.sleep(nanoseconds: 100_000_000)

		let reloaded = EraseMaskManager(store: store)
		await reloaded.loadMasks(mangaId: 1, chapterId: 10)
		XCTAssertEqual(reloaded.state(for: keyA).strokes.count, 1)
		XCTAssertTrue(reloaded.state(for: keyB).isEmpty)
		XCTAssertTrue(reloaded.state(for: keyC).isEmpty)
	}

	func testDoublePageSpreadUsesSourcePageIdentity() {
		let p0 = ReaderPageItem(chapterId: 55, index: 0, page: MangaPage(id: 1, url: "p0", sourceName: "MANGADEX"), resolvedURL: nil)
		let p1 = ReaderPageItem(chapterId: 55, index: 1, page: MangaPage(id: 2, url: "p1", sourceName: "MANGADEX"), resolvedURL: nil)
		let p2 = ReaderPageItem(chapterId: 55, index: 2, page: MangaPage(id: 3, url: "p2", sourceName: "MANGADEX"), resolvedURL: nil)

		let spreads = ReaderSpreadBuilder.buildSpreads(from: [p0, p1, p2], isDoublePage: true, isRTL: true)
		XCTAssertEqual(spreads.count, 2)
		let secondSpreadPages = spreads[1].pages
		XCTAssertEqual(secondSpreadPages.map(\.index), [2, 1])

		let keyPage1 = ErasePageKey(mangaId: 9, chapterId: secondSpreadPages[1].chapterId, pageIndex: secondSpreadPages[1].index)
		let keyPage2 = ErasePageKey(mangaId: 9, chapterId: secondSpreadPages[0].chapterId, pageIndex: secondSpreadPages[0].index)
		XCTAssertNotEqual(keyPage1, keyPage2)
		XCTAssertEqual(keyPage1.pageIndex, 1)
		XCTAssertEqual(keyPage2.pageIndex, 2)
	}

	func testCorruptStrokeJSONHandledSafely() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "erase-corrupt-\(UUID().uuidString)"))
		try seedManga(db: db, mangaId: 7)
		let store = GRDBEraseMaskStore(database: db)

		let corruptRecord = EraseMaskRecord(
			mangaId: 7,
			chapterId: 70,
			pageIndex: 0,
			strokeId: UUID().uuidString,
			strokeJson: "{not-valid-json",
			createdAt: 1000,
			updatedAt: 1000
		)
		try await store.upsertMasks([corruptRecord])

		let manager = await EraseMaskManager(store: store)
		await manager.loadMasks(mangaId: 7, chapterId: 70)
		let state = await manager.state(for: ErasePageKey(mangaId: 7, chapterId: 70, pageIndex: 0))
		XCTAssertTrue(state.isEmpty)
	}

	func testBackupExportRestoreDeduplicationAndLegacyCompatibility() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "erase-backup-\(UUID().uuidString)"))
		try seedManga(db: db, mangaId: 42)
		let store = GRDBEraseMaskStore(database: db)
		let backup = KotatsuBackupService(eraseMaskStore: store)

		let pts = EraseStroke.encodePoints([NormalizedPoint(x: 0.25, y: 0.75)])!
		let record = EraseMaskRecord(
			mangaId: 42,
			chapterId: 101,
			pageIndex: 3,
			strokeId: UUID().uuidString,
			strokeJson: pts,
			brushSize: 0.04,
			colorMode: EraseMaskColorMode.black.rawValue,
			isPageHidden: false,
			isVisible: true,
			createdAt: 1000,
			updatedAt: 1000
		)
		try await store.upsertMasks([record])

		let exported = try await backup.exportBackupData()
		XCTAssertEqual(exported.prefix(2), Data([0x50, 0x4B]))
		let zip = try Archive(data: exported, accessMode: .read)
		XCTAssertNotNil(zip["index.json"])
		XCTAssertNotNil(zip["hidden_images.json"])

		try await store.clearPageMasks(mangaId: 42, chapterId: 101, pageIndex: 3)

		// Restore twice to verify deduplication
		let report1 = try await backup.restoreBackupData(exported)
		let report2 = try await backup.restoreBackupData(exported)
		XCTAssertEqual(report1.restoredHiddenImages, 1)
		XCTAssertEqual(report2.restoredHiddenImages, 1)

		let restored = try await store.fetchMasks(mangaId: 42, chapterId: 101, pageIndex: 3)
		XCTAssertEqual(restored.count, 1)

		// Legacy .bk.zip without hidden_images.json must succeed cleanly
		let legacyZip = try Archive(accessMode: .create)
		let legacyIndex = try JSONEncoder().encode(BackupIndex(version: 1, sections: ["HISTORY"]))
		try legacyZip.addEntry(with: "index.json", type: .file, uncompressedSize: Int64(legacyIndex.count)) { pos, size in
			legacyIndex.subdata(in: Int(pos)..<min(legacyIndex.count, Int(pos) + size))
		}
		let legacyReport = try await backup.restoreBackupData(legacyZip.data!)
		XCTAssertEqual(legacyReport.restoredHiddenImages, 0)
		XCTAssertEqual(legacyReport.skippedInvalidEntries, 0)
	}

	func testBackupCorruptSectionAndMidRestoreRollback() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "erase-rollback-\(UUID().uuidString)"))
		try seedManga(db: db, mangaId: 42)
		let store = GRDBEraseMaskStore(database: db)
		let backup = KotatsuBackupService(eraseMaskStore: store)

		// Corrupt hidden_images.json inside .bk.zip must fail without touching DB
		let corruptZip = try Archive(accessMode: .create)
		let corruptData = Data("not-json".utf8)
		try corruptZip.addEntry(with: "hidden_images.json", type: .file, uncompressedSize: Int64(corruptData.count)) { pos, size in
			corruptData.subdata(in: Int(pos)..<min(corruptData.count, Int(pos) + size))
		}
		do {
			_ = try await backup.restoreBackupData(corruptZip.data!)
			XCTFail("Expected BackupError.corruptSection")
		} catch let error as BackupError {
			XCTAssertEqual(error, .corruptSection("hidden_images.json"))
		}

		// Atomic rollback: 1 valid manga (42) + 1 missing manga (9999 -> FK violation)
		let pts = EraseStroke.encodePoints([NormalizedPoint(x: 0.5, y: 0.5)])!
		let validEntry = HiddenImageBackupEntry(
			mangaId: 42, chapterId: 1, pageIndex: 0, pageUrlHash: "",
			strokeId: UUID().uuidString, strokeJson: pts, brushSize: 0.03,
			colorMode: 0, isPageHidden: false, isVisible: true, createdAt: 1, updatedAt: 1
		)
		let failingFKEntry = HiddenImageBackupEntry(
			mangaId: 9999, chapterId: 1, pageIndex: 0, pageUrlHash: "",
			strokeId: UUID().uuidString, strokeJson: pts, brushSize: 0.03,
			colorMode: 0, isPageHidden: false, isVisible: true, createdAt: 1, updatedAt: 1
		)
		let mixedData = try JSONEncoder().encode([validEntry, failingFKEntry])
		let mixedZip = try Archive(accessMode: .create)
		try mixedZip.addEntry(with: "hidden_images.json", type: .file, uncompressedSize: Int64(mixedData.count)) { pos, size in
			mixedData.subdata(in: Int(pos)..<min(mixedData.count, Int(pos) + size))
		}

		do {
			_ = try await backup.restoreBackupData(mixedZip.data!)
			XCTFail("Expected foreign key transaction rollback")
		} catch {
			let remaining = try await store.fetchAllMasks()
			XCTAssertTrue(remaining.isEmpty)
		}
	}

	@MainActor
	func testHidePageVisibilityAndSerializedRapidStrokes() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "erase-serial-\(UUID().uuidString)"))
		try seedManga(db: db, mangaId: 11)
		let store = GRDBEraseMaskStore(database: db)
		let manager = EraseMaskManager(store: store)
		let key = ErasePageKey(mangaId: 11, chapterId: 22, pageIndex: 0)

		for i in 0..<5 {
			let stroke = EraseStroke(points: [NormalizedPoint(x: Double(i) * 0.1, y: 0.5)])
			manager.commitStroke(stroke, for: key)
		}
		manager.toggleHidePage(for: key)
		XCTAssertTrue(manager.state(for: key).isPageHidden)
		manager.toggleMaskVisibility(for: key)
		XCTAssertFalse(manager.state(for: key).isMaskVisible)

		try await Task.sleep(nanoseconds: 250_000_000)
		let fetched = try await store.fetchMasks(mangaId: 11, chapterId: 22, pageIndex: 0)
		XCTAssertEqual(fetched.count, 5)
		XCTAssertTrue(fetched.allSatisfy { $0.isPageHidden && !$0.isVisible })
	}

	private func seedManga(db: MangaDatabase, mangaId: Int64) throws {
		try db.write { database in
			try database.execute(
				sql: """
				INSERT INTO manga (manga_id, title, url, public_url, rating, nsfw, cover_url, source)
				VALUES (?, ?, ?, ?, ?, ?, ?, ?)
				""",
				arguments: [mangaId, "Test Manga \(mangaId)", "/m/\(mangaId)", "https://example.com/\(mangaId)", 0.0, false, "", "TEST"]
			)
		}
	}
}

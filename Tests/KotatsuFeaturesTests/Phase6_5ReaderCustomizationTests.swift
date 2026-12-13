import XCTest
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuReader

final class Phase6_5ReaderCustomizationTests: XCTestCase {
	func testGlobalDefaultsAndPartialPerMangaOverrides() {
		let global = GlobalReaderPreferences(
			mode: .standard,
			zoomMode: .fitCenter,
			maxZoomScale: 5.0,
			isTapZonesEnabled: true,
			imageFilter: .default,
			scribbleBrushSize: 0.035,
			scribbleColorMode: .backgroundMatch
		)

		let mangaAOverrides = ReaderMangaPrefsRecord(
			mangaId: 1,
			readerMode: ReaderMode.reversed.rawValue
		)
		let mangaDOverrides = ReaderMangaPrefsRecord(
			mangaId: 4,
			isFilterEnabled: true,
			cfGrayscale: true
		)
		let mangaEOverrides = ReaderMangaPrefsRecord(
			mangaId: 5,
			maxZoomScale: 7.5,
			doubleTapZoomScale: 3.5,
			scribbleBrushSize: 0.08
		)

		let resolvedA = ReaderPreferenceResolver.resolve(global: global, overrides: mangaAOverrides)
		XCTAssertEqual(resolvedA.snapshot.mode, .reversed)
		XCTAssertEqual(resolvedA.snapshot.maxZoomScale, 5.0)
		XCTAssertTrue(resolvedA.isOverridden(.readerMode))
		XCTAssertFalse(resolvedA.isOverridden(.maxZoomScale))

		let resolvedD = ReaderPreferenceResolver.resolve(global: global, overrides: mangaDOverrides)
		XCTAssertEqual(resolvedD.snapshot.mode, .standard)
		XCTAssertTrue(resolvedD.snapshot.imageFilter.isEnabled)
		XCTAssertTrue(resolvedD.snapshot.imageFilter.isGrayscale)
		XCTAssertTrue(resolvedD.isOverridden(.filterGrayscale))
		XCTAssertFalse(resolvedD.isOverridden(.filterSepia))

		let resolvedE = ReaderPreferenceResolver.resolve(global: global, overrides: mangaEOverrides)
		XCTAssertEqual(resolvedE.snapshot.maxZoomScale, 7.5)
		XCTAssertEqual(resolvedE.snapshot.doubleTapZoomScale, 3.5)
		XCTAssertEqual(resolvedE.scribbleBrushSize, 0.08, accuracy: 0.0001)
		XCTAssertEqual(resolvedE.snapshot.mode, .standard)
	}

	func testClearingSingleFieldAndGlobalChangePreservesOverride() {
		var global = GlobalReaderPreferences(mode: .standard, pageGap: 0)
		var overrides = ReaderMangaPrefsRecord(
			mangaId: 10,
			readerMode: ReaderMode.webtoon.rawValue,
			pageGap: 16
		)

		// Changing global mode must not overwrite manga override
		global.mode = .reversed
		global.pageGap = 8
		let resolved1 = ReaderPreferenceResolver.resolve(global: global, overrides: overrides)
		XCTAssertEqual(resolved1.snapshot.mode, .webtoon)
		XCTAssertEqual(resolved1.snapshot.pageGap, 16)

		// Clearing single field falls back to updated global
		overrides = ReaderPreferenceResolver.clearingField(.pageGap, in: overrides)
		let resolved2 = ReaderPreferenceResolver.resolve(global: global, overrides: overrides)
		XCTAssertEqual(resolved2.snapshot.mode, .webtoon)
		XCTAssertEqual(resolved2.snapshot.pageGap, 8)
		XCTAssertTrue(resolved2.isOverridden(.readerMode))
		XCTAssertFalse(resolved2.isOverridden(.pageGap))
	}

	func testDatabasePersistenceMigrationAndDeleteOverrides() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "prefs-v5-\(UUID().uuidString)"))
		try db.write { database in
			for id in [1, 2] {
				try database.execute(
					sql: """
					INSERT INTO manga (manga_id, title, url, public_url, rating, nsfw, cover_url, source)
					VALUES (?, ?, ?, ?, ?, ?, ?, ?)
					""",
					arguments: [id, "Manga \(id)", "/m/\(id)", "https://example.com/\(id)", 0.0, false, "", "TEST"]
				)
			}
		}

		let store = GRDBReaderMangaPrefsStore(database: db)
		let record1 = ReaderMangaPrefsRecord(
			mangaId: 1,
			readerMode: ReaderMode.reversed.rawValue,
			isTapZonesEnabled: false,
			isFilterEnabled: true,
			cfSepia: true,
			scribbleBrushSize: 0.06,
			scribbleColorMode: EraseMaskColorMode.black.rawValue
		)
		try await store.upsert(record1)

		let loaded1 = try await store.find(mangaId: 1)
		let loaded2 = try await store.find(mangaId: 2)
		XCTAssertEqual(loaded1?.readerMode, ReaderMode.reversed.rawValue)
		XCTAssertEqual(loaded1?.isTapZonesEnabled, false)
		XCTAssertEqual(loaded1?.cfSepia, true)
		XCTAssertEqual(loaded1?.scribbleColorMode, EraseMaskColorMode.black.rawValue)
		XCTAssertNil(loaded2)

		try await store.delete(mangaId: 1)
		let afterDelete = try await store.find(mangaId: 1)
		XCTAssertNil(afterDelete)
	}

	@MainActor
	func testAppSettingsResetReaderDefaults() {
		let suiteName = "kotatsu-test-\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suiteName)!
		let settings = AppSettings(userDefaults: defaults)

		settings.defaultReaderMode = .webtoon
		settings.readerMaxZoomScale = 8.0
		settings.isTapZonesEnabled = false
		settings.isImageFilterEnabled = true
		settings.scribbleBrushSize = 0.12

		settings.resetReaderDefaults()

		XCTAssertEqual(settings.defaultReaderMode, .standard)
		XCTAssertEqual(settings.readerMaxZoomScale, 5.0)
		XCTAssertTrue(settings.isTapZonesEnabled)
		XCTAssertFalse(settings.isImageFilterEnabled)
		XCTAssertEqual(settings.scribbleBrushSize, 0.035, accuracy: 0.0001)

		defaults.removePersistentDomain(forName: suiteName)
	}

	func testAll24FieldsOverrideAndClearing() {
		let global = GlobalReaderPreferences()
		var overrides = ReaderMangaPrefsRecord(
			mangaId: 99,
			readerMode: ReaderMode.reversed.rawValue,
			zoomMode: ZoomModePreference.fitWidth.rawValue,
			background: ReaderBackgroundPreference.black.rawValue,
			doublePageOnLandscape: true,
			pageGap: 12,
			preloadCount: 5,
			showPageNumbers: false,
			keepScreenAwake: false,
			isFullscreen: true,
			maxZoomScale: 6.5,
			doubleTapZoomScale: 3.0,
			resetZoomOnPageChange: false,
			isTapZonesEnabled: false,
			tapZoneEdgeWidth: 0.30,
			tapZoneCenterAction: TapAction.nextPage.rawValue,
			isFilterEnabled: true,
			cfBrightness: 0.25,
			cfContrast: 1.4,
			cfSaturation: 0.5,
			cfGrayscale: true,
			cfSepia: true,
			cfInvert: true,
			scribbleBrushSize: 0.09,
			scribbleColorMode: EraseMaskColorMode.white.rawValue,
			novelFontFamily: NovelFontFamily.sansSerif.rawValue,
			novelFontSize: 21.0,
			novelLineSpacing: 1.6,
			novelParagraphSpacing: 16.0,
			novelTextAlignment: NovelTextAlignment.justified.rawValue,
			novelHorizontalMargin: 28.0,
			novelTheme: NovelTheme.sepia.rawValue,
			ttsVoiceIdentifier: "com.apple.voice.compact.en-US.Samantha",
			ttsLanguageCode: "en-US",
			ttsSpeakingRate: 0.55,
			ttsPitchMultiplier: 1.1,
			ttsAutoNextChapter: false,
			ttsAutoScroll: false,
			ttsSentenceHighlighting: false
		)

		let fullResolved = ReaderPreferenceResolver.resolve(global: global, overrides: overrides)
		for field in ReaderPreferenceField.allCases {
			XCTAssertTrue(fullResolved.isOverridden(field), "Expected \(field.rawValue) to be overridden")
		}

		for field in ReaderPreferenceField.allCases {
			overrides = ReaderPreferenceResolver.clearingField(field, in: overrides)
			let partial = ReaderPreferenceResolver.resolve(global: global, overrides: overrides)
			XCTAssertFalse(partial.isOverridden(field), "Expected \(field.rawValue) to fall back to global")
		}
		XCTAssertFalse(ReaderPreferenceResolver.resolve(global: global, overrides: overrides).hasAnyOverride)
	}

	func testMangaSwitchingAndForeignKeyCascadeAndHistoryIsolation() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "prefs-cascade-\(UUID().uuidString)"))
		try db.write { database in
			for id in [1, 2] {
				try database.execute(
					sql: """
					INSERT INTO manga (manga_id, title, url, public_url, rating, nsfw, cover_url, source)
					VALUES (?, ?, ?, ?, ?, ?, ?, ?)
					""",
					arguments: [id, "Manga \(id)", "/m/\(id)", "https://example.com/\(id)", 0.0, false, "", "TEST"]
				)
			}
			try database.execute(
				sql: """
				INSERT INTO history (manga_id, created_at, updated_at, chapter_id, page, scroll, percent, chapters, deleted_at)
				VALUES (1, 1000, 1000, 10, 4, 0.0, 0.5, 10, 0)
				"""
			)
		}

		let prefsStore = GRDBReaderMangaPrefsStore(database: db)
		let eraseStore = GRDBEraseMaskStore(database: db)
		let historyStore = GRDBHistoryStore(database: db)

		try await prefsStore.upsert(ReaderMangaPrefsRecord(mangaId: 1, maxZoomScale: 3.0))
		let pts = EraseStroke.encodePoints([NormalizedPoint(x: 0.5, y: 0.5)])!
		try await eraseStore.upsertMasks([
			EraseMaskRecord(mangaId: 1, chapterId: 10, pageIndex: 0, strokeId: UUID().uuidString, strokeJson: pts, createdAt: 1000, updatedAt: 1000)
		])

		let global = GlobalReaderPreferences(maxZoomScale: 5.0)
		// Manga A -> 3.0x; Manga B -> 5.0x (global); Manga A again -> 3.0x
		let resolvedA1 = ReaderPreferenceResolver.resolve(global: global, overrides: try await prefsStore.find(mangaId: 1))
		let resolvedB = ReaderPreferenceResolver.resolve(global: global, overrides: try await prefsStore.find(mangaId: 2))
		let resolvedA2 = ReaderPreferenceResolver.resolve(global: global, overrides: try await prefsStore.find(mangaId: 1))
		XCTAssertEqual(resolvedA1.snapshot.maxZoomScale, 3.0)
		XCTAssertEqual(resolvedB.snapshot.maxZoomScale, 5.0)
		XCTAssertEqual(resolvedA2.snapshot.maxZoomScale, 3.0)

		// Deleting manga overrides must not delete history or erase masks
		try await prefsStore.delete(mangaId: 1)
		let historyAfter = try await historyStore.find(mangaId: 1)
		let masksAfter = try await eraseStore.fetchMasks(mangaId: 1, chapterId: 10)
		XCTAssertEqual(historyAfter?.page, 4)
		XCTAssertEqual(masksAfter.count, 1)

		// Re-insert override and delete manga -> FK cascade removes override
		try await prefsStore.upsert(ReaderMangaPrefsRecord(mangaId: 1, maxZoomScale: 3.0))
		try db.write { database in
			try database.execute(sql: "DELETE FROM manga WHERE manga_id = 1")
		}
		let cascaded = try await prefsStore.find(mangaId: 1)
		XCTAssertNil(cascaded)
	}
}

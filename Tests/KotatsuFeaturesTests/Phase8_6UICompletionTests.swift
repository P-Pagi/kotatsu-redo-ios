import XCTest
import SwiftUI
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuReader
@testable import KotatsuFeatures

@MainActor
final class Phase8_6UICompletionTests: XCTestCase {
	func testHistoryStoreRecentEntriesSoftDeleteAndClearAll() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "p86-hist-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let chaptersStore = GRDBChaptersStore(database: db)
		let historyStore = GRDBHistoryStore(database: db)

		let ch1 = MangaChapter(id: 501, title: "Awakening", number: 1, url: "/c/1", sourceName: "SHINIGAMI")
		let ch2 = MangaChapter(id: 502, title: "Battle", number: 12, url: "/c/12", sourceName: "SHINIGAMI")
		let m1 = Manga(id: 101, title: "Manga One", url: "/m/1", publicUrl: "https://example.invalid/m/1", chapters: [ch1], sourceName: "SHINIGAMI")
		let m2 = Manga(id: 102, title: "Manga Two", url: "/m/2", publicUrl: "https://example.invalid/m/2", chapters: [ch2], sourceName: "SHINIGAMI")

		try await mangaStore.upsertMangaWithTags(m1)
		try await mangaStore.upsertMangaWithTags(m2)
		try await chaptersStore.replaceDomainChapters(mangaId: m1.id, chapters: [ch1])
		try await chaptersStore.replaceDomainChapters(mangaId: m2.id, chapters: [ch2])

		try await historyStore.upsert(HistoryRecord(
			mangaId: m1.id, createdAt: 1000, updatedAt: 1000, chapterId: ch1.id, page: 3, scroll: 0, percent: 0.25, deletedAt: 0, chapters: 1
		))
		try await historyStore.upsert(HistoryRecord(
			mangaId: m2.id, createdAt: 2000, updatedAt: 5000, chapterId: ch2.id, page: 7, scroll: 0, percent: 0.5, deletedAt: 0, chapters: 1
		))

		let entries = try await historyStore.listRecentEntries(limit: 10)
		XCTAssertEqual(entries.map(\.mangaId), [102, 101])
		XCTAssertEqual(entries[0].chapterLabel, "Chapter 12")
		XCTAssertEqual(entries[1].chapterLabel, "Chapter 1")

		try await historyStore.softDelete(mangaId: m2.id)
		let afterDelete = try await historyStore.listRecentEntries(limit: 10)
		XCTAssertEqual(afterDelete.map(\.mangaId), [101])

		try await historyStore.clearAll()
		let afterClear = try await historyStore.listRecentEntries(limit: 10)
		XCTAssertTrue(afterClear.isEmpty)
	}

	func testThemeSwitchingAndSettingsPersistence() {
		let suiteName = "p86.theme.\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suiteName)!
		let settings = AppSettings(userDefaults: defaults)
		let appState = AppState(settings: settings)

		appState.setThemeMode(.system)
		XCTAssertNil(appState.preferredColorScheme)
		appState.setThemeMode(.dark)
		XCTAssertEqual(appState.preferredColorScheme, .dark)
		XCTAssertEqual(settings.themeMode, .dark)

		appState.setThemeMode(.light)
		XCTAssertEqual(appState.preferredColorScheme, .light)

		let reloaded = AppSettings(userDefaults: UserDefaults(suiteName: suiteName)!)
		XCTAssertEqual(reloaded.themeMode, .light)
	}

	func testWidgetDeepLinkAndAppConfigurationFallback() {
		let target = DeepLinkParser.parse(URL(string: "kotatsu://manga/987654")!)
		XCTAssertEqual(target, .manga(id: 987654))

		let config = AppConfiguration()
		XCTAssertEqual(config.mangaDatabaseURL.lastPathComponent, "kotatsu.sqlite")
	}

	func testIncognitoIsolationDoesNotRecordHistory() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "p86-incog-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let historyStore = GRDBHistoryStore(database: db)
		let settings = AppSettings(userDefaults: UserDefaults(suiteName: "p86.incog.\(UUID().uuidString)")!)
		settings.isIncognitoModeEnabled = true

		let manga = Manga(id: 777, title: "Incognito Manga", url: "/m/777", publicUrl: "https://example.invalid/m/777", sourceName: "SHINIGAMI")
		let manager = ReadingProgressManager(historyStore: historyStore, mangaStore: mangaStore, settings: settings)
		await manager.scheduleSave(manga: manga, chapterId: 1, page: 4, totalPages: 10, chapterIndex: 0, totalChapters: 1)
		await manager.flush(manga: manga)

		let entries = try await historyStore.listRecentEntries(limit: 10)
		XCTAssertTrue(entries.isEmpty)
	}
}

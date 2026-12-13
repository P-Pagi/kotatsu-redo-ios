import XCTest
import GRDB
@testable import KotatsuCore
@testable import KotatsuDatabase

final class KotatsuDatabaseTests: XCTestCase {
	func testMangaDatabaseInitializesAllTablesAndDefaultCategory() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "test-manga-\(UUID().uuidString)"))

		let tableNames = try db.read { db in
			try String.fetchAll(
				db,
				sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'"
			)
		}

		let expectedTables: Set<String> = [
			"manga", "tags", "manga_tags", "chapters", "preferences",
			"sources", "source_presets", "favourite_categories", "favourites",
			"bookmarks", "history", "tracks", "track_logs", "stats",
			"suggestions", "scrobblings", "local_index", "text_highlights", "text_book_settings"
		]
		XCTAssertTrue(expectedTables.isSubset(of: Set(tableNames)))

		let favStore = GRDBFavouritesStore(database: db)
		let categories = try await favStore.getCategories(includeHidden: true)
		XCTAssertEqual(categories.count, 1)
		XCTAssertEqual(categories.first?.title, "Read later")
	}

	func testCommunityDatabaseInitializesAllTables() throws {
		let db = try CommunityDatabase(storageMode: .inMemory(name: "test-community-\(UUID().uuidString)"))

		let tableNames = try db.read { db in
			try String.fetchAll(
				db,
				sql: "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'grdb_%'"
			)
		}

		let expected: Set<String> = ["source_stats", "source_score", "work_ref", "user_rating"]
		XCTAssertTrue(expected.isSubset(of: Set(tableNames)))
	}

	func testCommunityDatabaseUsesNonDestructiveMigrationsAndPersistsUserRatings() throws {
		let tempURL = FileManager.default.temporaryDirectory
			.appendingPathComponent("community-persist-\(UUID().uuidString).sqlite")
		defer { try? FileManager.default.removeItem(at: tempURL) }

		let db1 = try CommunityDatabase(storageMode: .file(tempURL))
		try db1.write { db in
			let rating = UserRatingRecord(workId: "work-101", value: 9, updatedAt: 123456)
			try rating.insert(db)
		}

		// Re-opening the same file must preserve user_rating rows and never erase on schema check
		let db2 = try CommunityDatabase(storageMode: .file(tempURL))
		let fetched = try db2.read { db in
			try UserRatingRecord.fetchOne(db, key: "work-101")
		}
		XCTAssertEqual(fetched?.value, 9)
	}

	func testRepositoriesCrudSoftDeleteAndCascade() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "test-crud-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let favStore = GRDBFavouritesStore(database: db)
		let historyStore = GRDBHistoryStore(database: db)

		let manga = MangaRecord(
			mangaId: 42,
			title: "Test Series",
			url: "/series/42",
			publicUrl: "https://example.com/42",
			coverUrl: "https://example.com/42.jpg",
			source: "TEST"
		)
		try await mangaStore.upsert(manga)

		let category = try await favStore.createCategory(
			title: "Reading",
			order: .newest,
			track: true,
			showInLib: true
		)
		let categoryId = try XCTUnwrap(category.categoryId)
		try await favStore.addToCategory(mangaId: 42, categoryId: categoryId)

		let history = HistoryRecord(
			mangaId: 42,
			createdAt: 1000,
			updatedAt: 2000,
			chapterId: 10,
			page: 3,
			scroll: 0,
			percent: 0.25,
			chapters: 12
		)
		try await historyStore.upsert(history)
		let fetchedHistory = try await historyStore.find(mangaId: 42)
		XCTAssertEqual(fetchedHistory?.page, 3)

		try await historyStore.softDelete(mangaId: 42)
		let hiddenHistory = try await historyStore.find(mangaId: 42)
		XCTAssertNil(hiddenHistory)

		try await historyStore.restore(mangaId: 42)
		let restoredHistory = try await historyStore.find(mangaId: 42)
		XCTAssertEqual(restoredHistory?.chapterId, 10)

		// Deleting manga cascades to history & favourites
		try await mangaStore.delete(mangaId: 42)
		let afterDelete = try await historyStore.find(mangaId: 42)
		XCTAssertNil(afterDelete)
	}

	func testMangaQueryBuilderGeneratesPinnedOrderingAndFilters() {
		var builder = MangaQueryBuilder(tableName: "favourites JOIN manga ON favourites.manga_id = manga.manga_id")
		builder.whereRaw("favourites.deleted_at = 0")
		builder.applyFilters([.downloaded, .completed])
		builder.orderByFavourites(.alphabetic)
		builder.limit(16, offset: 0)

		let query = builder.buildSelect(columns: "manga.*")
		XCTAssertTrue(query.sql.contains("ORDER BY favourites.pinned DESC, manga.title COLLATE NOCASE ASC"))
		XCTAssertTrue(query.sql.contains("LIMIT 16"))
	}
}

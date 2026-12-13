import XCTest
import UIKit
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuNetwork
@testable import KotatsuParsers
@testable import KotatsuStorage
@testable import KotatsuReader
@testable import KotatsuFeatures

final class Phase5LibraryOfflineTests: XCTestCase {
	private struct OfflineFixtureParser: MangaParserProtocol {
		let source = AnyMangaSource(name: "OFF_FIX", title: "Offline Fixture")
		let domains = ["offline.fixture"]
		let sortOrders: Set<KotatsuCore.SortOrder> = [.popularity]
		let filterCapabilities = MangaListFilterCapabilities()
		let pages: [MangaPage]

		func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga] { [] }
		func getDetails(manga: Manga) async throws -> Manga { manga }
		func getPages(chapter: MangaChapter) async throws -> [MangaPage] { pages }
	}

	func testLibraryCategoriesDeletePreservesMangaAndHistory() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "p5-lib-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let favStore = GRDBFavouritesStore(database: db)
		let historyStore = GRDBHistoryStore(database: db)

		let manga = Manga(id: 11, title: "Lib Title", url: "/11", publicUrl: "https://ex/11", sourceName: "OFF_FIX")
		try await mangaStore.upsertMangaWithTags(manga)
		try await historyStore.upsert(
			HistoryRecord(mangaId: 11, createdAt: 1, updatedAt: 2, chapterId: 1, page: 2, scroll: 0, percent: 0.5, chapters: 2)
		)

		let catA = try await favStore.createCategory(title: "Action", order: .newest, track: true, showInLib: true)
		let catB = try await favStore.createCategory(title: "Sci-Fi", order: .alphabetic, track: true, showInLib: true)
		let idA = try XCTUnwrap(catA.categoryId)
		let idB = try XCTUnwrap(catB.categoryId)

		try await favStore.setCategories(mangaId: 11, categoryIds: [idA, idB])
		let entriesAll = try await favStore.fetchLibraryEntries(categoryId: nil)
		XCTAssertEqual(entriesAll.count, 1)
		XCTAssertEqual(entriesAll.first?.categoryIds, [idA, idB])

		try await favStore.renameCategory(categoryId: idA, title: "Action Renamed")
		try await favStore.deleteCategory(categoryId: idB)

		// Manga and history must remain intact after category deletion
		let stillManga = try await mangaStore.findDomain(mangaId: 11)
		let stillHistory = try await historyStore.find(mangaId: 11)
		XCTAssertNotNil(stillManga)
		XCTAssertEqual(stillHistory?.page, 2)
	}

	func testDownloadPipelineOfflineReaderAndStorageCleanup() async throws {
		let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("p5-storage-\(UUID().uuidString)")
		defer { try? FileManager.default.removeItem(at: tempRoot) }

		let storageManager = OfflineStorageManager(
			offlineRootURL: tempRoot.appendingPathComponent("OfflineManga", isDirectory: true),
			tempRootURL: tempRoot.appendingPathComponent("DownloadTemp", isDirectory: true)
		)

		let db = try MangaDatabase(storageMode: .inMemory(name: "p5-dl-\(UUID().uuidString)"))
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "p5-dl-c-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let downloadStore = GRDBDownloadStore(database: db)

		let ch1 = MangaChapter(id: 201, title: "Ch 1", number: 1, url: "/c1", sourceName: "OFF_FIX")
		let manga = Manga(
			id: 200,
			title: "Offline Test",
			url: "/m/200",
			publicUrl: "https://offline.fixture/m/200",
			chapters: [ch1],
			sourceName: "OFF_FIX"
		)

		let pages = [
			MangaPage(id: 1, url: "https://offline.fixture/1.png", sourceName: "OFF_FIX"),
			MangaPage(id: 2, url: "https://offline.fixture/2.png", sourceName: "OFF_FIX"),
		]
		let registry = ParserRegistryActor()
		await registry.register(OfflineFixtureParser(pages: pages))

		let pngData = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).pngData { _ in }
		let stubHTTP = StubHTTPClient { req in
			HTTPResponse(statusCode: 200, finalURL: req.url, headers: ["Content-Type": "image/png"], data: pngData)
		}
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: stubHTTP,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)

		let downloadManager = DownloadManagerActor(
			downloadStore: downloadStore,
			mangaStore: mangaStore,
			storageManager: storageManager,
			repositoryFactory: factory,
			httpClient: stubHTTP
		)

		try await downloadManager.enqueue(manga: manga, chapters: [ch1])

		// Wait briefly for actor pipeline to complete
		for _ in 0..<30 {
			if let rec = try await downloadStore.find(mangaId: 200, chapterId: 201),
			   rec.downloadStatus == .completed {
				break
			}
			try await Task.sleep(nanoseconds: 50_000_000)
		}

		let completed = try await downloadStore.find(mangaId: 200, chapterId: 201)
		XCTAssertEqual(completed?.downloadStatus, .completed)
		XCTAssertEqual(completed?.downloadedPages, 2)
		XCTAssertGreaterThan(completed?.byteSize ?? 0, 0)

		// Offline Reader must resolve file:// URLs without hitting network
		let offlineOnlyHTTP = StubHTTPClient { _ in
			throw AppError.network(underlying: "Offline", statusCode: nil)
		}
		let offlineFactory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: offlineOnlyHTTP,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let readerRepo = ReaderPageRepository(repositoryFactory: offlineFactory, offlineStore: storageManager)
		let resolvedPages = try await readerRepo.fetchPages(for: ch1, mangaId: 200)
		XCTAssertEqual(resolvedPages.count, 2)
		XCTAssertTrue(resolvedPages[0].resolvedURL?.isFileURL == true)

		// Active reader lock must prevent deletion while reading
		await storageManager.beginReading(chapterId: 201)
		do {
			try await downloadManager.deleteChapter(mangaId: 200, chapterId: 201)
			XCTFail("Expected in-use deletion error")
		} catch let error as AppError {
			if case .storage = error { } else { XCTFail("Unexpected error: \(error)") }
		}
		await storageManager.endReading(chapterId: 201)

		// Clearing image cache must NOT delete offline downloads
		let imageLoader = ImageLoaderActor(
			httpClient: stubHTTP,
			diskCacheDirectory: tempRoot.appendingPathComponent("ImageCache", isDirectory: true)
		)
		await imageLoader.clearDiskCache()
		let stillValid = await storageManager.isChapterCompleteAndValid(mangaId: 200, chapterId: 201)
		XCTAssertTrue(stillValid)

		// Now chapter deletion succeeds
		try await downloadManager.deleteChapter(mangaId: 200, chapterId: 201)
		let deletedRecord = try await downloadStore.find(mangaId: 200, chapterId: 201)
		XCTAssertNil(deletedRecord)
	}

	func testStartupReconciliationAndMimeValidation() async throws {
		let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("p5-rec-\(UUID().uuidString)")
		defer { try? FileManager.default.removeItem(at: tempRoot) }

		let storageManager = OfflineStorageManager(
			offlineRootURL: tempRoot.appendingPathComponent("OfflineManga", isDirectory: true),
			tempRootURL: tempRoot.appendingPathComponent("DownloadTemp", isDirectory: true)
		)
		let db = try MangaDatabase(storageMode: .inMemory(name: "p5-rec-\(UUID().uuidString)"))
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "p5-rec-c-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let downloadStore = GRDBDownloadStore(database: db)
		let localIndexStore = GRDBLocalIndexStore(database: db)

		let manga = Manga(id: 300, title: "Rec", url: "/300", publicUrl: "https://ex/300", sourceName: "OFF_FIX")
		try await mangaStore.upsertMangaWithTags(manga)

		// Simulate interrupted download & missing completed files
		try await downloadStore.upsert(
			DownloadChapterRecord(mangaId: 300, chapterId: 301, chapterName: "Ch 1", sourceName: "OFF_FIX", status: DownloadStatus.downloading.rawValue)
		)
		try await downloadStore.upsert(
			DownloadChapterRecord(mangaId: 300, chapterId: 302, chapterName: "Ch 2", sourceName: "OFF_FIX", status: DownloadStatus.completed.rawValue)
		)

		let registry = ParserRegistryActor()
		let stubHTTP = StubHTTPClient()
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: stubHTTP,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let manager = DownloadManagerActor(
			downloadStore: downloadStore,
			mangaStore: mangaStore,
			localIndexStore: localIndexStore,
			storageManager: storageManager,
			repositoryFactory: factory,
			httpClient: stubHTTP
		)

		await manager.reconcileOnStartup()

		let ch1 = try await downloadStore.find(mangaId: 300, chapterId: 301)
		let ch2 = try await downloadStore.find(mangaId: 300, chapterId: 302)
		XCTAssertEqual(ch1?.downloadStatus, .paused)
		XCTAssertEqual(ch2?.downloadStatus, .failed)

		XCTAssertFalse(OfflineStorageManager.validateImageContentType(["Content-Type": "text/html; charset=utf-8"]))
		XCTAssertTrue(OfflineStorageManager.validateImageContentType(["Content-Type": "image/webp"]))
	}
}

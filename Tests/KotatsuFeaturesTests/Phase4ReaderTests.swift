import XCTest
import UIKit
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuNetwork
@testable import KotatsuParsers
@testable import KotatsuReader

final class Phase4ReaderTests: XCTestCase {
	private struct ReaderFixtureParser: MangaParserProtocol {
		let source = AnyMangaSource(name: "READER_FIX", title: "Reader Fixture")
		let domains = ["reader.fixture"]
		let sortOrders: Set<KotatsuCore.SortOrder> = [.popularity]
		let filterCapabilities = MangaListFilterCapabilities()
		let pages: [MangaPage]

		func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga] { [] }
		func getDetails(manga: Manga) async throws -> Manga { manga }
		func getPages(chapter: MangaChapter) async throws -> [MangaPage] { pages }
	}

	func testPageURLValidationAndEmptyChapterHandling() async throws {
		XCTAssertNotNil(ReaderPageRepository.validatedHTTPURL(from: "https://cdn.example/1.jpg"))
		XCTAssertNil(ReaderPageRepository.validatedHTTPURL(from: "javascript:alert(1)"))
		XCTAssertNil(ReaderPageRepository.validatedHTTPURL(from: ""))

		let registry = ParserRegistryActor()
		await registry.register(ReaderFixtureParser(pages: []))
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "p4-empty-\(UUID().uuidString)"))
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: StubHTTPClient(),
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let pageRepo = ReaderPageRepository(repositoryFactory: factory)
		let ch = MangaChapter(id: 1, title: "Ch 1", number: 1, url: "/1", sourceName: "READER_FIX")

		do {
			_ = try await pageRepo.fetchPages(for: ch)
			XCTFail("Expected empty chapter error")
		} catch let error as AppError {
			if case .parser = error { } else { XCTFail("Unexpected error: \(error)") }
		}
	}

	func testSpreadBuilderSingleDoubleCoverAndRTL() {
		let pages = (0..<5).map { idx in
			ReaderPageItem(
				chapterId: 10,
				index: idx,
				page: MangaPage(id: Int64(idx + 1), url: "https://ex/\(idx).jpg", sourceName: "S"),
				resolvedURL: URL(string: "https://ex/\(idx).jpg")
			)
		}

		let single = ReaderSpreadBuilder.buildSpreads(from: pages, isDoublePage: false, isRTL: false)
		XCTAssertEqual(single.count, 5)

		// Double page: [0] solo cover, [1,2], [3,4]
		let doubleLTR = ReaderSpreadBuilder.buildSpreads(from: pages, isDoublePage: true, isRTL: false)
		XCTAssertEqual(doubleLTR.count, 3)
		XCTAssertEqual(doubleLTR[0].pages.map(\.index), [0])
		XCTAssertEqual(doubleLTR[1].pages.map(\.index), [1, 2])
		XCTAssertEqual(doubleLTR[2].pages.map(\.index), [3, 4])

		// RTL reverses pair order: [2, 1]
		let doubleRTL = ReaderSpreadBuilder.buildSpreads(from: pages, isDoublePage: true, isRTL: true)
		XCTAssertEqual(doubleRTL[1].pages.map(\.index), [2, 1])

		// Wide page (aspectRatio > 1.05) stays solo
		let wideLTR = ReaderSpreadBuilder.buildSpreads(
			from: pages,
			isDoublePage: true,
			isRTL: false,
			knownAspectRatios: [2: 1.5]
		)
		XCTAssertEqual(wideLTR[1].pages.map(\.index), [1])
		XCTAssertEqual(wideLTR[2].pages.map(\.index), [2, 3])
	}

	func testReaderModeAutoDetectAndPerMangaOverride() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "p4-prefs-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		try await mangaStore.upsertMangaWithTags(
			Manga(id: 1, title: "Seed Manga", url: "/m/1", publicUrl: "https://example.com/m/1", sourceName: "TEST")
		)
		let prefsStore = GRDBMangaPrefsStore(database: db)
		let settings = AppSettings(userDefaults: UserDefaults(suiteName: "p4.prefs.\(UUID().uuidString)")!)

		// Tall webtoon image (100x300) -> .webtoon
		let renderer = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 300))
		let tallImage = renderer.image { _ in }
		let autoDetected = await DetectReaderModeUseCase.resolveMode(
			mangaId: 1,
			prefsStore: prefsStore,
			settings: settings,
			samplePageImage: tallImage
		)
		XCTAssertEqual(autoDetected, .webtoon)

		// Explicit per-manga override takes precedence
		try await prefsStore.setReaderMode(mangaId: 1, mode: ReaderMode.reversed.rawValue)
		let overridden = await DetectReaderModeUseCase.resolveMode(
			mangaId: 1,
			prefsStore: prefsStore,
			settings: settings,
			samplePageImage: tallImage
		)
		XCTAssertEqual(overridden, .reversed)
	}

	@MainActor
	func testReaderViewModelRestoresProgressNavigatesChaptersAndPersistsHistory() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "p4-vm-\(UUID().uuidString)"))
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "p4-vm-c-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let chaptersStore = GRDBChaptersStore(database: db)
		let historyStore = GRDBHistoryStore(database: db)
		let prefsStore = GRDBMangaPrefsStore(database: db)
		let settings = AppSettings(userDefaults: UserDefaults(suiteName: "p4.vm.\(UUID().uuidString)")!)

		let ch1 = MangaChapter(id: 101, title: "Ch 1", number: 1, url: "/c1", sourceName: "READER_FIX")
		let ch2 = MangaChapter(id: 102, title: "Ch 2", number: 2, url: "/c2", sourceName: "READER_FIX")
		let manga = Manga(
			id: 500,
			title: "Reader Test",
			url: "/m/500",
			publicUrl: "https://reader.fixture/m/500",
			chapters: [ch1, ch2],
			sourceName: "READER_FIX"
		)
		try await mangaStore.upsertMangaWithTags(manga)
		try await chaptersStore.replaceDomainChapters(mangaId: 500, chapters: [ch1, ch2])
		try await historyStore.upsert(
			HistoryRecord(mangaId: 500, createdAt: 10, updatedAt: 20, chapterId: 101, page: 1, scroll: 0, percent: 0.25, chapters: 2)
		)

		let pages = [
			MangaPage(id: 1, url: "https://reader.fixture/p1.png", sourceName: "READER_FIX"),
			MangaPage(id: 2, url: "https://reader.fixture/p2.png", sourceName: "READER_FIX"),
			MangaPage(id: 3, url: "https://reader.fixture/p3.png", sourceName: "READER_FIX"),
		]
		let registry = ParserRegistryActor()
		await registry.register(ReaderFixtureParser(pages: pages))

		let pngData = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).pngData { _ in }
		let stubHTTP = StubHTTPClient { req in
			HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: pngData)
		}
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: stubHTTP,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let pageRepo = ReaderPageRepository(repositoryFactory: factory)
		let imageLoader = ImageLoaderActor(httpClient: stubHTTP)
		let preloader = PagePreloader(pageRepository: pageRepo, imageLoader: imageLoader)

		let vm = ReaderViewModel(
			mangaId: 500,
			mangaStore: mangaStore,
			chaptersStore: chaptersStore,
			historyStore: historyStore,
			mangaPrefsStore: prefsStore,
			repositoryFactory: factory,
			pageRepository: pageRepo,
			preloader: preloader,
			appSettings: settings
		)

		await vm.start()
		XCTAssertEqual(vm.currentChapter?.id, 101)
		XCTAssertEqual(vm.currentPageIndex, 1) // Restored from history
		XCTAssertEqual(vm.pages.count, 3)

		vm.nextPage()
		XCTAssertEqual(vm.currentPageIndex, 2)

		// Next page at end of ch1 advances to ch2
		vm.nextPage()
		try await Task.sleep(nanoseconds: 100_000_000)
		XCTAssertEqual(vm.currentChapter?.id, 102)
		XCTAssertEqual(vm.currentPageIndex, 0)

		await vm.closeReader()
		let savedHistory = try await historyStore.find(mangaId: 500)
		XCTAssertEqual(savedHistory?.chapterId, 102)
	}
}

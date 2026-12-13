import XCTest
import UIKit
import ZIPFoundation
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuNetwork
@testable import KotatsuParsers
@testable import KotatsuStorage
@testable import KotatsuReader
@testable import KotatsuIntegrations
@testable import KotatsuFeatures

@MainActor
final class Phase8_1E2EValidationTests: XCTestCase {
	private struct E2EFixtureParser: MangaParserProtocol {
		let source = AnyMangaSource(name: "E2E_SRC", title: "E2E Fixture Source")
		let domains = ["e2e.fixture"]
		let sortOrders: Set<KotatsuCore.SortOrder> = [.popularity, .updated]
		let filterCapabilities = MangaListFilterCapabilities(isSearchSupported: true)
		let catalog: [Manga]
		let pagesByChapterId: [Int64: [MangaPage]]

		func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga] {
			guard offset == 0 else { return [] }
			if let q = filter?.query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
				return catalog.filter { $0.title.localizedCaseInsensitiveContains(q) }
			}
			return catalog
		}

		func getDetails(manga: Manga) async throws -> Manga {
			catalog.first(where: { $0.id == manga.id }) ?? manga
		}

		func getPages(chapter: MangaChapter) async throws -> [MangaPage] {
			pagesByChapterId[chapter.id] ?? []
		}
	}

	func testE2EDiscoverySearchDetailsFavouriteAndLibraryFlow() async throws {
		let suite = "test.e2e.disc.\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }

		let container = try AppContainer(userDefaults: defaults, inMemoryDatabase: true)
		let ch1 = MangaChapter(id: 5001, title: "Episode 1", number: 1, url: "/e2e/ep1", sourceName: "E2E_SRC")
		let ch2 = MangaChapter(id: 5002, title: "Episode 2", number: 2, url: "/e2e/ep2", sourceName: "E2E_SRC")
		let fixtureManga = Manga(
			id: 5000,
			title: "Chronicles of Swift",
			url: "/e2e/chronicles",
			publicUrl: "https://e2e.fixture/chronicles",
			contentRating: .safe,
			state: .ongoing,
			authors: ["E2E Author"],
			chapters: [ch1, ch2],
			sourceName: "E2E_SRC"
		)

		let parser = E2EFixtureParser(
			catalog: [fixtureManga],
			pagesByChapterId: [
				5001: [MangaPage(id: 1, url: "https://e2e.fixture/1.png", sourceName: "E2E_SRC")],
			]
		)
		await container.parserRegistry.register(parser)
		try await container.sourcesRepository.syncRegisteredSources()
		try await container.sourcesRepository.setEnabled("E2E_SRC", enabled: true)

		// 1. Discovery loads fixture manga
		let discoverVM = DiscoverViewModel(
			sourcesRepository: container.sourcesRepository,
			repositoryFactory: container.repositoryFactory,
			mangaStore: container.mangaStore
		)
		await discoverVM.loadSources()
		XCTAssertEqual(discoverVM.items.map(\.id), [5000])

		// 2. Search finds fixture manga
		let searchVM = SearchViewModel(
			initialQuery: "Chronicles",
			searchService: container.crossSourceSearchService,
			sourcesRepository: container.sourcesRepository,
			mangaStore: container.mangaStore
		)
		await searchVM.loadSources()
		try? await Task.sleep(nanoseconds: 150_000_000)
		let foundTitles = searchVM.sections.flatMap { section -> [String] in
			if case .loaded(let list) = section.state { return list.map(\.title) }
			return []
		}
		XCTAssertTrue(foundTitles.contains("Chronicles of Swift"))

		// 3. Manga Details loads chapters, toggles favourite & bookmark
		try await container.mangaStore.upsertMangaWithTags(fixtureManga)
		let detailsVM = MangaDetailsViewModel(
			mangaId: 5000,
			detailsService: container.mangaDetailsService,
			mangaStore: container.mangaStore,
			favouritesStore: container.favouritesStore,
			bookmarksStore: container.bookmarksStore
		)
		await detailsVM.load()
		try? await Task.sleep(nanoseconds: 150_000_000)
		XCTAssertEqual(detailsVM.displayedChapters.count, 2)

		await detailsVM.quickToggleFavourite()
		await detailsVM.toggleMangaBookmark()
		XCTAssertFalse(detailsVM.snapshot?.favouriteCategoryIds.isEmpty ?? true)
		XCTAssertTrue(detailsVM.snapshot?.isBookmarked ?? false)

		// 4. Library displays favourited manga and preserves Manga on removal
		let libraryVM = LibraryViewModel(
			favouritesStore: container.favouritesStore,
			detailsService: container.mangaDetailsService,
			settings: container.settings,
			epubImportService: container.epubImportService
		)
		await libraryVM.load()
		XCTAssertEqual(libraryVM.sortedEntries.map(\.id), [5000])

		await libraryVM.removeFromLibrary(mangaId: 5000)
		XCTAssertTrue(libraryVM.sortedEntries.isEmpty)
		let persistedManga = try await container.mangaStore.findDomain(mangaId: 5000)
		XCTAssertNotNil(persistedManga)
	}

	func testE2EReaderOpenNavigateSaveAndRestoreProgress() async throws {
		let suite = "test.e2e.reader.\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }

		let db = try MangaDatabase(storageMode: .inMemory(name: "e2e-reader-\(UUID().uuidString)"))
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "e2e-reader-c-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let chaptersStore = GRDBChaptersStore(database: db)
		let historyStore = GRDBHistoryStore(database: db)
		let mangaPrefsStore = GRDBMangaPrefsStore(database: db)
		let readerPrefsStore = GRDBReaderMangaPrefsStore(database: db)
		let settings = AppSettings(userDefaults: defaults)

		let ch1 = MangaChapter(id: 6001, title: "Ch 1", number: 1, url: "/r/1", sourceName: "E2E_SRC")
		let manga = Manga(id: 6000, title: "Reader E2E", url: "/r/m", publicUrl: "https://e2e.fixture/r", chapters: [ch1], sourceName: "E2E_SRC")
		try await mangaStore.upsertMangaWithTags(manga)
		try await chaptersStore.replaceDomainChapters(mangaId: 6000, chapters: [ch1])

		let pages = [
			MangaPage(id: 1, url: "https://e2e.fixture/p1.png", sourceName: "E2E_SRC"),
			MangaPage(id: 2, url: "https://e2e.fixture/p2.png", sourceName: "E2E_SRC"),
			MangaPage(id: 3, url: "https://e2e.fixture/p3.png", sourceName: "E2E_SRC"),
		]
		let registry = ParserRegistryActor()
		await registry.register(E2EFixtureParser(catalog: [manga], pagesByChapterId: [6001: pages]))
		let stubHTTP = StubHTTPClient { req in
			HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data())
		}
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: stubHTTP,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let pageRepo = ReaderPageRepository(repositoryFactory: factory)
		let preloader = PagePreloader(pageRepository: pageRepo, imageLoader: ImageLoaderActor(httpClient: stubHTTP))

		let vm1 = ReaderViewModel(
			mangaId: 6000,
			initialChapterId: 6001,
			initialPage: 0,
			mangaStore: mangaStore,
			chaptersStore: chaptersStore,
			historyStore: historyStore,
			mangaPrefsStore: mangaPrefsStore,
			repositoryFactory: factory,
			pageRepository: pageRepo,
			preloader: preloader,
			appSettings: settings,
			readerPrefsStore: readerPrefsStore
		)
		await vm1.start()
		XCTAssertEqual(vm1.pages.count, 3)

		vm1.onPageChanged(to: 2)
		try await Task.sleep(nanoseconds: 100_000_000)
		await vm1.closeReader()

		// Re-open with a fresh ReaderViewModel and verify saved page 2 is restored
		let vm2 = ReaderViewModel(
			mangaId: 6000,
			initialChapterId: nil,
			initialPage: nil,
			mangaStore: mangaStore,
			chaptersStore: chaptersStore,
			historyStore: historyStore,
			mangaPrefsStore: mangaPrefsStore,
			repositoryFactory: factory,
			pageRepository: pageRepo,
			preloader: preloader,
			appSettings: settings,
			readerPrefsStore: readerPrefsStore
		)
		await vm2.start()
		XCTAssertEqual(vm2.currentChapter?.id, 6001)
		XCTAssertEqual(vm2.currentPageIndex, 2)
	}

	func testE2EDownloadOfflineReadingAndDeletePreservesProgress() async throws {
		let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("e2e-dl-\(UUID().uuidString)")
		defer { try? FileManager.default.removeItem(at: tempRoot) }

		let storageManager = OfflineStorageManager(
			offlineRootURL: tempRoot.appendingPathComponent("OfflineManga", isDirectory: true),
			tempRootURL: tempRoot.appendingPathComponent("DownloadTemp", isDirectory: true)
		)
		let db = try MangaDatabase(storageMode: .inMemory(name: "e2e-dl-\(UUID().uuidString)"))
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "e2e-dl-c-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let chaptersStore = GRDBChaptersStore(database: db)
		let downloadStore = GRDBDownloadStore(database: db)
		let historyStore = GRDBHistoryStore(database: db)

		let ch1 = MangaChapter(id: 7001, title: "Ch 1", number: 1, url: "/dl/1", sourceName: "E2E_SRC")
		let manga = Manga(id: 7000, title: "Offline E2E", url: "/dl/m", publicUrl: "https://e2e.fixture/dl", chapters: [ch1], sourceName: "E2E_SRC")
		let pages = [MangaPage(id: 1, url: "https://e2e.fixture/dl1.png", sourceName: "E2E_SRC")]

		let registry = ParserRegistryActor()
		await registry.register(E2EFixtureParser(catalog: [manga], pagesByChapterId: [7001: pages]))
		let pngData = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).pngData { _ in }
		let onlineHTTP = StubHTTPClient { req in
			HTTPResponse(statusCode: 200, finalURL: req.url, headers: ["Content-Type": "image/png"], data: pngData)
		}
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: onlineHTTP,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let dlManager = DownloadManagerActor(
			downloadStore: downloadStore,
			mangaStore: mangaStore,
			storageManager: storageManager,
			repositoryFactory: factory,
			httpClient: onlineHTTP
		)

		try await dlManager.enqueue(manga: manga, chapters: [ch1])
		for _ in 0..<30 {
			if let rec = try await downloadStore.find(mangaId: 7000, chapterId: 7001), rec.downloadStatus == .completed {
				break
			}
			try await Task.sleep(nanoseconds: 50_000_000)
		}
		let completed = try await downloadStore.find(mangaId: 7000, chapterId: 7001)
		XCTAssertEqual(completed?.downloadStatus, .completed)

		// Save reading history
		try await historyStore.upsert(
			HistoryRecord(mangaId: 7000, createdAt: 100, updatedAt: 200, chapterId: 7001, page: 0, scroll: 0.5, percent: 0.5, chapters: 1)
		)

		// Offline reading succeeds even when network throws
		let failingHTTP = StubHTTPClient { _ in throw AppError.network(underlying: "Offline", statusCode: nil) }
		let offlineFactory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: failingHTTP,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let offlinePageRepo = ReaderPageRepository(repositoryFactory: offlineFactory, offlineStore: storageManager)
		let offlinePages = try await offlinePageRepo.fetchPages(for: ch1, mangaId: manga.id)
		XCTAssertEqual(offlinePages.count, 1)
		XCTAssertTrue(offlinePages[0].resolvedURL?.isFileURL ?? false)

		// Deleting download via DownloadManagerViewModel preserves Manga and History
		let dlVM = DownloadManagerViewModel(downloadManager: dlManager, mangaStore: mangaStore, chaptersStore: chaptersStore)
		if let completed {
			await dlVM.delete(completed)
		}
		let deletedRec = try await downloadStore.find(mangaId: 7000, chapterId: 7001)
		XCTAssertNil(deletedRec)
		let preservedManga = try await mangaStore.findDomain(mangaId: 7000)
		let preservedHistory = try await historyStore.find(mangaId: 7000)
		XCTAssertNotNil(preservedManga)
		XCTAssertEqual(preservedHistory?.chapterId, 7001)
	}

	func testE2EEPUBMultiChapterTOCNavigationProgressRestoreAndInvalidRejection() async throws {
		let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("e2e-epub-\(UUID().uuidString)")
		try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: tempRoot) }

		let epubURL = tempRoot.appendingPathComponent("multi.epub")
		let archive = try XCTUnwrap(Archive(url: epubURL, accessMode: .create))
		func addEntry(_ path: String, _ text: String) throws {
			let data = Data(text.utf8)
			try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count), provider: { pos, size in
				data.subdata(in: Int(pos)..<Int(pos) + size)
			})
		}
		try addEntry("mimetype", "application/epub+zip")
		try addEntry("META-INF/container.xml", """
		<?xml version="1.0"?><container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
		""")
		try addEntry("OEBPS/content.opf", """
		<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>E2E Novel</dc:title><dc:creator>Novel Author</dc:creator></metadata><manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/><item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/><item id="c2" href="c2.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="c1"/><itemref idref="c2"/></spine></package>
		""")
		try addEntry("OEBPS/nav.xhtml", """
		<?xml version="1.0"?><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol><li><a href="c1.xhtml">Part One</a></li><li><a href="c2.xhtml">Part Two</a></li></ol></nav></body></html>
		""")
		try addEntry("OEBPS/c1.xhtml", "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>Part One</h1><p>Opening scene.</p></body></html>")
		try addEntry("OEBPS/c2.xhtml", "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1>Part Two</h1><p>Second chapter content.</p></body></html>")

		let suite = "test.e2e.epub.\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suite)!
		defer { defaults.removePersistentDomain(forName: suite) }

		let container = try AppContainer(userDefaults: defaults, inMemoryDatabase: true)
		let imported = try await container.epubImportService.importEPUB(from: epubURL)
		defer { Task { try? await container.epubImportService.deleteImportedEPUB(mangaId: imported.id) } }

		let vm1 = NovelReaderViewModel(
			mangaId: imported.id,
			mangaStore: container.mangaStore,
			historyStore: container.historyStore,
			readerPrefsStore: container.readerMangaPrefsStore,
			appSettings: container.settings
		)
		await vm1.start()
		XCTAssertEqual(vm1.toc.count, 2)
		await vm1.navigateToTOCEntry(vm1.toc[1])
		XCTAssertEqual(vm1.currentChapterIndex, 1)

		vm1.onScrollChanged(characterOffset: 15, totalCharacters: 40, scrollFraction: 0.375)
		await vm1.closeReader()

		let vm2 = NovelReaderViewModel(
			mangaId: imported.id,
			mangaStore: container.mangaStore,
			historyStore: container.historyStore,
			readerPrefsStore: container.readerMangaPrefsStore,
			appSettings: container.settings
		)
		await vm2.start()
		XCTAssertEqual(vm2.currentChapterIndex, 1)
		XCTAssertEqual(vm2.pendingRestoreCharacterOffset, 15)

		// Invalid EPUB must be rejected cleanly
		let invalidURL = tempRoot.appendingPathComponent("invalid.epub")
		try Data("not-a-zip".utf8).write(to: invalidURL)
		do {
			_ = try await container.epubImportService.importEPUB(from: invalidURL)
			XCTFail("Expected invalid EPUB to throw")
		} catch {
			// Expected EPUBError
		}
	}

	func testE2EBackupExportAndIsolatedRestoreIntegrity() async throws {
		let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("e2e-bak-\(UUID().uuidString)")
		try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: tempRoot) }

		let suiteA = "test.e2e.bakA.\(UUID().uuidString)"
		let defaultsA = UserDefaults(suiteName: suiteA)!
		defer { defaultsA.removePersistentDomain(forName: suiteA) }
		let containerA = try AppContainer(userDefaults: defaultsA, inMemoryDatabase: true)

		let ch = MangaChapter(id: 9001, title: "Ch 1", number: 1, url: "/b/1", sourceName: "E2E_SRC")
		let manga = Manga(id: 9000, title: "Backup E2E", url: "/b/m", publicUrl: "https://e2e.fixture/b", chapters: [ch], sourceName: "E2E_SRC")
		try await containerA.mangaStore.upsertMangaWithTags(manga)
		try await containerA.chaptersStore.replaceDomainChapters(mangaId: 9000, chapters: [ch])
		try await containerA.favouritesStore.setCategories(mangaId: 9000, categoryIds: [1])
		try await containerA.historyStore.upsert(
			HistoryRecord(mangaId: 9000, createdAt: 10, updatedAt: 20, chapterId: 9001, page: 3, scroll: 0, percent: 0.75, chapters: 1)
		)

		let suiteB = "test.e2e.bakB.\(UUID().uuidString)"
		let defaultsB = UserDefaults(suiteName: suiteB)!
		defer { defaultsB.removePersistentDomain(forName: suiteB) }
		let containerB = try AppContainer(userDefaults: defaultsB, inMemoryDatabase: true)

		let backupServiceA = try XCTUnwrap(containerA.backupService as? KotatsuBackupService)
		let backupServiceB = try XCTUnwrap(containerB.backupService as? KotatsuBackupService)

		let backupURL = tempRoot.appendingPathComponent("e2e.bk.zip")
		try await backupServiceA.exportBackup(to: backupURL)

		_ = try await backupServiceB.restoreBackup(from: backupURL)
		let restoredManga = try await containerB.mangaStore.findDomain(mangaId: 9000)
		let restoredHistory = try await containerB.historyStore.find(mangaId: 9000)
		let restoredLib = try await containerB.favouritesStore.fetchLibraryEntries(categoryId: nil)
		XCTAssertEqual(restoredManga?.title, "Backup E2E")
		XCTAssertEqual(restoredHistory?.page, 3)
		XCTAssertEqual(restoredLib.map(\.id), [9000])

		// Corrupt backup must be rejected without modifying restored data
		let corruptURL = tempRoot.appendingPathComponent("corrupt.bk.zip")
		try Data("corrupt-archive".utf8).write(to: corruptURL)
		do {
			_ = try await backupServiceB.restoreBackup(from: corruptURL)
			XCTFail("Expected corrupt backup to throw")
		} catch {
			// Expected
		}
		let stillThere = try await containerB.mangaStore.findDomain(mangaId: 9000)
		XCTAssertEqual(stillThere?.title, "Backup E2E")
	}
}

import XCTest
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuNetwork
@testable import KotatsuParsers

final class Phase3DiscoveryDetailsTests: XCTestCase {
	private struct FixtureParser: MangaParserProtocol {
		let source: AnyMangaSource
		let domains: [String] = ["fixture.local"]
		let sortOrders: Set<KotatsuCore.SortOrder>
		let filterCapabilities: MangaListFilterCapabilities
		let pagesByOffset: [Int: [Manga]]
		let detailsResult: Result<Manga, Error>?

		init(
			source: AnyMangaSource,
			sortOrders: Set<KotatsuCore.SortOrder> = [.popularity, .updated],
			filterCapabilities: MangaListFilterCapabilities = MangaListFilterCapabilities(),
			pagesByOffset: [Int: [Manga]] = [:],
			detailsResult: Result<Manga, Error>? = nil
		) {
			self.source = source
			self.sortOrders = sortOrders
			self.filterCapabilities = filterCapabilities
			self.pagesByOffset = pagesByOffset
			self.detailsResult = detailsResult
		}

		func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga] {
			if let result = pagesByOffset[offset] {
				return result
			}
			return []
		}

		func getDetails(manga: Manga) async throws -> Manga {
			if let detailsResult {
				return try detailsResult.get()
			}
			return manga
		}

		func getPages(chapter: MangaChapter) async throws -> [MangaPage] { [] }
	}

	func testFilterSanitizationStripsUnsupportedCapabilities() {
		let tag1 = MangaTag(id: 1, title: "Action", key: "action", sourceName: "SRC")
		let tag2 = MangaTag(id: 2, title: "Drama", key: "drama", sourceName: "SRC")
		let excluded = MangaTag(id: 3, title: "Horror", key: "horror", sourceName: "SRC")

		var filter = MangaListFilter(
			query: "  test  ",
			tags: [tag1, tag2],
			tagsExclude: [excluded],
			year: 2024,
			author: "Author"
		)

		let restrictedCaps = MangaListFilterCapabilities(
			isSearchSupported: true,
			isSearchWithFiltersSupported: false,
			isMultipleTagsSupported: false,
			isTagsExclusionSupported: false,
			isAuthorSearchSupported: false,
			isYearSupported: false
		)
		let stateWithQuery = SourceFilterState(sortOrder: .newest, filter: filter, availableSortOrders: [.popularity], capabilities: restrictedCaps)
		let sanitizedWithQuery = stateWithQuery.sanitizedFilter()
		XCTAssertEqual(sanitizedWithQuery?.query, "test")
		XCTAssertTrue(sanitizedWithQuery?.tags.isEmpty == true)
		XCTAssertEqual(stateWithQuery.sanitizedSortOrder(), .popularity)

		filter.query = nil
		let stateWithoutQuery = SourceFilterState(filter: filter, capabilities: restrictedCaps)
		let sanitizedNoQuery = stateWithoutQuery.sanitizedFilter()
		XCTAssertEqual(sanitizedNoQuery?.tags.count, 1)
		XCTAssertTrue(sanitizedNoQuery?.tagsExclude.isEmpty == true)
		XCTAssertNil(sanitizedNoQuery?.author)
		XCTAssertEqual(sanitizedNoQuery?.year, 0)
	}

	func testDiscoveryPaginationDeduplicatesAndStopsWhenEmpty() async throws {
		let source = AnyMangaSource(name: "DISC_SRC", title: "Disc Source")
		let m1 = Manga(id: 1, title: "One", url: "/1", publicUrl: "https://fixture.local/1", sourceName: "DISC_SRC")
		let m2 = Manga(id: 2, title: "Two", url: "/2", publicUrl: "https://fixture.local/2", sourceName: "DISC_SRC")
		let parser = FixtureParser(
			source: source,
			pagesByOffset: [
				0: [m1, m2],
				2: [m2], // duplicate of m2 -> deduplicated -> stops
			]
		)

		let registry = ParserRegistryActor()
		await registry.register(parser)
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "disc-\(UUID().uuidString)"))
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: StubHTTPClient(),
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)

		let session = DiscoverySessionActor(repositoryFactory: factory)
		await session.configure(source: source, filterState: SourceFilterState())

		let page1 = try await session.loadNextPage(source: source)
		XCTAssertEqual(page1?.items.map(\.id), [1, 2])
		XCTAssertEqual(page1?.hasMore, true)

		let page2 = try await session.loadNextPage(source: source)
		XCTAssertEqual(page2?.items.isEmpty, true)
		XCTAssertEqual(page2?.hasMore, false)
	}

	func testCrossSourceSearchIsolatesSourceFailures() async throws {
		let okSource = AnyMangaSource(name: "OK_SRC", title: "OK Source")
		let badSource = AnyMangaSource(name: "BAD_SRC", title: "Bad Source")
		let m1 = Manga(id: 10, title: "Found", url: "/10", publicUrl: "https://fixture.local/10", sourceName: "OK_SRC")

		let okParser = FixtureParser(source: okSource, pagesByOffset: [0: [m1, m1]])
		let registry = ParserRegistryActor()
		await registry.register(okParser)
		// BAD_SRC is intentionally not registered -> throws AppError.unsupportedSource

		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "search-\(UUID().uuidString)"))
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: StubHTTPClient(),
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let service = CrossSourceSearchService(repositoryFactory: factory, maxParallelism: 2)

		var completed: [String: [Manga]] = [:]
		var failed: [String] = []
		for await event in service.search(query: "Found", sources: [okSource, badSource]) {
			switch event {
			case .started:
				break
			case .completed(let src, let results):
				completed[src.name] = results
			case .failed(let src, _):
				failed.append(src.name)
			}
		}

		XCTAssertEqual(completed["OK_SRC"]?.count, 1) // deduplicated
		XCTAssertEqual(failed, ["BAD_SRC"])
	}

	func testMangaDetailsServicePreservesHistoryAndHandlesNotFound() async throws {
		let source = AnyMangaSource(name: "DET_SRC", title: "Details Source")
		let ch1 = MangaChapter(id: 100, title: "Ch 1", number: 1, url: "/c1", sourceName: "DET_SRC")
		let ch2 = MangaChapter(id: 101, title: "Ch 2", number: 2, url: "/c2", sourceName: "DET_SRC")
		let seed = Manga(id: 50, title: "Seed", url: "/m/50", publicUrl: "https://fixture.local/m/50", sourceName: "DET_SRC")
		let remote = Manga(
			id: 50,
			title: "Seed Full",
			url: "/m/50",
			publicUrl: "https://fixture.local/m/50",
			description: "Full synopsis",
			chapters: [ch1, ch2],
			sourceName: "DET_SRC"
		)

		let db = try MangaDatabase(storageMode: .inMemory(name: "det-\(UUID().uuidString)"))
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "det-c-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let chaptersStore = GRDBChaptersStore(database: db)
		let favStore = GRDBFavouritesStore(database: db)
		let historyStore = GRDBHistoryStore(database: db)
		let bookmarksStore = GRDBBookmarksStore(database: db)

		try await mangaStore.upsertMangaWithTags(seed)
		try await historyStore.upsert(
			HistoryRecord(mangaId: 50, createdAt: 1, updatedAt: 2, chapterId: 100, page: 4, scroll: 0, percent: 0.5, chapters: 1)
		)

		let registry = ParserRegistryActor()
		await registry.register(FixtureParser(source: source, detailsResult: .success(remote)))
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: StubHTTPClient(),
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)

		let service = MangaDetailsService(
			repositoryFactory: factory,
			mangaStore: mangaStore,
			chaptersStore: chaptersStore,
			favouritesStore: favStore,
			historyStore: historyStore,
			bookmarksStore: bookmarksStore
		)

		var snapshots: [MangaDetailsSnapshot] = []
		for try await snap in service.loadDetails(seedManga: seed) {
			snapshots.append(snap)
		}

		XCTAssertEqual(snapshots.count, 2)
		XCTAssertFalse(snapshots[0].isLoaded)
		XCTAssertTrue(snapshots[1].isLoaded)
		XCTAssertEqual(snapshots[1].manga.chapters?.count, 2)
		// History read status must be preserved across chapter refresh
		XCTAssertEqual(snapshots[1].history?.chapterId, 100)
		let persistedChapters = try await chaptersStore.findAll(mangaId: 50)
		XCTAssertEqual(persistedChapters.count, 2)
	}

	func testChapterListManagerSortingBranchesAndReadState() {
		let ch1 = MangaChapter(id: 1, title: "Prologue", number: 0, volume: 0, url: "/1", branch: "EN", sourceName: "S")
		let ch2 = MangaChapter(id: 2, title: "Ch 1", number: 1, volume: 1, url: "/2", branch: "EN", sourceName: "S")
		let ch3 = MangaChapter(id: 3, title: "Ch 2", number: 2, volume: 1, url: "/3", branch: "EN", sourceName: "S")
		let chJP = MangaChapter(id: 4, title: "第1話", number: 1, volume: 1, url: "/4", branch: "JP", sourceName: "S")

		let history = MangaHistory(createdAt: 1, updatedAt: 2, chapterId: 2, page: 0, scroll: 0, percent: 0.5)
		let orderedDesc = ChapterListManager.organize(
			chapters: [ch3, ch1, ch2, chJP],
			selectedBranch: "EN",
			history: history,
			ascending: false
		)

		XCTAssertEqual(orderedDesc.map(\.id), [3, 2, 1])
		XCTAssertTrue(orderedDesc[1].isCurrent)
		XCTAssertTrue(orderedDesc[2].isRead)
		XCTAssertFalse(orderedDesc[0].isRead)
	}
}

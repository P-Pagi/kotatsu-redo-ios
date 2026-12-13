import XCTest
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuNetwork
@testable import KotatsuParsers
@testable import KotatsuReader

final class ShinigamiParserTests: XCTestCase {
	private struct MockPublicDNS: DNSResolving {
		func resolveAddresses(for hostname: String) async throws -> [ResolvedIPAddress] {
			[.ipv4(Data([104, 21, 10, 1]))]
		}
	}

	private func makeValidator() -> ParserURLSecurityValidator {
		ParserURLSecurityValidator(dnsResolver: MockPublicDNS())
	}

	func testShinigamiSearchPaginationFiltersAndHeaders() async throws {
		let listJSON = """
		{
			"data": [
				{
					"manga_id": "abc-123",
					"title": "Solo Leveling",
					"alternative_title": "Na Honjaman Level Up | Ore dake Level Up",
					"cover_image_url": "https://cdn.shinigami.gg/cover.jpg",
					"cover_portrait_url": "https://cdn.shinigami.gg/portrait.jpg",
					"status": 1,
					"description": "Hunter awakens.",
					"taxonomy": {
						"Author": [{ "name": "Chugong" }],
						"Genre": [{ "slug": "action", "name": "action" }]
					}
				}
			]
		}
		"""

		let stubHTTP = StubHTTPClient { req in
			XCTAssertEqual(req.headers["Referer"], "https://s1.shinigami.mx/")
			XCTAssertEqual(req.headers["Sec-Fetch-Dest"], "empty")
			let url = req.url.absoluteString
			XCTAssertTrue(url.contains("api.shinigami.io/v1/manga/list"))
			XCTAssertTrue(url.contains("offset=24"))
			XCTAssertTrue(url.contains("limit=24"))
			XCTAssertTrue(url.contains("sort=popularity"))
			XCTAssertTrue(url.contains("sort_order=desc"))
			XCTAssertTrue(url.contains("status=ongoing"))
			XCTAssertTrue(url.contains("format=manhwa"))
			XCTAssertTrue(url.contains("genre=action"))
			XCTAssertTrue(url.contains("q=solo"))
			return HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(listJSON.utf8))
		}

		let context = MangaLoaderContextImpl(httpClient: stubHTTP, securityValidator: makeValidator())
		let parser = ShinigamiParser(loaderContext: context)
		let filter = MangaListFilter(
			query: "solo",
			tags: [MangaTag(id: 1, title: "Action", key: "action", sourceName: "SHINIGAMI")],
			states: [.ongoing],
			types: [.manhwa]
		)

		let results = try await parser.getList(offset: 24, order: .popularity, filter: filter)
		XCTAssertEqual(results.count, 1)
		let m = results[0]
		XCTAssertEqual(m.title, "Solo Leveling")
		XCTAssertEqual(m.url, "/manga/detail/abc-123")
		XCTAssertEqual(m.publicUrl, "https://s1.shinigami.mx/series/abc-123")
		XCTAssertEqual(m.coverUrl, "https://cdn.shinigami.gg/cover.jpg")
		XCTAssertEqual(m.largeCoverUrl, "https://cdn.shinigami.gg/portrait.jpg")
		XCTAssertEqual(m.altTitles, ["Na Honjaman Level Up", "Ore dake Level Up"])
		XCTAssertEqual(m.authors, ["Chugong"])
		XCTAssertEqual(m.tags.map(\.key), ["action"])
		XCTAssertEqual(m.state, .ongoing)
		XCTAssertEqual(m.sourceName, "SHINIGAMI")
	}

	func testShinigamiDetailsCursorChaptersAndPagesWithCDNFallback() async throws {
		let detailsJSON = """
		{
			"data": {
				"manga_id": "abc-123",
				"title": "Solo Leveling",
				"status": 2,
				"description": "Completed series.",
				"cover_image_url": "https://cdn.shinigami.gg/cover.jpg"
			}
		}
		"""
		let chaptersPage1JSON = """
		{
			"data": [
				{
					"chapter_id": "ch-1",
					"chapter_title": "Prologue",
					"chapter_number": 1,
					"release_date": "2024-01-15T10:00:00Z"
				}
			],
			"meta": {
				"has_next": true,
				"next_cursor": "cursor-2"
			}
		}
		"""
		let chaptersPage2JSON = """
		{
			"data": [
				{
					"chapter_id": "ch-2",
					"chapter_title": "",
					"chapter_number": 2.5,
					"release_date": "2024-01-16T10:00:00Z"
				}
			],
			"meta": {
				"has_next": false,
				"next_cursor": null
			}
		}
		"""
		let pagesJSON = """
		{
			"data": {
				"base_url": "https://img.shinigami.gg/",
				"chapter": {
					"path": "/chapters/ch-1/",
					"data": ["01.webp", "02.webp"]
				}
			}
		}
		"""
		let pagesFallbackJSON = """
		{
			"data": {
				"chapter": {
					"path": "/chapters/ch-2/",
					"data": ["01.jpg"]
				}
			}
		}
		"""

		let stubHTTP = StubHTTPClient()
		await stubHTTP.enqueue { req in
			XCTAssertTrue(req.url.absoluteString.hasSuffix("/manga/detail/abc-123"))
			return HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(detailsJSON.utf8))
		}
		await stubHTTP.enqueue { req in
			XCTAssertTrue(req.url.absoluteString.contains("/chapter/abc-123/list"))
			XCTAssertFalse(req.url.absoluteString.contains("cursor="))
			return HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(chaptersPage1JSON.utf8))
		}
		await stubHTTP.enqueue { req in
			XCTAssertTrue(req.url.absoluteString.contains("cursor=cursor-2"))
			return HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(chaptersPage2JSON.utf8))
		}
		await stubHTTP.enqueue { req in
			XCTAssertTrue(req.url.absoluteString.hasSuffix("/chapter/detail/ch-1"))
			return HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(pagesJSON.utf8))
		}
		await stubHTTP.enqueue { req in
			XCTAssertTrue(req.url.absoluteString.hasSuffix("/chapter/detail/ch-2"))
			return HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(pagesFallbackJSON.utf8))
		}

		let context = MangaLoaderContextImpl(httpClient: stubHTTP, securityValidator: makeValidator())
		let parser = ShinigamiParser(loaderContext: context)
		let seed = Manga(id: 1, title: "Seed", url: "/manga/detail/abc-123", publicUrl: "https://s1.shinigami.mx/series/abc-123", sourceName: "SHINIGAMI")

		let detailed = try await parser.getDetails(manga: seed)
		XCTAssertEqual(detailed.state, .finished)
		XCTAssertEqual(detailed.chapters?.count, 2)
		XCTAssertEqual(detailed.chapters?[0].title, "Prologue")
		XCTAssertEqual(detailed.chapters?[0].url, "chapter/detail/ch-1")
		XCTAssertGreaterThan(detailed.chapters?[0].uploadDate ?? 0, 0)
		XCTAssertNil(detailed.chapters?[1].title)
		XCTAssertEqual(detailed.chapters?[1].number, 2.5)

		let pages1 = try await parser.getPages(chapter: detailed.chapters![0])
		XCTAssertEqual(pages1.map(\.url), [
			"https://img.shinigami.gg/chapters/ch-1/01.webp",
			"https://img.shinigami.gg/chapters/ch-1/02.webp",
		])

		let pages2 = try await parser.getPages(chapter: detailed.chapters![1])
		XCTAssertEqual(pages2.map(\.url), ["https://cdn.shinigami.gg/chapters/ch-2/01.jpg"])
	}

	func testShinigamiFilterOptionsMissingFieldsAndRepositoryReaderIntegration() async throws {
		let tagsJSON = """
		{
			"data": [
				{ "slug": "fantasy", "name": "fantasy" }
			]
		}
		"""
		let listJSON = """
		{
			"data": [
				{ "manga_id": "m-9", "title": "Integration Title" }
			]
		}
		"""
		let detailsJSON = """
		{
			"data": { "manga_id": "m-9", "title": "Integration Title" }
		}
		"""
		let chaptersJSON = """
		{
			"data": [{ "chapter_id": "c-9", "chapter_title": "Ch 1", "chapter_number": 1, "release_date": "2024-02-01T00:00:00Z" }],
			"meta": { "has_next": false }
		}
		"""
		let pagesJSON = """
		{
			"data": { "base_url_low": "https://low.shinigami.gg", "chapter": { "path": "/p/", "data": ["1.png"] } }
		}
		"""

		let stubHTTP = StubHTTPClient()
		await stubHTTP.enqueue { req in HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(tagsJSON.utf8)) }
		await stubHTTP.enqueue { req in HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(listJSON.utf8)) }
		await stubHTTP.enqueue { req in HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(detailsJSON.utf8)) }
		await stubHTTP.enqueue { req in HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(chaptersJSON.utf8)) }
		await stubHTTP.enqueue { req in HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(pagesJSON.utf8)) }
		await stubHTTP.enqueue { req in HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data("{\"bad\":true}".utf8)) }

		let context = MangaLoaderContextImpl(httpClient: stubHTTP, securityValidator: makeValidator())
		let parser = ShinigamiParser(loaderContext: context)

		let options = try await parser.getFilterOptions()
		XCTAssertEqual(options.availableTags.map(\.key), ["fantasy"])
		XCTAssertTrue(options.availableStates.contains(.ongoing))
		XCTAssertTrue(options.availableContentTypes.contains(.manhwa))

		let registry = ParserRegistryActor(initialParsers: [parser])
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "shinigami-comm-\(UUID().uuidString)"))
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: stubHTTP,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let repo = try await factory.resolveRepository(for: parser.source)
		let list = try await repo.getList(offset: 0, order: .popularity, filter: nil)
		let full = try await repo.getDetails(manga: list[0])

		let pageRepo = ReaderPageRepository(repositoryFactory: factory)
		let readerPages = try await pageRepo.fetchPages(for: full.chapters![0], mangaId: full.id)
		XCTAssertEqual(readerPages.map { $0.page.url }, ["https://low.shinigami.gg/p/1.png"])

		// Missing 'data' array throws AppError.parser
		do {
			_ = try await parser.getList(offset: 0, order: .newest, filter: nil)
			XCTFail("Expected missing data array to throw")
		} catch let error as AppError {
			if case .parser = error { } else { XCTFail("Unexpected error: \(error)") }
		}
	}

	func testShinigamiRateLimit429AndCancellation() async throws {
		final class StubURLProtocol: URLProtocol {
			nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

			override class func canInit(with request: URLRequest) -> Bool { true }
			override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

			override func startLoading() {
				guard let handler = Self.handler else {
					client?.urlProtocol(self, didFailWithError: URLError(.unknown))
					return
				}
				do {
					let (response, data) = try handler(request)
					client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
					client?.urlProtocol(self, didLoad: data)
					client?.urlProtocolDidFinishLoading(self)
				} catch {
					client?.urlProtocol(self, didFailWithError: error)
				}
			}

			override func stopLoading() {}
		}

		let config = URLSessionConfiguration.ephemeral
		config.protocolClasses = [StubURLProtocol.self]
		let client = URLSessionHTTPClient(
			configuration: config,
			securityValidator: makeValidator()
		)
		let parser = ShinigamiParser(loaderContext: MangaLoaderContextImpl(httpClient: client))

		StubURLProtocol.handler = { request in
			let resp = HTTPURLResponse(
				url: request.url!,
				statusCode: 429,
				httpVersion: nil,
				headerFields: ["Retry-After": "30"]
			)!
			return (resp, Data())
		}

		do {
			_ = try await parser.getList(offset: 0, order: .popularity, filter: nil)
			XCTFail("Expected HTTP 429 to throw AppError.network")
		} catch let error as AppError {
			guard case let .network(underlying, statusCode) = error else {
				return XCTFail("Expected .network error, got \(error)")
			}
			XCTAssertEqual(statusCode, 429)
			XCTAssertTrue(underlying.contains("30s"))
		}

		StubURLProtocol.handler = { _ in
			throw URLError(.cancelled)
		}

		let task = Task {
			try await parser.getList(offset: 0, order: .popularity, filter: nil)
		}
		task.cancel()
		do {
			_ = try await task.value
			XCTFail("Expected cancelled request to throw")
		} catch is CancellationError {
			// Expected
		} catch let error as AppError {
			if case .cancelled = error { } else { XCTFail("Expected .cancelled, got \(error)") }
		}
	}

	func testShinigamiChapterCursorPaginationAndDeduplication() async throws {
		let detailJSON = """
		{
			"data": {
				"manga_id": "cur-1",
				"title": "Cursor Manga",
				"status": 1
			}
		}
		"""
		let page1JSON = """
		{
			"data": [
				{ "chapter_id": "ch-1", "chapter_title": "One", "chapter_number": 1 },
				{ "chapter_id": "ch-2", "chapter_title": "Two", "chapter_number": 2 }
			],
			"meta": { "has_next": true, "next_cursor": "cursor-p2" }
		}
		"""
		let page2JSON = """
		{
			"data": [
				{ "chapter_id": "ch-2", "chapter_title": "Two Dup", "chapter_number": 2 },
				{ "chapter_id": "ch-3", "chapter_title": "Three", "chapter_number": 3 }
			],
			"meta": { "has_next": false, "next_cursor": null }
		}
		"""

		let stubHTTP = StubHTTPClient { descriptor in
			let urlString = descriptor.url.absoluteString
			if urlString.contains("/manga/detail/cur-1") {
				return HTTPResponse(statusCode: 200, finalURL: descriptor.url, headers: [:], data: Data(detailJSON.utf8))
			}
			if urlString.contains("/chapter/cur-1/list") {
				if urlString.contains("cursor=cursor-p2") {
					return HTTPResponse(statusCode: 200, finalURL: descriptor.url, headers: [:], data: Data(page2JSON.utf8))
				}
				return HTTPResponse(statusCode: 200, finalURL: descriptor.url, headers: [:], data: Data(page1JSON.utf8))
			}
			throw AppError.notFound(url: urlString)
		}

		let parser = ShinigamiParser(loaderContext: MangaLoaderContextImpl(httpClient: stubHTTP, securityValidator: makeValidator()))
		let summary = Manga(
			id: 99,
			title: "Cursor Manga",
			url: "/manga/detail/cur-1",
			publicUrl: "https://s1.shinigami.mx/series/cur-1",
			sourceName: parser.source.name
		)
		let details = try await parser.getDetails(manga: summary)
		let chapters = details.chapters ?? []
		XCTAssertEqual(chapters.count, 3, "Duplicate ch-2 across cursor pages should be deduplicated")
		XCTAssertEqual(chapters.map(\.number), [1, 2, 3])
		XCTAssertEqual(chapters[1].title, "Two")
	}

	@MainActor
	func testOptionalLiveShinigamiSearchAndDetails() async throws {
		try XCTSkipUnless(
			ProcessInfo.processInfo.environment["KOTATSU_RUN_LIVE_TESTS"] == "1",
			"Live network tests disabled by default in CI"
		)
		let httpClient = URLSessionHTTPClient()
		let context = MangaLoaderContextImpl(httpClient: httpClient)
		let parser = ShinigamiParser(loaderContext: context)

		// 1. Live search (max 1 manga)
		let filter = MangaListFilter(query: "Demonic Emperor")
		let list = try await parser.getList(offset: 0, order: .popularity, filter: filter)
		XCTAssertFalse(list.isEmpty, "Live search should return at least 1 manga")
		let firstManga = list[0]

		// 2. Live details & chapters
		let details = try await parser.getDetails(manga: firstManga)
		XCTAssertFalse(details.title.isEmpty)
		let chapters = details.chapters ?? []
		XCTAssertFalse(chapters.isEmpty, "Live chapters should not be empty")
		XCTAssertEqual(Set(chapters.map(\.id)).count, chapters.count, "Chapters must not contain duplicate IDs")
		let firstChapter = chapters[0]

		// 3. Live pages (1 chapter only) + SSRF validation
		let pages = try await parser.getPages(chapter: firstChapter)
		XCTAssertFalse(pages.isEmpty, "Live chapter should have pages")
		guard let pageURL = URL(string: pages[0].url) else {
			return XCTFail("Invalid live page URL: \(pages[0].url)")
		}
		try await ParserURLSecurityValidator().validateURL(pageURL)

		// 4. Full ReaderViewModel + on-disk MangaDatabase + ReadingProgressManager E2E
		let dbDir = FileManager.default.temporaryDirectory.appendingPathComponent("shinigami-live-e2e-\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: dbDir) }
		let mangaDBURL = dbDir.appendingPathComponent("kotatsu.sqlite")
		let commDBURL = dbDir.appendingPathComponent("community.sqlite")

		let mangaDB = try MangaDatabase(storageMode: .file(mangaDBURL))
		let commDB = try CommunityDatabase(storageMode: .file(commDBURL))
		let mangaStore = GRDBMangaStore(database: mangaDB)
		let chaptersStore = GRDBChaptersStore(database: mangaDB)
		let historyStore = GRDBHistoryStore(database: mangaDB)
		let mangaPrefsStore = GRDBMangaPrefsStore(database: mangaDB)

		try await mangaStore.upsertMangaWithTags(details)
		try await chaptersStore.replaceDomainChapters(mangaId: details.id, chapters: chapters)

		let registry = ParserRegistryActor(initialParsers: [parser])
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: httpClient,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let pageRepo = ReaderPageRepository(repositoryFactory: factory)
		let loader = ImageLoaderActor(httpClient: httpClient)
		let preloader = PagePreloader(pageRepository: pageRepo, imageLoader: loader)
		let suiteName = "shinigami.live.\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suiteName)!
		let settings = AppSettings(userDefaults: defaults)

		let vm = ReaderViewModel(
			mangaId: details.id,
			initialChapterId: firstChapter.id,
			initialPage: 0,
			mangaStore: mangaStore,
			chaptersStore: chaptersStore,
			historyStore: historyStore,
			mangaPrefsStore: mangaPrefsStore,
			repositoryFactory: factory,
			pageRepository: pageRepo,
			preloader: preloader,
			appSettings: settings
		)
		await vm.start()
		XCTAssertEqual(vm.pages.count, pages.count)
		XCTAssertEqual(vm.currentPageIndex, 0)

		// Load first & last live page images through ReaderViewModel
		let image = try await vm.loadImage(for: vm.pages[0])
		XCTAssertGreaterThan(image.size.width, 0)
		XCTAssertGreaterThan(image.size.height, 0)
		if let lastPage = vm.pages.last, lastPage.id != vm.pages[0].id {
			let lastImage = try await vm.loadImage(for: lastPage)
			XCTAssertGreaterThan(lastImage.size.width, 0)
			XCTAssertGreaterThan(lastImage.size.height, 0)
		}

		// Tap zone center toggle
		let initialToolbar = vm.isToolbarVisible
		vm.handleTap(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), isZoomed: false)
		XCTAssertNotEqual(vm.isToolbarVisible, initialToolbar)

		// Page navigation & next/previous chapter switch
		vm.nextPage()
		vm.nextPage()
		vm.previousPage()
		XCTAssertEqual(vm.currentPageIndex, 1)
		if chapters.count > 1 {
			await vm.goToNextChapter()
			XCTAssertEqual(vm.currentChapter?.id, chapters[1].id)
			await vm.goToPreviousChapter()
			XCTAssertEqual(vm.currentChapter?.id, firstChapter.id)
			vm.onPageChanged(to: 1)
		}

		// Close & flush reading progress to on-disk MangaDatabase history
		await vm.closeReader()
		let savedHistory = try await historyStore.find(mangaId: details.id)
		XCTAssertEqual(savedHistory?.chapterId, firstChapter.id)
		XCTAssertEqual(savedHistory?.page, 1)

		// Simulate force-close & relaunch with fresh MangaDatabase & ReaderViewModel instances
		let relaunchedDB = try MangaDatabase(storageMode: .file(mangaDBURL))
		let relaunchedHistoryStore = GRDBHistoryStore(database: relaunchedDB)
		let reopened = ReaderViewModel(
			mangaId: details.id,
			mangaStore: GRDBMangaStore(database: relaunchedDB),
			chaptersStore: GRDBChaptersStore(database: relaunchedDB),
			historyStore: relaunchedHistoryStore,
			mangaPrefsStore: GRDBMangaPrefsStore(database: relaunchedDB),
			repositoryFactory: factory,
			pageRepository: pageRepo,
			preloader: preloader,
			appSettings: settings
		)
		await reopened.start()
		XCTAssertEqual(reopened.currentChapter?.id, firstChapter.id)
		XCTAssertEqual(reopened.currentPageIndex, 1)

		// Incognito mode should NOT overwrite saved reading progress
		settings.isIncognitoModeEnabled = true
		reopened.nextPage()
		XCTAssertEqual(reopened.currentPageIndex, 2)
		await reopened.closeReader()
		let afterIncognito = try await relaunchedHistoryStore.find(mangaId: details.id)
		XCTAssertEqual(afterIncognito?.page, 1)
	}
}

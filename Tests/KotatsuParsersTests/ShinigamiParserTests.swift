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

	func testOptionalLiveShinigamiSearchAndDetails() async throws {
		try XCTSkipUnless(
			ProcessInfo.processInfo.environment["KOTATSU_RUN_LIVE_TESTS"] == "1",
			"Live network tests disabled by default in CI"
		)
		let context = MangaLoaderContextImpl(httpClient: URLSessionHTTPClient())
		let parser = ShinigamiParser(loaderContext: context)
		let list = try await parser.getList(offset: 0, order: .popularity, filter: nil)
		XCTAssertFalse(list.isEmpty)
	}
}

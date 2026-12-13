import XCTest
import UIKit
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuNetwork
@testable import KotatsuParsers
@testable import KotatsuReader
@testable import KotatsuFeatures

@MainActor
final class Phase8_6WebtoonReaderTests: XCTestCase {
	private final class MultiAspectFixtureParser: MangaParserProtocol, @unchecked Sendable {
		let source = AnyMangaSource(
			name: "WEBTOON_FIXTURE",
			title: "Webtoon Fixture",
			localeIdentifier: "en",
			contentType: .manga,
			isNsfw: false
		)
		let domains = ["example.invalid"]
		let sortOrders: Set<KotatsuCore.SortOrder> = [.popularity]
		let filterCapabilities = MangaListFilterCapabilities()

		private let pageURLs: [URL]

		init(pageURLs: [URL]) {
			self.pageURLs = pageURLs
		}

		func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga] { [] }
		func getDetails(manga: Manga) async throws -> Manga { manga }
		func getFilterOptions() async throws -> MangaListFilterOptions { MangaListFilterOptions() }

		func getPages(chapter: MangaChapter) async throws -> [MangaPage] {
			pageURLs.enumerated().map { idx, url in
				MangaPage(
					id: Int64(chapter.id * 100 + Int64(idx)),
					url: url.absoluteString,
					preview: nil,
					sourceName: source.name
				)
			}
		}
	}

	private struct StubPageHTTPClient: HTTPClientProtocol {
		let responses: [String: Data]

		func execute(_ descriptor: HTTPRequestDescriptor) async throws -> HTTPResponse {
			guard let data = responses[descriptor.url.absoluteString] else {
				throw AppError.notFound(url: descriptor.url.absoluteString)
			}
			return HTTPResponse(statusCode: 200, finalURL: descriptor.url, headers: ["Content-Type": "image/png"], data: data)
		}

		func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
			guard let url = request.url, let data = responses[url.absoluteString] else {
				throw AppError.notFound(url: request.url?.absoluteString ?? "")
			}
			let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "image/png"])!
			return (data, resp)
		}
	}

	private func makePNGData(width: Int, height: Int) throws -> Data {
		let format = UIGraphicsImageRendererFormat()
		format.scale = 1.0
		let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
		let img = renderer.image { ctx in
			UIColor.systemBlue.setFill()
			ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
		}
		guard let data = img.pngData() else {
			throw AppError.storage(message: "Failed to encode PNG")
		}
		return data
	}

	private func makePNG(width: Int, height: Int, name: String) throws -> URL {
		let data = try makePNGData(width: width, height: height)
		let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString).png")
		try data.write(to: url, options: .atomic)
		return url
	}

	func testImageDownsamplerPreservesTallWebtoonStripWidth() throws {
		let stripURL = try makePNG(width: 400, height: 6000, name: "tall-strip")
		defer { try? FileManager.default.removeItem(at: stripURL) }

		let decoded = ImageDownsampler.decodeImage(at: stripURL)
		XCTAssertNotNil(decoded)
		XCTAssertEqual(decoded?.size.width ?? 0, 400, accuracy: 1.0)
		XCTAssertEqual(decoded?.size.height ?? 0, 6000, accuracy: 1.0)
	}

	func testMetadataAndMixedAspectRatioAutoDetectWebtoonAndManualOverrideIsolation() async throws {
		let mangaDB = try MangaDatabase(storageMode: .inMemory(name: "webtoon-ux-\(UUID().uuidString)"))
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "webtoon-comm-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: mangaDB)
		let chaptersStore = GRDBChaptersStore(database: mangaDB)
		let historyStore = GRDBHistoryStore(database: mangaDB)
		let mangaPrefsStore = GRDBMangaPrefsStore(database: mangaDB)
		let defaults = UserDefaults(suiteName: "webtoon.ux.\(UUID().uuidString)")!
		let settings = AppSettings(userDefaults: defaults)
		settings.defaultReaderMode = .standard
		settings.isReaderModeAutoDetectEnabled = true

		// Mixed pages: short portrait (200x260), tall strip (200x1000), landscape (400x220)
		let p0URL = URL(string: "https://example.invalid/short-portrait.png")!
		let p1URL = URL(string: "https://example.invalid/tall-strip.png")!
		let p2URL = URL(string: "https://example.invalid/landscape.png")!
		let stubHTTP = StubPageHTTPClient(responses: [
			p0URL.absoluteString: try makePNGData(width: 200, height: 260),
			p1URL.absoluteString: try makePNGData(width: 200, height: 1000),
			p2URL.absoluteString: try makePNGData(width: 400, height: 220),
		])

		let parser = MultiAspectFixtureParser(pageURLs: [p0URL, p1URL, p2URL])
		let registry = ParserRegistryActor(initialParsers: [parser])
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: stubHTTP,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let pageRepo = ReaderPageRepository(repositoryFactory: factory)
		let loader = ImageLoaderActor(httpClient: stubHTTP)
		let preloader = PagePreloader(pageRepository: pageRepo, imageLoader: loader)

		// 1. Metadata auto-detection via "Manhwa" tag
		let manhwaTag = MangaTag(id: 1, title: "Manhwa", key: "manhwa", sourceName: parser.source.name)
		let manhwaManga = Manga(
			id: 910_001,
			title: "Demonic Emperor Fixture",
			url: "/m/1",
			publicUrl: "https://example.invalid/m/1",
			tags: [manhwaTag],
			sourceName: parser.source.name
		)
		let manhwaChapter = MangaChapter(id: 910_101, title: "Ch 1", number: 1, url: "/c/1", sourceName: parser.source.name)
		try await mangaStore.upsertMangaWithTags(manhwaManga)
		try await chaptersStore.replaceDomainChapters(mangaId: manhwaManga.id, chapters: [manhwaChapter])

		let vmManhwa = ReaderViewModel(
			mangaId: manhwaManga.id,
			initialChapterId: manhwaChapter.id,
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
		await vmManhwa.start()
		XCTAssertEqual(vmManhwa.settingsSnapshot.mode, .webtoon, "Manhwa tag should auto-detect .webtoon")

		// 2. Mixed aspect ratios without Manhwa tag: starts .standard on short portrait, switches to .webtoon on tall strip
		let mixedManga = Manga(
			id: 910_002,
			title: "Mixed Strip Manga",
			url: "/m/2",
			publicUrl: "https://example.invalid/m/2",
			tags: [],
			sourceName: parser.source.name
		)
		let mixedChapter = MangaChapter(id: 910_201, title: "Ch 1", number: 1, url: "/c/2", sourceName: parser.source.name)
		try await mangaStore.upsertMangaWithTags(mixedManga)
		try await chaptersStore.replaceDomainChapters(mangaId: mixedManga.id, chapters: [mixedChapter])

		let vmMixed = ReaderViewModel(
			mangaId: mixedManga.id,
			initialChapterId: mixedChapter.id,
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
		await vmMixed.start()
		XCTAssertEqual(vmMixed.settingsSnapshot.mode, .standard)
		let img0 = try await vmMixed.loadImage(for: vmMixed.pages[0])
		XCTAssertEqual(img0.size.width, 200, accuracy: 1)
		XCTAssertEqual(vmMixed.settingsSnapshot.mode, .standard, "Short portrait should keep paged .standard")

		let img1 = try await vmMixed.loadImage(for: vmMixed.pages[1])
		XCTAssertEqual(img1.size.height, 1000, accuracy: 1)
		XCTAssertEqual(vmMixed.settingsSnapshot.mode, .webtoon, "Tall strip should auto-switch to .webtoon")

		let img2 = try await vmMixed.loadImage(for: vmMixed.pages[2])
		XCTAssertGreaterThan(img2.size.width, img2.size.height, "Landscape aspect ratio preserved")

		// 3. Progress restoration after close
		vmMixed.onPageChanged(to: 2)
		await vmMixed.closeReader()
		let saved = try await historyStore.find(mangaId: mixedManga.id)
		XCTAssertEqual(saved?.page, 2)

		// 4. Manual override (.reversed) is NOT overwritten by auto-detect or tall strip, and does not affect other manga
		try await mangaPrefsStore.setReaderMode(mangaId: manhwaManga.id, mode: ReaderMode.reversed.rawValue)
		let vmOverride = ReaderViewModel(
			mangaId: manhwaManga.id,
			initialChapterId: manhwaChapter.id,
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
		await vmOverride.start()
		_ = try await vmOverride.loadImage(for: vmOverride.pages[1])
		XCTAssertEqual(vmOverride.settingsSnapshot.mode, .reversed, "Manual override must not be overwritten by auto-detect")
	}
}

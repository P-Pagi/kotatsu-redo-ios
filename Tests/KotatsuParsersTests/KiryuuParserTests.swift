import XCTest
@testable import KotatsuCore
@testable import KotatsuNetwork
@testable import KotatsuParsers

final class KiryuuParserTests: XCTestCase {
	func testOptionalLiveKiryuuListDetailsAndPages() async throws {
		try XCTSkipUnless(
			ProcessInfo.processInfo.environment["KOTATSU_RUN_LIVE_TESTS"] == "1",
			"Live network tests disabled by default in CI"
		)

		let httpClient = URLSessionHTTPClient()
		let context = MangaLoaderContextImpl(httpClient: httpClient)
		let parser = KiryuuParser(loaderContext: context)

		do {
			let list = try await parser.getList(offset: 0, order: .popularity, filter: nil)
			print("LIVE_KIRYUU_LIST_COUNT=\(list.count)")
			if list.isEmpty {
				let raw = try? await httpClient.get(
					URL(string: "https://v8.kiryuu.to/manga/")!,
					headers: ["Referer": "https://v8.kiryuu.to/"],
					sourceName: "KIRYUU"
				)
				let snippet = raw.flatMap { String(data: $0.data.prefix(1500), encoding: .utf8) } ?? "nil"
				print("LIVE_KIRYUU_RAW_STATUS=\(raw?.statusCode ?? -1)")
				print("LIVE_KIRYUU_RAW_SNIPPET=\(snippet)")
				XCTFail("Kiryuu getList returned 0 items")
				return
			}

			let first = list[0]
			print("LIVE_KIRYUU_FIRST=\(first.title) | url=\(first.url) | cover=\(first.coverUrl ?? "nil")")

			let details = try await parser.getDetails(manga: first)
			let chapters = details.chapters ?? []
			print("LIVE_KIRYUU_CHAPTERS=\(chapters.count)")
			XCTAssertFalse(chapters.isEmpty, "Kiryuu details should return chapters for \(first.title)")

			let firstChapter = chapters[0]
			let pages = try await parser.getPages(chapter: firstChapter)
			print("LIVE_KIRYUU_PAGES=\(pages.count) | first=\(pages.first?.url ?? "nil")")
			XCTAssertFalse(pages.isEmpty, "Kiryuu chapter should return pages")
		} catch {
			print("LIVE_KIRYUU_ERROR=\(error)")
			throw error
		}
	}
}

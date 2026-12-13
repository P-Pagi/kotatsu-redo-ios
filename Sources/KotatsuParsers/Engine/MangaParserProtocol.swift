import Foundation
import KotatsuCore

public protocol MangaParserProtocol: Sendable {
	var source: AnyMangaSource { get }
	var domains: [String] { get }
	var sortOrders: Set<KotatsuCore.SortOrder> { get }
	var filterCapabilities: MangaListFilterCapabilities { get }

	func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga]
	func getDetails(manga: Manga) async throws -> Manga
	func getPages(chapter: MangaChapter) async throws -> [MangaPage]
	func getPageUrl(page: MangaPage) async throws -> String
	func getFilterOptions() async throws -> MangaListFilterOptions
	func getRelated(seed: Manga) async throws -> [Manga]
}

public extension MangaParserProtocol {
	func getPageUrl(page: MangaPage) async throws -> String {
		page.url
	}

	func getFilterOptions() async throws -> MangaListFilterOptions {
		MangaListFilterOptions()
	}

	func getRelated(seed: Manga) async throws -> [Manga] {
		[]
	}
}

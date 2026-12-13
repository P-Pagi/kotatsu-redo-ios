import Foundation
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork

public protocol MangaRepositoryProtocol: Sendable {
	var source: AnyMangaSource { get }
	var sortOrders: Set<KotatsuCore.SortOrder> { get }
	var filterCapabilities: MangaListFilterCapabilities { get }
	func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga]
	func getDetails(manga: Manga) async throws -> Manga
	func getPages(chapter: MangaChapter) async throws -> [MangaPage]
	func getPageUrl(page: MangaPage) async throws -> String
	func getFilterOptions() async throws -> MangaListFilterOptions
	func getRelated(seed: Manga) async throws -> [Manga]
}

public protocol MangaRepositoryFactoryProtocol: Sendable {
	func create(source: AnyMangaSource) -> any MangaRepositoryProtocol
}

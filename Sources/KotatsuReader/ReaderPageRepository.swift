import Foundation
import KotatsuCore
import KotatsuParsers
import KotatsuStorage

public protocol ReaderPageRepositoryProtocol: Sendable {
	func fetchPages(for chapter: MangaChapter, mangaId: Int64?) async throws -> [ReaderPageItem]
	func resolveImageURL(for item: ReaderPageItem) async throws -> URL
	func clearCache(for chapterId: Int64) async
}

public extension ReaderPageRepositoryProtocol {
	func fetchPages(for chapter: MangaChapter) async throws -> [ReaderPageItem] {
		try await fetchPages(for: chapter, mangaId: nil)
	}
}

public actor ReaderPageRepository: ReaderPageRepositoryProtocol {
	private let repositoryFactory: MangaRepositoryFactory
	private let offlineStore: (any OfflineChapterStoreProtocol)?
	private var cachedPages: [Int64: [ReaderPageItem]] = [:]

	public init(
		repositoryFactory: MangaRepositoryFactory,
		offlineStore: (any OfflineChapterStoreProtocol)? = nil
	) {
		self.repositoryFactory = repositoryFactory
		self.offlineStore = offlineStore
	}

	public func fetchPages(for chapter: MangaChapter, mangaId: Int64? = nil) async throws -> [ReaderPageItem] {
		if let mangaId,
		   let offlineStore,
		   let localURLs = await offlineStore.offlinePageURLs(mangaId: mangaId, chapterId: chapter.id),
		   !localURLs.isEmpty {
			let offlineItems = localURLs.enumerated().map { index, fileURL in
				let pageId = StableIDGenerator.generate(sourceName: chapter.sourceName, urlOrKey: "\(chapter.id):local:\(index)")
				let page = MangaPage(
					id: pageId,
					url: fileURL.absoluteString,
					preview: nil,
					sourceName: chapter.sourceName
				)
				return ReaderPageItem(
					chapterId: chapter.id,
					index: index,
					page: page,
					resolvedURL: fileURL
				)
			}
			cachedPages[chapter.id] = offlineItems
			return offlineItems
		}

		if let cached = cachedPages[chapter.id] {
			return cached
		}

		let source = AnyMangaSource(name: chapter.sourceName)
		let repo = try await repositoryFactory.resolveRepository(for: source)
		let rawPages = try await repo.getPages(chapter: chapter)
		try Task.checkCancellation()

		guard !rawPages.isEmpty else {
			throw AppError.parser(sourceName: chapter.sourceName, message: "Chapter has no pages.")
		}

		let items = rawPages.enumerated().map { index, page in
			ReaderPageItem(
				chapterId: chapter.id,
				index: index,
				page: page,
				resolvedURL: Self.validatedHTTPURL(from: page.url)
			)
		}
		cachedPages[chapter.id] = items
		return items
	}

	public func resolveImageURL(for item: ReaderPageItem) async throws -> URL {
		if let existing = item.resolvedURL {
			return existing
		}
		let source = AnyMangaSource(name: item.page.sourceName)
		let repo = try await repositoryFactory.resolveRepository(for: source)
		let resolvedString = try await repo.getPageUrl(page: item.page)
		guard let url = Self.validatedHTTPURL(from: resolvedString) else {
			throw AppError.parser(
				sourceName: item.page.sourceName,
				message: "Invalid page image URL: \(resolvedString)"
			)
		}
		return url
	}

	public func clearCache(for chapterId: Int64) {
		cachedPages.removeValue(forKey: chapterId)
	}

	public static func validatedHTTPURL(from raw: String) -> URL? {
		let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty, let url = URL(string: trimmed),
		      let scheme = url.scheme?.lowercased(),
		      scheme == "http" || scheme == "https" else {
			return nil
		}
		return url
	}
}

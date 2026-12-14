import Foundation
import KotatsuCore
import KotatsuDatabase

public struct MangaDetailsSnapshot: Sendable {
	public let manga: Manga
	public let history: MangaHistory?
	public let favouriteCategoryIds: Set<Int64>
	public let isBookmarked: Bool
	public let isLoaded: Bool
	public let isSourceUnavailable: Bool

	public init(
		manga: Manga,
		history: MangaHistory? = nil,
		favouriteCategoryIds: Set<Int64> = [],
		isBookmarked: Bool = false,
		isLoaded: Bool = false,
		isSourceUnavailable: Bool = false
	) {
		self.manga = manga
		self.history = history
		self.favouriteCategoryIds = favouriteCategoryIds
		self.isBookmarked = isBookmarked
		self.isLoaded = isLoaded
		self.isSourceUnavailable = isSourceUnavailable
	}
}

public final class MangaDetailsService: Sendable {
	private let repositoryFactory: MangaRepositoryFactory
	private let mangaStore: any MangaStoreProtocol
	private let chaptersStore: any ChaptersStoreProtocol
	private let favouritesStore: any FavouritesStoreProtocol
	private let historyStore: any HistoryStoreProtocol
	private let bookmarksStore: any BookmarksStoreProtocol

	public init(
		repositoryFactory: MangaRepositoryFactory,
		mangaStore: any MangaStoreProtocol,
		chaptersStore: any ChaptersStoreProtocol,
		favouritesStore: any FavouritesStoreProtocol,
		historyStore: any HistoryStoreProtocol,
		bookmarksStore: any BookmarksStoreProtocol
	) {
		self.repositoryFactory = repositoryFactory
		self.mangaStore = mangaStore
		self.chaptersStore = chaptersStore
		self.favouritesStore = favouritesStore
		self.historyStore = historyStore
		self.bookmarksStore = bookmarksStore
	}

	public func loadDetails(
		seedManga: Manga,
		forceRefresh: Bool = false
	) -> AsyncThrowingStream<MangaDetailsSnapshot, Error> {
		AsyncThrowingStream { continuation in
			let task = Task {
				do {
					let cachedManga = try await mangaStore.findDomain(mangaId: seedManga.id)
					let baseManga = cachedManga ?? seedManga

					let historyRecord = try await historyStore.find(mangaId: baseManga.id)
					let history = historyRecord.map {
						MangaHistory(
							createdAt: $0.createdAt,
							updatedAt: $0.updatedAt,
							chapterId: $0.chapterId,
							page: $0.page,
							scroll: $0.scroll,
							percent: $0.percent,
							chaptersCount: $0.chapters
						)
					}
					let categoryIds = try await favouritesStore.getCategoryIds(mangaId: baseManga.id)
					let bookmarks = try await bookmarksStore.getBookmarks(mangaId: baseManga.id)

					continuation.yield(
						MangaDetailsSnapshot(
							manga: baseManga,
							history: history,
							favouriteCategoryIds: categoryIds,
							isBookmarked: !bookmarks.isEmpty,
							isLoaded: false,
							isSourceUnavailable: false
						)
					)

					if Task.isCancelled {
						continuation.finish()
						return
					}

					let source = AnyMangaSource(name: baseManga.sourceName)
					do {
						let repo = try await repositoryFactory.resolveRepository(for: source)
						let remoteManga = try await repo.getDetails(manga: baseManga)
						if Task.isCancelled {
							continuation.finish()
							return
						}

						try await mangaStore.upsertMangaWithTags(remoteManga)
						if let chapters = remoteManga.chapters {
							// Updating chapters does NOT mutate history, preserving read progress & current chapter
							try await chaptersStore.replaceDomainChapters(mangaId: remoteManga.id, chapters: chapters)
						}

						continuation.yield(
							MangaDetailsSnapshot(
								manga: remoteManga,
								history: history,
								favouriteCategoryIds: categoryIds,
								isBookmarked: !bookmarks.isEmpty,
								isLoaded: true,
								isSourceUnavailable: false
							)
						)
						continuation.finish()
					} catch let appError as AppError {
						if case .notFound = appError {
							continuation.yield(
								MangaDetailsSnapshot(
									manga: baseManga,
									history: history,
									favouriteCategoryIds: categoryIds,
									isBookmarked: !bookmarks.isEmpty,
									isLoaded: true,
									isSourceUnavailable: true
								)
							)
							continuation.finish()
						} else if cachedManga != nil && !forceRefresh {
							continuation.yield(
								MangaDetailsSnapshot(
									manga: baseManga,
									history: history,
									favouriteCategoryIds: categoryIds,
									isBookmarked: !bookmarks.isEmpty,
									isLoaded: true,
									isSourceUnavailable: false
								)
							)
							continuation.finish()
						} else {
							continuation.finish(throwing: appError)
						}
					}
				} catch {
					continuation.finish(throwing: error)
				}
			}

			continuation.onTermination = { _ in
				task.cancel()
			}
		}
	}

	public func fetchLocalHistory(mangaId: Int64) async -> MangaHistory? {
		guard let record = try? await historyStore.find(mangaId: mangaId) else { return nil }
		return MangaHistory(
			createdAt: record.createdAt,
			updatedAt: record.updatedAt,
			chapterId: record.chapterId,
			page: record.page,
			scroll: record.scroll,
			percent: record.percent,
			chaptersCount: record.chapters
		)
	}

	public func markReadUpTo(
		manga: Manga,
		chapter: MangaChapter,
		ascendingChapters: [MangaChapter]
	) async throws {
		try await mangaStore.upsertMangaWithTags(manga)
		let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
		let existing = try? await historyStore.find(mangaId: manga.id)
		let idx = ascendingChapters.firstIndex(where: { $0.id == chapter.id }) ?? 0
		let total = max(1, ascendingChapters.count)
		let percent = min(1.0, max(0.0, Float(idx + 1) / Float(total)))
		let record = HistoryRecord(
			mangaId: manga.id,
			createdAt: existing?.createdAt ?? nowMs,
			updatedAt: nowMs,
			chapterId: chapter.id,
			page: 0,
			scroll: 0,
			percent: percent,
			deletedAt: 0,
			chapters: total
		)
		try await historyStore.upsert(record)
	}

	public func clearReadingHistory(mangaId: Int64) async throws {
		try await historyStore.softDelete(mangaId: mangaId)
	}
}

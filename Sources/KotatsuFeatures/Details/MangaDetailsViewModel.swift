import Foundation
import Observation
import KotatsuCore
import KotatsuDatabase
import KotatsuParsers
import KotatsuStorage

@Observable
@MainActor
public final class MangaDetailsViewModel {
	public let mangaId: Int64
	public var snapshot: MangaDetailsSnapshot?
	public var selectedBranch: String?
	public var chaptersAscending: Bool = false
	public var isLoading: Bool = true
	public var isRefreshing: Bool = false
	public var errorMessage: String?
	public var categories: [FavouriteCategoryRecord] = []
	public var downloadedChapterIds: Set<Int64> = []

	private let detailsService: MangaDetailsService
	private let mangaStore: any MangaStoreProtocol
	private let favouritesStore: any FavouritesStoreProtocol
	private let bookmarksStore: any BookmarksStoreProtocol
	private let downloadManager: DownloadManagerActor?
	private let downloadStore: (any DownloadStoreProtocol)?
	private let tracksStore: (any TracksStoreProtocol)?
	private var loadTask: Task<Void, Never>?

	public init(
		mangaId: Int64,
		detailsService: MangaDetailsService,
		mangaStore: any MangaStoreProtocol,
		favouritesStore: any FavouritesStoreProtocol,
		bookmarksStore: any BookmarksStoreProtocol,
		downloadManager: DownloadManagerActor? = nil,
		downloadStore: (any DownloadStoreProtocol)? = nil,
		tracksStore: (any TracksStoreProtocol)? = nil
	) {
		self.mangaId = mangaId
		self.detailsService = detailsService
		self.mangaStore = mangaStore
		self.favouritesStore = favouritesStore
		self.bookmarksStore = bookmarksStore
		self.downloadManager = downloadManager
		self.downloadStore = downloadStore
		self.tracksStore = tracksStore
	}

	public var branches: [String?] {
		guard let chapters = snapshot?.manga.chapters else { return [] }
		return ChapterListManager.branches(in: chapters)
	}

	public var displayedChapters: [ChapterDisplayItem] {
		guard let chapters = snapshot?.manga.chapters else { return [] }
		return ChapterListManager.organize(
			chapters: chapters,
			selectedBranch: selectedBranch,
			history: snapshot?.history,
			ascending: chaptersAscending
		)
	}

	public func load(forceRefresh: Bool = false) async {
		loadTask?.cancel()
		errorMessage = nil
		if forceRefresh {
			isRefreshing = true
		} else {
			isLoading = true
		}

		do {
			categories = try await favouritesStore.getCategories(includeHidden: true)
			try? await tracksStore?.clearNewChapters(mangaId: mangaId)
			if let downloads = try? await downloadStore?.fetchForManga(mangaId: mangaId) {
				downloadedChapterIds = Set(downloads.filter { $0.downloadStatus == .completed }.map(\.chapterId))
			}
		} catch {
			// Continue loading details even if categories fail
		}

		guard let seed = try? await mangaStore.findDomain(mangaId: mangaId) else {
			isLoading = false
			isRefreshing = false
			errorMessage = "Manga metadata could not be found."
			return
		}

		loadTask = Task {
			do {
				for try await nextSnapshot in detailsService.loadDetails(seedManga: seed, forceRefresh: forceRefresh) {
					if Task.isCancelled { break }
					self.snapshot = nextSnapshot
					if selectedBranch == nil || !branches.contains(selectedBranch) {
						selectedBranch = nextSnapshot.manga.preferredBranch(history: nextSnapshot.history)
					}
					if nextSnapshot.isLoaded {
						self.isLoading = false
						self.isRefreshing = false
					}
				}
				self.isLoading = false
				self.isRefreshing = false
			} catch is CancellationError {
				self.isLoading = false
				self.isRefreshing = false
			} catch AppError.cancelled {
				self.isLoading = false
				self.isRefreshing = false
			} catch {
				self.isLoading = false
				self.isRefreshing = false
				self.errorMessage = error.localizedDescription
			}
		}
		await loadTask?.value
	}

	public func toggleSortOrder() {
		chaptersAscending.toggle()
	}

	public func refreshLocalState() async {
		let history = await detailsService.fetchLocalHistory(mangaId: mangaId)
		if let downloads = try? await downloadStore?.fetchForManga(mangaId: mangaId) {
			downloadedChapterIds = Set(downloads.filter { $0.downloadStatus == .completed }.map(\.chapterId))
		}
		if let current = snapshot {
			snapshot = MangaDetailsSnapshot(
				manga: current.manga,
				history: history,
				favouriteCategoryIds: current.favouriteCategoryIds,
				isBookmarked: current.isBookmarked,
				isLoaded: current.isLoaded,
				isSourceUnavailable: current.isSourceUnavailable
			)
		}
	}

	public func downloadAllDisplayedChapters() async {
		guard let manga = snapshot?.manga, let downloadManager else { return }
		let chapters = displayedChapters.map(\.chapter)
		guard !chapters.isEmpty else { return }
		try? await downloadManager.enqueue(manga: manga, chapters: chapters)
	}

	public func downloadChapter(_ chapter: MangaChapter) async {
		guard let manga = snapshot?.manga, let downloadManager else { return }
		try? await downloadManager.enqueue(manga: manga, chapters: [chapter])
	}

	public func setFavouriteCategories(_ categoryIds: Set<Int64>) async {
		guard let manga = snapshot?.manga else { return }
		do {
			try await mangaStore.upsertMangaWithTags(manga)
			try await favouritesStore.setCategories(mangaId: manga.id, categoryIds: categoryIds)
			if let current = snapshot {
				snapshot = MangaDetailsSnapshot(
					manga: current.manga,
					history: current.history,
					favouriteCategoryIds: categoryIds,
					isBookmarked: current.isBookmarked,
					isLoaded: current.isLoaded,
					isSourceUnavailable: current.isSourceUnavailable
				)
			}
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	public func quickToggleFavourite() async {
		let currentIds = snapshot?.favouriteCategoryIds ?? []
		if currentIds.isEmpty {
			if let defaultId = categories.first?.categoryId {
				await setFavouriteCategories([defaultId])
			}
		} else {
			await setFavouriteCategories([])
		}
	}

	public func toggleMangaBookmark() async {
		guard let manga = snapshot?.manga else { return }
		let currentlyBookmarked = snapshot?.isBookmarked ?? false
		do {
			try await mangaStore.upsertMangaWithTags(manga)
			if currentlyBookmarked {
				try await bookmarksStore.delete(mangaId: manga.id, pageId: 0)
			} else {
				let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
				let firstChapterId = displayedChapters.first?.id ?? 0
				let record = BookmarkRecord(
					mangaId: manga.id,
					pageId: 0,
					chapterId: firstChapterId,
					page: 0,
					scroll: 0,
					image: manga.coverUrl ?? "",
					createdAt: nowMs,
					percent: 0
				)
				try await bookmarksStore.upsert(record)
			}
			if let current = snapshot {
				snapshot = MangaDetailsSnapshot(
					manga: current.manga,
					history: current.history,
					favouriteCategoryIds: current.favouriteCategoryIds,
					isBookmarked: !currentlyBookmarked,
					isLoaded: current.isLoaded,
					isSourceUnavailable: current.isSourceUnavailable
				)
			}
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	public func markReadUpTo(_ chapter: MangaChapter) async {
		guard let manga = snapshot?.manga else { return }
		let ordered = ChapterListManager.organize(
			chapters: manga.chapters ?? [],
			selectedBranch: selectedBranch,
			history: snapshot?.history,
			ascending: true
		).map(\.chapter)
		try? await detailsService.markReadUpTo(manga: manga, chapter: chapter, ascendingChapters: ordered)
		await refreshLocalState()
	}

	public func clearReadingHistory() async {
		try? await detailsService.clearReadingHistory(mangaId: mangaId)
		await refreshLocalState()
	}
}

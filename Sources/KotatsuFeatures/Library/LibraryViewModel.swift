import Foundation
import Observation
import KotatsuCore
import KotatsuDatabase
import KotatsuParsers
import KotatsuReader

public enum LibrarySortKey: String, CaseIterable, Sendable {
	case title = "Title"
	case dateAdded = "Date Added"
	case lastRead = "Last Read"
	case latestUpdate = "Latest Update"
	case progress = "Reading Progress"
}

public enum LibraryQuickFilter: String, CaseIterable, Sendable {
	case all = "All"
	case newChapters = "New Chapters"
	case downloaded = "Downloaded"
	case unread = "Unread"
}

@Observable
@MainActor
public final class LibraryViewModel {
	public var categories: [FavouriteCategoryRecord] = []
	public var selectedCategoryId: Int64? = nil
	public var entries: [LibraryMangaEntry] = []
	public var sortKey: LibrarySortKey = .dateAdded
	public var quickFilter: LibraryQuickFilter = .all
	public var isGridMode: Bool
	public var isLoading: Bool = false
	public var isCheckingUpdates: Bool = false
	public var isImportingEPUB: Bool = false
	public var newChaptersByManga: [Int64: Int] = [:]
	public var recentUpdateLogs: [(log: TrackLogRecord, mangaTitle: String)] = []
	public var updateBannerMessage: String?
	public var errorMessage: String?
	public var importErrorMessage: String?

	private let favouritesStore: any FavouritesStoreProtocol
	private let detailsService: MangaDetailsService
	private let settings: AppSettings
	private let epubImportService: EPUBImportService?
	private let tracksStore: (any TracksStoreProtocol)?
	private let chapterUpdateChecker: ChapterUpdateChecker?

	public init(
		favouritesStore: any FavouritesStoreProtocol,
		detailsService: MangaDetailsService,
		settings: AppSettings,
		epubImportService: EPUBImportService? = nil,
		tracksStore: (any TracksStoreProtocol)? = nil,
		chapterUpdateChecker: ChapterUpdateChecker? = nil
	) {
		self.favouritesStore = favouritesStore
		self.detailsService = detailsService
		self.settings = settings
		self.epubImportService = epubImportService
		self.tracksStore = tracksStore
		self.chapterUpdateChecker = chapterUpdateChecker
		self.isGridMode = settings.listMode != .list
	}

	public var sortedEntries: [LibraryMangaEntry] {
		let filtered = entries.filter { entry in
			switch quickFilter {
			case .all:
				return true
			case .newChapters:
				return (newChaptersByManga[entry.manga.id] ?? 0) > 0
			case .downloaded:
				return entry.downloadedChaptersCount > 0
			case .unread:
				return entry.readingPercent < 0.999
			}
		}
		return filtered.sorted { lhs, rhs in
			switch sortKey {
			case .title:
				return lhs.manga.title.localizedCaseInsensitiveCompare(rhs.manga.title) == .orderedAscending
			case .dateAdded:
				return lhs.addedAt > rhs.addedAt
			case .lastRead:
				return (lhs.lastReadAt ?? 0) > (rhs.lastReadAt ?? 0)
			case .latestUpdate:
				if lhs.latestChapterUploadDate != rhs.latestChapterUploadDate {
					return lhs.latestChapterUploadDate > rhs.latestChapterUploadDate
				}
				return lhs.totalChapters > rhs.totalChapters
			case .progress:
				return lhs.readingPercent > rhs.readingPercent
			}
		}
	}

	public func load() async {
		isLoading = true
		errorMessage = nil
		do {
			categories = try await favouritesStore.getCategories(includeHidden: false)
			entries = try await favouritesStore.fetchLibraryEntries(categoryId: selectedCategoryId)
			if let tracks = try? await tracksStore?.fetchAllTracks() {
				var map: [Int64: Int] = [:]
				for track in tracks where track.chaptersNew > 0 {
					map[track.mangaId] = track.chaptersNew
				}
				newChaptersByManga = map
			}
			if let logs = try? await tracksStore?.fetchRecentLogs(limit: 50) {
				let titleMap = Dictionary(uniqueKeysWithValues: entries.map { ($0.manga.id, $0.manga.title) })
				recentUpdateLogs = logs.map { ($0, titleMap[$0.mangaId] ?? "Manga #\($0.mangaId)") }
			}
		} catch {
			errorMessage = error.localizedDescription
		}
		isLoading = false
	}

	public func selectCategory(_ categoryId: Int64?) async {
		selectedCategoryId = categoryId
		await load()
	}

	public func toggleLayoutMode() {
		isGridMode.toggle()
		settings.listMode = isGridMode ? .grid : .list
	}

	public func removeFromLibrary(mangaId: Int64) async {
		do {
			if let entry = entries.first(where: { $0.id == mangaId }),
			   entry.manga.sourceName == "LOCAL_EPUB",
			   let epubImportService {
				try await epubImportService.deleteImportedEPUB(mangaId: mangaId)
			} else {
				try await favouritesStore.setCategories(mangaId: mangaId, categoryIds: [])
			}
			await load()
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	public func importEPUB(from url: URL) async {
		guard let epubImportService else { return }
		isImportingEPUB = true
		importErrorMessage = nil
		do {
			_ = try await epubImportService.importEPUB(from: url)
			await load()
		} catch {
			importErrorMessage = error.localizedDescription
		}
		isImportingEPUB = false
	}

	public func refreshMetadata() async {
		await checkForUpdates()
	}

	public func checkForUpdates() async {
		guard !isCheckingUpdates else { return }
		isCheckingUpdates = true
		updateBannerMessage = nil
		if let chapterUpdateChecker {
			_ = await chapterUpdateChecker.requestNotificationPermission()
			let results = await chapterUpdateChecker.checkAllFavourites(notify: true)
			if results.isEmpty {
				updateBannerMessage = "Semua manga sudah up to date."
			} else {
				let totalNew = results.reduce(0) { $0 + $1.newChaptersCount }
				updateBannerMessage = "\(totalNew) chapter baru di \(results.count) manga!"
			}
		} else {
			for entry in entries {
				do {
					for try await _ in detailsService.loadDetails(seedManga: entry.manga, forceRefresh: true) {}
				} catch {
					continue
				}
			}
		}
		await load()
		isCheckingUpdates = false
	}
}

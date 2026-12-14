import Foundation
import UserNotifications
import KotatsuCore
import KotatsuDatabase
import KotatsuParsers

public struct ChapterUpdateResult: Identifiable, Sendable {
	public var id: Int64 { manga.id }
	public let manga: Manga
	public let newChaptersCount: Int
	public let latestChapterTitle: String
}

public actor ChapterUpdateChecker {
	private let favouritesStore: any FavouritesStoreProtocol
	private let chaptersStore: any ChaptersStoreProtocol
	private let tracksStore: any TracksStoreProtocol
	private let mangaStore: any MangaStoreProtocol
	private let repositoryFactory: MangaRepositoryFactory
	private let logger = AppLogger(subsystem: .parsers, category: "ChapterUpdateChecker")

	public init(
		favouritesStore: any FavouritesStoreProtocol,
		chaptersStore: any ChaptersStoreProtocol,
		tracksStore: any TracksStoreProtocol,
		mangaStore: any MangaStoreProtocol,
		repositoryFactory: MangaRepositoryFactory
	) {
		self.favouritesStore = favouritesStore
		self.chaptersStore = chaptersStore
		self.tracksStore = tracksStore
		self.mangaStore = mangaStore
		self.repositoryFactory = repositoryFactory
	}

	@discardableResult
	public func requestNotificationPermission() async -> Bool {
		let center = UNUserNotificationCenter.current()
		let settings = await center.notificationSettings()
		switch settings.authorizationStatus {
		case .authorized, .provisional, .ephemeral:
			return true
		case .notDetermined:
			return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
		case .denied:
			return false
		@unknown default:
			return false
		}
	}

	public func checkAllFavourites(notify: Bool = true) async -> [ChapterUpdateResult] {
		guard let entries = try? await favouritesStore.fetchLibraryEntries(categoryId: nil) else {
			return []
		}
		var updates: [ChapterUpdateResult] = []
		var seenMangaIds = Set<Int64>()

		for entry in entries {
			let manga = entry.manga
			guard seenMangaIds.insert(manga.id).inserted else { continue }
			guard !manga.sourceName.isEmpty, manga.sourceName != "LOCAL_EPUB" else { continue }

			if let update = await checkManga(manga, notify: notify) {
				updates.append(update)
			}
		}
		return updates
	}

	private func checkManga(_ manga: Manga, notify: Bool) async -> ChapterUpdateResult? {
		let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
		do {
			let existingChapters = try await chaptersStore.fetchChapters(mangaId: manga.id)
			let existingIds = Set(existingChapters.map(\.chapterId))
			let existingTrack = try await tracksStore.fetchTrack(mangaId: manga.id)

			let source = AnyMangaSource(name: manga.sourceName)
			let repo = try await repositoryFactory.resolveRepository(for: source)
			let refreshed = try await repo.getDetails(manga: manga)
			let remoteChapters = refreshed.chapters ?? []
			guard !remoteChapters.isEmpty else { return nil }

			try await mangaStore.upsertMangaWithTags(refreshed)
			try await chaptersStore.replaceDomainChapters(mangaId: manga.id, chapters: remoteChapters)

			let latestChapter = remoteChapters.max { lhs, rhs in
				if lhs.number != rhs.number { return lhs.number < rhs.number }
				return lhs.uploadDate < rhs.uploadDate
			} ?? remoteChapters.last!

			// First-time baseline check: store track without notifying
			if existingIds.isEmpty {
				try await tracksStore.upsertTrack(
					TrackRecord(
						mangaId: manga.id,
						lastChapterId: latestChapter.id,
						chaptersNew: existingTrack?.chaptersNew ?? 0,
						lastCheckTime: nowMs,
						lastChapterDate: latestChapter.uploadDate,
						lastResult: 1,
						lastError: nil
					)
				)
				return nil
			}

			let newChapters = remoteChapters.filter { !existingIds.contains($0.id) }
			if newChapters.isEmpty {
				try await tracksStore.upsertTrack(
					TrackRecord(
						mangaId: manga.id,
						lastChapterId: latestChapter.id,
						chaptersNew: existingTrack?.chaptersNew ?? 0,
						lastCheckTime: nowMs,
						lastChapterDate: latestChapter.uploadDate,
						lastResult: 1,
						lastError: nil
					)
				)
				return nil
			}

			let totalNew = (existingTrack?.chaptersNew ?? 0) + newChapters.count
			try await tracksStore.upsertTrack(
				TrackRecord(
					mangaId: manga.id,
					lastChapterId: latestChapter.id,
					chaptersNew: totalNew,
					lastCheckTime: nowMs,
					lastChapterDate: latestChapter.uploadDate,
					lastResult: 1,
					lastError: nil
				)
			)

			let summary = newChapters.prefix(3).map(\.shortDisplayTitle).joined(separator: ", ")
			try await tracksStore.insertTrackLog(
				TrackLogRecord(
					mangaId: manga.id,
					chapters: summary,
					createdAt: nowMs,
					unread: true
				)
			)

			if notify {
				await postLocalNotification(
					manga: refreshed,
					newCount: newChapters.count,
					latestTitle: latestChapter.shortDisplayTitle
				)
			}

			return ChapterUpdateResult(
				manga: refreshed,
				newChaptersCount: newChapters.count,
				latestChapterTitle: latestChapter.shortDisplayTitle
			)
		} catch {
			logger.warning("Update check failed for \(manga.title): \(error.localizedDescription)")
			return nil
		}
	}

	private func postLocalNotification(manga: Manga, newCount: Int, latestTitle: String) async {
		let center = UNUserNotificationCenter.current()
		let settings = await center.notificationSettings()
		guard settings.authorizationStatus == .authorized
			|| settings.authorizationStatus == .provisional
			|| settings.authorizationStatus == .ephemeral else {
			return
		}

		let content = UNMutableNotificationContent()
		content.title = manga.title
		content.body = newCount == 1
			? "\(latestTitle) tersedia"
			: "\(newCount) chapter baru tersedia (\(latestTitle))"
		content.sound = .default
		content.userInfo = ["mangaId": manga.id]

		let request = UNNotificationRequest(
			identifier: "chapter-update-\(manga.id)",
			content: content,
			trigger: nil
		)
		try? await center.add(request)
	}
}

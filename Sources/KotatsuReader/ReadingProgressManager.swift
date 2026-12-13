import Foundation
import KotatsuCore
import KotatsuDatabase

public actor ReadingProgressManager {
	private let historyStore: any HistoryStoreProtocol
	private let mangaStore: any MangaStoreProtocol
	private let settings: AppSettings
	private var debounceTask: Task<Void, Never>?
	private var pendingRecord: HistoryRecord?

	public init(
		historyStore: any HistoryStoreProtocol,
		mangaStore: any MangaStoreProtocol,
		settings: AppSettings
	) {
		self.historyStore = historyStore
		self.mangaStore = mangaStore
		self.settings = settings
	}

	public func scheduleSave(
		manga: Manga,
		chapterId: Int64,
		page: Int,
		totalPages: Int,
		chapterIndex: Int,
		totalChapters: Int,
		scroll: Float = 0
	) {
		guard !settings.isIncognitoModeEnabled, !manga.isNsfw || !settings.isIncognitoModeEnabled else {
			return
		}
		guard page >= 0, totalPages > 0, totalChapters > 0 else { return }

		let chapterProgress = Float(page + 1) / Float(totalPages)
		let overallPercent = min(
			1.0,
			max(0.0, (Float(max(0, chapterIndex)) + chapterProgress) / Float(totalChapters))
		)
		let nowMs = Int64(Date().timeIntervalSince1970 * 1000)

		pendingRecord = HistoryRecord(
			mangaId: manga.id,
			createdAt: nowMs,
			updatedAt: nowMs,
			chapterId: chapterId,
			page: page,
			scroll: scroll,
			percent: overallPercent,
			deletedAt: 0,
			chapters: totalChapters
		)

		debounceTask?.cancel()
		debounceTask = Task {
			try? await Task.sleep(nanoseconds: 1_500_000_000)
			if !Task.isCancelled {
				await flush(manga: manga)
			}
		}
	}

	public func flush(manga: Manga) async {
		debounceTask?.cancel()
		debounceTask = nil
		guard let record = pendingRecord else { return }
		pendingRecord = nil
		do {
			let existing = try await historyStore.find(mangaId: manga.id)
			var toSave = record
			if let existing {
				toSave.createdAt = existing.createdAt
			}
			try await mangaStore.upsertMangaWithTags(manga)
			try await historyStore.upsert(toSave)
		} catch {
			// Non-fatal persistence error; next flush will retry
		}
	}
}

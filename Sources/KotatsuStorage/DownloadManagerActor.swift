import Foundation
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork
import KotatsuParsers

public actor DownloadManagerActor: BackgroundDownloadEventHandling {
	private struct JobKey: Hashable {
		let mangaId: Int64
		let chapterId: Int64
	}

	private let downloadStore: any DownloadStoreProtocol
	private let mangaStore: any MangaStoreProtocol
	private let localIndexStore: (any LocalIndexStoreProtocol)?
	private let backgroundTaskStore: (any BackgroundDownloadTaskStoreProtocol)?
	private let backgroundCoordinator: BackgroundDownloadCoordinator?
	private let storageManager: OfflineStorageManager
	private let repositoryFactory: MangaRepositoryFactory
	private let httpClient: any HTTPClientProtocol
	private let chapterSemaphore = AsyncSemaphore(value: 2)
	private let pageConcurrencyLimit = 3
	private var activeTasks: [JobKey: Task<Void, Never>] = [:]
	private var pausedKeys: Set<JobKey> = []
	private let logger = AppLogger(subsystem: .storage, category: "DownloadManager")

	public init(
		downloadStore: any DownloadStoreProtocol,
		mangaStore: any MangaStoreProtocol,
		localIndexStore: (any LocalIndexStoreProtocol)? = nil,
		backgroundTaskStore: (any BackgroundDownloadTaskStoreProtocol)? = nil,
		backgroundCoordinator: BackgroundDownloadCoordinator? = nil,
		storageManager: OfflineStorageManager,
		repositoryFactory: MangaRepositoryFactory,
		httpClient: any HTTPClientProtocol
	) {
		self.downloadStore = downloadStore
		self.mangaStore = mangaStore
		self.localIndexStore = localIndexStore
		self.backgroundTaskStore = backgroundTaskStore
		self.backgroundCoordinator = backgroundCoordinator
		self.storageManager = storageManager
		self.repositoryFactory = repositoryFactory
		self.httpClient = httpClient
	}

	/// Idempotent startup reconciliation:
	/// - Preserves any chapter with active in-memory or `URLSession` background tasks.
	/// - Transitions interrupted `.downloading`/`.queued` jobs without live tasks to `.paused`.
	/// - Marks `.completed` jobs with missing/corrupt files as `.failed`.
	/// - Audits and cleans orphan permanent/temp directories without touching valid files.
	public func reconcileOnStartup() async {
		backgroundCoordinator?.attachEventHandler(self)
		guard let records = try? await downloadStore.fetchAll() else { return }
		let liveBgTaskIds = await backgroundCoordinator?.activeTaskIdentifiers() ?? []
		let liveBgRecords = (try? await backgroundTaskStore?.fetchAll()) ?? []
		let liveBgChapterKeys = Set(
			liveBgRecords
				.filter { liveBgTaskIds.contains($0.taskIdentifier) }
				.map { "\($0.mangaId):\($0.chapterId)" }
		)

		let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
		var completedKeys: Set<String> = []
		var activeOrPausedKeys: Set<String> = []

		for var record in records {
			let key = JobKey(mangaId: record.mangaId, chapterId: record.chapterId)
			let keyStr = "\(record.mangaId):\(record.chapterId)"
			let hasLiveTask = activeTasks[key] != nil || liveBgChapterKeys.contains(keyStr)

			switch record.downloadStatus {
			case .downloading, .queued:
				activeOrPausedKeys.insert(keyStr)
				if !hasLiveTask {
					record.status = DownloadStatus.paused.rawValue
					record.errorMessage = "Interrupted when app closed"
					record.updatedAt = nowMs
					try? await downloadStore.upsert(record)
				}
			case .paused:
				activeOrPausedKeys.insert(keyStr)
			case .completed:
				let valid = await storageManager.isChapterCompleteAndValid(mangaId: record.mangaId, chapterId: record.chapterId)
				if valid {
					completedKeys.insert(keyStr)
				} else {
					record.status = DownloadStatus.failed.rawValue
					record.errorMessage = "Offline files missing or corrupt"
					record.updatedAt = nowMs
					try? await downloadStore.upsert(record)
				}
			case .failed, .cancelled:
				break
			}
		}

		// Clean orphan background task mappings whose URLSessionTask no longer exists
		for bgRecord in liveBgRecords where !liveBgTaskIds.contains(bgRecord.taskIdentifier) {
			try? await backgroundTaskStore?.delete(taskIdentifier: bgRecord.taskIdentifier)
		}

		await storageManager.auditAndRepairIntegrity(
			completedKeys: completedKeys,
			activeOrPausedKeys: activeOrPausedKeys
		)
	}

	public func enqueueBackgroundChapter(manga: Manga, chapter: MangaChapter) async throws {
		guard let backgroundCoordinator else {
			try await enqueue(manga: manga, chapters: [chapter])
			return
		}
		let key = JobKey(mangaId: manga.id, chapterId: chapter.id)
		if activeTasks[key] != nil {
			return
		}
		let existingTasks = (try? await backgroundTaskStore?.fetchForChapter(mangaId: manga.id, chapterId: chapter.id)) ?? []
		let liveIds = await backgroundCoordinator.activeTaskIdentifiers()
		if existingTasks.contains(where: { liveIds.contains($0.taskIdentifier) }) {
			return
		}
		if await storageManager.isChapterCompleteAndValid(mangaId: manga.id, chapterId: chapter.id) {
			return
		}

		try await mangaStore.upsertMangaWithTags(manga)
		let source = AnyMangaSource(name: manga.sourceName)
		let repo = try await repositoryFactory.resolveRepository(for: source)
		let pages = try await repo.getPages(chapter: chapter)
		guard !pages.isEmpty else {
			throw AppError.parser(sourceName: manga.sourceName, message: "Chapter has no pages to download.")
		}

		let tempDir = await storageManager.tempDirectory(mangaId: manga.id, chapterId: chapter.id)
		try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

		var record = DownloadChapterRecord(
			mangaId: manga.id,
			chapterId: chapter.id,
			chapterName: chapter.title ?? "Chapter \(chapter.number)",
			sourceName: manga.sourceName,
			status: DownloadStatus.downloading.rawValue,
			totalPages: pages.count
		)
		try await downloadStore.upsert(record)

		for (idx, page) in pages.enumerated() {
			let rawURL = try await repo.getPageUrl(page: page)
			guard let url = URL(string: rawURL) else {
				throw AppError.parser(sourceName: manga.sourceName, message: "Invalid page URL: \(rawURL)")
			}
			var request = URLRequest(url: url)
			CommonHeadersInterceptor().apply(to: &request, sourceName: manga.sourceName)
			_ = try await backgroundCoordinator.enqueuePageTask(
				request: request,
				mangaId: manga.id,
				chapterId: chapter.id,
				pageIndex: idx,
				pageId: page.id,
				sourceName: manga.sourceName,
				attempt: 1
			)
		}
	}

	public func handleBackgroundPageCompleted(
		taskIdentifier: Int,
		stagedFileURL: URL,
		httpStatusCode: Int?,
		headers: [String: String]
	) async {
		defer { try? FileManager.default.removeItem(at: stagedFileURL) }
		guard let bgRecord = try? await backgroundTaskStore?.find(taskIdentifier: taskIdentifier) else {
			return
		}

		do {
			if let status = httpStatusCode, !(200...399).contains(status) {
				throw AppError.network(underlying: "HTTP \(status)", statusCode: status)
			}
			guard OfflineStorageManager.validateImageContentType(headers) else {
				throw AppError.storage(message: "Invalid image Content-Type")
			}
			let data = try Data(contentsOf: stagedFileURL)
			guard OfflineStorageManager.validateImageData(data) else {
				throw AppError.storage(message: "Corrupt image data from background download")
			}

			let tempDir = await storageManager.tempDirectory(mangaId: bgRecord.mangaId, chapterId: bgRecord.chapterId)
			try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
			let targetURL = tempDir.appendingPathComponent(
				OfflineStorageManager.deterministicFilename(index: bgRecord.pageIndex),
				isDirectory: false
			)
			try data.write(to: targetURL, options: [.atomic])
			try? await backgroundTaskStore?.delete(taskIdentifier: taskIdentifier)

			try await finalizeBackgroundChapterIfComplete(
				mangaId: bgRecord.mangaId,
				chapterId: bgRecord.chapterId,
				sourceName: bgRecord.sourceName
			)
		} catch {
			await handleBackgroundTaskFailed(taskIdentifier: taskIdentifier, error: error)
		}
	}

	public func handleBackgroundTaskFailed(taskIdentifier: Int, error: Error) async {
		guard let bgRecord = try? await backgroundTaskStore?.find(taskIdentifier: taskIdentifier) else {
			return
		}
		if (error as? URLError)?.code == .cancelled {
			try? await backgroundTaskStore?.delete(taskIdentifier: taskIdentifier)
			return
		}

		if bgRecord.attempt < 3, let url = URL(string: bgRecord.remoteURL), let backgroundCoordinator {
			try? await backgroundTaskStore?.delete(taskIdentifier: taskIdentifier)
			var request = URLRequest(url: url)
			CommonHeadersInterceptor().apply(to: &request, sourceName: bgRecord.sourceName)
			_ = try? await backgroundCoordinator.enqueuePageTask(
				request: request,
				mangaId: bgRecord.mangaId,
				chapterId: bgRecord.chapterId,
				pageIndex: bgRecord.pageIndex,
				pageId: bgRecord.pageId,
				sourceName: bgRecord.sourceName,
				attempt: bgRecord.attempt + 1
			)
			return
		}

		try? await backgroundTaskStore?.deleteForChapter(mangaId: bgRecord.mangaId, chapterId: bgRecord.chapterId)
		await backgroundCoordinator?.cancelChapterTasks(mangaId: bgRecord.mangaId, chapterId: bgRecord.chapterId)
		await storageManager.cleanupTemp(mangaId: bgRecord.mangaId, chapterId: bgRecord.chapterId)
		if var record = try? await downloadStore.find(mangaId: bgRecord.mangaId, chapterId: bgRecord.chapterId) {
			record.status = DownloadStatus.failed.rawValue
			record.errorMessage = error.localizedDescription
			record.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
			try? await downloadStore.upsert(record)
		}
	}

	private func finalizeBackgroundChapterIfComplete(
		mangaId: Int64,
		chapterId: Int64,
		sourceName: String
	) async throws {
		guard var record = try await downloadStore.find(mangaId: mangaId, chapterId: chapterId),
		      record.totalPages > 0 else {
			return
		}
		let tempDir = await storageManager.tempDirectory(mangaId: mangaId, chapterId: chapterId)
		var entries: [OfflinePageEntry] = []
		for idx in 0..<record.totalPages {
			let filename = OfflineStorageManager.deterministicFilename(index: idx)
			let fileURL = tempDir.appendingPathComponent(filename, isDirectory: false)
			if let data = try? Data(contentsOf: fileURL), OfflineStorageManager.validateImageData(data) {
				entries.append(
					OfflinePageEntry(
						index: idx,
						pageId: Int64(idx),
						filename: filename,
						byteSize: Int64(data.count),
						sha256: OfflineStorageManager.sha256Hex(data)
					)
				)
			}
		}

		record.downloadedPages = entries.count
		record.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)

		if entries.count == record.totalPages {
			let manifest = OfflineChapterManifest(
				mangaId: mangaId,
				chapterId: chapterId,
				sourceName: sourceName,
				pages: entries
			)
			let (permPath, totalBytes) = try await storageManager.commitTempChapter(
				mangaId: mangaId,
				chapterId: chapterId,
				manifest: manifest
			)
			record.status = DownloadStatus.completed.rawValue
			record.byteSize = totalBytes
			record.directoryPath = permPath
			record.errorMessage = nil
			try await downloadStore.upsert(record)
			let mangaDirPath = await storageManager.offlineRootURL.appendingPathComponent(String(mangaId)).path
			try? await localIndexStore?.upsert(mangaId: mangaId, path: mangaDirPath)
		} else {
			try await downloadStore.upsert(record)
		}
	}

	public nonisolated func observeDownloads() -> AsyncThrowingStream<[DownloadChapterRecord], Error> {
		downloadStore.observeAll()
	}

	public func enqueue(manga: Manga, chapters: [MangaChapter]) async throws {
		try await mangaStore.upsertMangaWithTags(manga)
		for chapter in chapters {
			let key = JobKey(mangaId: manga.id, chapterId: chapter.id)
			if activeTasks[key] != nil {
				continue
			}
			if await storageManager.isChapterCompleteAndValid(mangaId: manga.id, chapterId: chapter.id) {
				continue
			}
			pausedKeys.remove(key)
			let record = DownloadChapterRecord(
				mangaId: manga.id,
				chapterId: chapter.id,
				chapterName: chapter.title ?? "Chapter \(chapter.number)",
				sourceName: manga.sourceName,
				status: DownloadStatus.queued.rawValue
			)
			try await downloadStore.upsert(record)
			startJob(key: key, chapter: chapter, sourceName: manga.sourceName)
		}
	}

	public func pause(mangaId: Int64, chapterId: Int64) async throws {
		let key = JobKey(mangaId: mangaId, chapterId: chapterId)
		pausedKeys.insert(key)
		activeTasks[key]?.cancel()
		activeTasks.removeValue(forKey: key)
		await backgroundCoordinator?.cancelChapterTasks(mangaId: mangaId, chapterId: chapterId)
		if var existing = try await downloadStore.find(mangaId: mangaId, chapterId: chapterId) {
			existing.status = DownloadStatus.paused.rawValue
			existing.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
			try await downloadStore.upsert(existing)
		}
	}

	public func resume(manga: Manga, chapter: MangaChapter) async throws {
		let key = JobKey(mangaId: manga.id, chapterId: chapter.id)
		pausedKeys.remove(key)
		try await enqueue(manga: manga, chapters: [chapter])
	}

	public func cancel(mangaId: Int64, chapterId: Int64) async throws {
		let key = JobKey(mangaId: mangaId, chapterId: chapterId)
		pausedKeys.remove(key)
		activeTasks[key]?.cancel()
		activeTasks.removeValue(forKey: key)
		await backgroundCoordinator?.cancelChapterTasks(mangaId: mangaId, chapterId: chapterId)
		await storageManager.cleanupTemp(mangaId: mangaId, chapterId: chapterId)
		if var existing = try await downloadStore.find(mangaId: mangaId, chapterId: chapterId) {
			existing.status = DownloadStatus.cancelled.rawValue
			existing.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
			try await downloadStore.upsert(existing)
		}
	}

	public func deleteChapter(mangaId: Int64, chapterId: Int64) async throws {
		let key = JobKey(mangaId: mangaId, chapterId: chapterId)
		activeTasks[key]?.cancel()
		activeTasks.removeValue(forKey: key)
		try await storageManager.deleteChapter(mangaId: mangaId, chapterId: chapterId)
		try await downloadStore.deleteChapter(mangaId: mangaId, chapterId: chapterId)
		let remaining = try await downloadStore.fetchForManga(mangaId: mangaId)
		if remaining.allSatisfy({ $0.downloadStatus != .completed }) {
			try? await localIndexStore?.delete(mangaId: mangaId)
		}
	}

	public func deleteManga(mangaId: Int64) async throws {
		for (key, task) in activeTasks where key.mangaId == mangaId {
			task.cancel()
			activeTasks.removeValue(forKey: key)
		}
		try await storageManager.deleteManga(mangaId: mangaId)
		try await downloadStore.deleteForManga(mangaId: mangaId)
		try? await localIndexStore?.delete(mangaId: mangaId)
	}

	public func deleteAll() async throws {
		for task in activeTasks.values {
			task.cancel()
		}
		activeTasks.removeAll()
		await backgroundCoordinator?.cancelAllTasks()
		try await storageManager.deleteAll()
		try await downloadStore.deleteAll()
		try? await localIndexStore?.deleteAll()
	}

	private func startJob(key: JobKey, chapter: MangaChapter, sourceName: String) {
		guard activeTasks[key] == nil else { return }
		let task = Task {
			await chapterSemaphore.withPermit {
				await runDownloadPipeline(key: key, chapter: chapter, sourceName: sourceName)
			}
		}
		activeTasks[key] = task
	}

	private func runDownloadPipeline(key: JobKey, chapter: MangaChapter, sourceName: String) async {
		defer { activeTasks.removeValue(forKey: key) }

		do {
			if Task.isCancelled || pausedKeys.contains(key) { return }

			var record = try await downloadStore.find(mangaId: key.mangaId, chapterId: key.chapterId)
				?? DownloadChapterRecord(
					mangaId: key.mangaId,
					chapterId: key.chapterId,
					chapterName: chapter.title ?? "Chapter \(chapter.number)",
					sourceName: sourceName
				)
			record.status = DownloadStatus.downloading.rawValue
			record.errorMessage = nil
			record.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
			try await downloadStore.upsert(record)

			let source = AnyMangaSource(name: sourceName)
			let repo = try await repositoryFactory.resolveRepository(for: source)
			let pages = try await repo.getPages(chapter: chapter)
			guard !pages.isEmpty else {
				throw AppError.parser(sourceName: sourceName, message: "Chapter has no pages to download.")
			}

			record.totalPages = pages.count
			try await downloadStore.upsert(record)

			let tempDir = await storageManager.tempDirectory(mangaId: key.mangaId, chapterId: key.chapterId)
			try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

			let pageSemaphore = AsyncSemaphore(value: pageConcurrencyLimit)
			var entriesByIndex: [Int: OfflinePageEntry] = [:]
			var completedCount = 0

			try await withThrowingTaskGroup(of: OfflinePageEntry.self) { group in
				for (idx, page) in pages.enumerated() {
					group.addTask {
						try await pageSemaphore.withPermit {
							try Task.checkCancellation()
							let filename = OfflineStorageManager.deterministicFilename(index: idx)
							let targetURL = tempDir.appendingPathComponent(filename, isDirectory: false)

							// Skip re-downloading if valid page already exists in tempDir (resume support)
							if let existingData = try? Data(contentsOf: targetURL),
							   OfflineStorageManager.validateImageData(existingData) {
								return OfflinePageEntry(
									index: idx,
									pageId: page.id,
									filename: filename,
									byteSize: Int64(existingData.count),
									sha256: OfflineStorageManager.sha256Hex(existingData)
								)
							}

							let rawURL = try await repo.getPageUrl(page: page)
							guard let url = URL(string: rawURL) else {
								throw AppError.parser(sourceName: sourceName, message: "Invalid page URL: \(rawURL)")
							}

							let data = try await self.downloadPageWithRetry(url: url, sourceName: sourceName)
							guard OfflineStorageManager.validateImageData(data) else {
								throw AppError.storage(message: "Downloaded page \(idx + 1) is corrupt or not a valid image.")
							}
							try data.write(to: targetURL, options: [.atomic])
							return OfflinePageEntry(
								index: idx,
								pageId: page.id,
								filename: filename,
								byteSize: Int64(data.count),
								sha256: OfflineStorageManager.sha256Hex(data)
							)
						}
					}
				}

				for try await entry in group {
					if Task.isCancelled || pausedKeys.contains(key) {
						group.cancelAll()
						throw AppError.cancelled
					}
					entriesByIndex[entry.index] = entry
					completedCount += 1
					record.downloadedPages = completedCount
					record.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
					try await downloadStore.upsert(record)
				}
			}

			guard entriesByIndex.count == pages.count else {
				throw AppError.storage(message: "Incomplete chapter download (\(entriesByIndex.count)/\(pages.count)).")
			}

			let orderedEntries = (0..<pages.count).compactMap { entriesByIndex[$0] }
			let manifest = OfflineChapterManifest(
				mangaId: key.mangaId,
				chapterId: key.chapterId,
				sourceName: sourceName,
				pages: orderedEntries
			)
			let (permPath, totalBytes) = try await storageManager.commitTempChapter(
				mangaId: key.mangaId,
				chapterId: key.chapterId,
				manifest: manifest
			)

			record.status = DownloadStatus.completed.rawValue
			record.downloadedPages = pages.count
			record.byteSize = totalBytes
			record.directoryPath = permPath
			record.errorMessage = nil
			record.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
			try await downloadStore.upsert(record)
			let mangaDirPath = await storageManager.offlineRootURL.appendingPathComponent(String(key.mangaId)).path
			try? await localIndexStore?.upsert(mangaId: key.mangaId, path: mangaDirPath)
		} catch is CancellationError {
			if !pausedKeys.contains(key) {
				await storageManager.cleanupTemp(mangaId: key.mangaId, chapterId: key.chapterId)
			}
		} catch AppError.cancelled {
			if !pausedKeys.contains(key) {
				await storageManager.cleanupTemp(mangaId: key.mangaId, chapterId: key.chapterId)
			}
		} catch {
			logger.error("Download failed for chapter \(key.chapterId)", error: error)
			await storageManager.cleanupTemp(mangaId: key.mangaId, chapterId: key.chapterId)
			if var existing = try? await downloadStore.find(mangaId: key.mangaId, chapterId: key.chapterId) {
				existing.status = DownloadStatus.failed.rawValue
				existing.errorMessage = error.localizedDescription
				existing.updatedAt = Int64(Date().timeIntervalSince1970 * 1000)
				try? await downloadStore.upsert(existing)
			}
		}
	}

	private func downloadPageWithRetry(url: URL, sourceName: String, maxAttempts: Int = 3) async throws -> Data {
		var lastError: Error?
		for attempt in 1...maxAttempts {
			try Task.checkCancellation()
			do {
				let response = try await httpClient.get(
					url,
					queryItems: [],
					headers: ["Accept": "image/avif,image/webp,image/apng,image/*,*/*;q=0.8"],
					sourceName: sourceName
				)
				guard OfflineStorageManager.validateImageContentType(response.headers) else {
					throw AppError.storage(message: "Unexpected non-image Content-Type from \(url.host ?? "source")")
				}
				return response.data
			} catch {
				lastError = error
				if attempt < maxAttempts {
					try await Task.sleep(nanoseconds: UInt64(attempt) * 500_000_000)
				}
			}
		}
		throw lastError ?? AppError.network(underlying: "Page download failed", statusCode: nil)
	}
}

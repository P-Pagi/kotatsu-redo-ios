import XCTest
import UIKit
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuNetwork
@testable import KotatsuParsers
@testable import KotatsuStorage
@testable import KotatsuReader

final class Phase5_1BackgroundTests: XCTestCase {
	private final class MockBgTask: BackgroundSessionTaskProtocol, @unchecked Sendable {
		let taskIdentifier: Int
		private(set) var resumed = false
		private(set) var cancelled = false

		init(id: Int) {
			self.taskIdentifier = id
		}

		func resume() { resumed = true }
		func cancel() { cancelled = true }
	}

	private final class MockBgSession: BackgroundSessionProtocol, @unchecked Sendable {
		private let lock = NSLock()
		private var nextId = 100
		private(set) var tasks: [MockBgTask] = []

		func makeDownloadTask(with request: URLRequest) -> any BackgroundSessionTaskProtocol {
			lock.lock()
			defer { lock.unlock() }
			let task = MockBgTask(id: nextId)
			nextId += 1
			tasks.append(task)
			return task
		}

		func fetchAllTasks() async -> [any BackgroundSessionTaskProtocol] {
			lock.lock()
			defer { lock.unlock() }
			return tasks.filter { !$0.cancelled }
		}
	}

	private struct BgFixtureParser: MangaParserProtocol {
		let source = AnyMangaSource(name: "BG_FIX", title: "BG Fixture")
		let domains = ["bg.fixture"]
		let sortOrders: Set<KotatsuCore.SortOrder> = [.popularity]
		let filterCapabilities = MangaListFilterCapabilities()
		let pages: [MangaPage]

		func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga] { [] }
		func getDetails(manga: Manga) async throws -> Manga { manga }
		func getPages(chapter: MangaChapter) async throws -> [MangaPage] { pages }
	}

	func testBackgroundTaskMappingDuplicatePreventionAndCompletion() async throws {
		let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("p51-bg-\(UUID().uuidString)")
		defer { try? FileManager.default.removeItem(at: tempRoot) }

		let db = try MangaDatabase(storageMode: .inMemory(name: "p51-bg-\(UUID().uuidString)"))
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "p51-bg-c-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let downloadStore = GRDBDownloadStore(database: db)
		let bgTaskStore = GRDBBackgroundDownloadTaskStore(database: db)
		let localIndexStore = GRDBLocalIndexStore(database: db)

		let storageManager = OfflineStorageManager(
			offlineRootURL: tempRoot.appendingPathComponent("OfflineManga", isDirectory: true),
			tempRootURL: tempRoot.appendingPathComponent("DownloadTemp", isDirectory: true)
		)
		let mockSession = MockBgSession()
		let coordinator = BackgroundDownloadCoordinator(
			taskStore: bgTaskStore,
			stagingDirectory: tempRoot.appendingPathComponent("Staging", isDirectory: true),
			sessionAdapter: mockSession
		)

		let ch1 = MangaChapter(id: 901, title: "Ch 1", number: 1, url: "/c1", sourceName: "BG_FIX")
		let manga = Manga(id: 900, title: "BG Manga", url: "/m/900", publicUrl: "https://bg.fixture/900", chapters: [ch1], sourceName: "BG_FIX")
		let pages = [
			MangaPage(id: 1, url: "https://bg.fixture/1.png", sourceName: "BG_FIX"),
			MangaPage(id: 2, url: "https://bg.fixture/2.png", sourceName: "BG_FIX"),
		]
		let registry = ParserRegistryActor()
		await registry.register(BgFixtureParser(pages: pages))

		let stubHTTP = StubHTTPClient()
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: stubHTTP,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let manager = DownloadManagerActor(
			downloadStore: downloadStore,
			mangaStore: mangaStore,
			localIndexStore: localIndexStore,
			backgroundTaskStore: bgTaskStore,
			backgroundCoordinator: coordinator,
			storageManager: storageManager,
			repositoryFactory: factory,
			httpClient: stubHTTP
		)
		coordinator.attachEventHandler(manager)

		try await manager.enqueueBackgroundChapter(manga: manga, chapter: ch1)
		// Second enqueue while active must be a no-op (no duplicate tasks)
		try await manager.enqueueBackgroundChapter(manga: manga, chapter: ch1)
		let mapped = try await bgTaskStore.fetchForChapter(mangaId: 900, chapterId: 901)
		XCTAssertEqual(mapped.count, 2)

		// Duplicate page task enqueue must reuse existing live task identifier
		let duplicateTaskId = try await coordinator.enqueuePageTask(
			request: URLRequest(url: URL(string: "https://bg.fixture/1.png")!),
			mangaId: 900,
			chapterId: 901,
			pageIndex: 0,
			pageId: 1,
			sourceName: "BG_FIX"
		)
		XCTAssertEqual(duplicateTaskId, mapped[0].taskIdentifier)

		// Startup reconciliation while background tasks are live must keep status `.downloading`
		await manager.reconcileOnStartup()
		let duringLive = try await downloadStore.find(mangaId: 900, chapterId: 901)
		XCTAssertEqual(duringLive?.downloadStatus, .downloading)

		// Simulate background completion for both pages
		let pngData = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20)).pngData { _ in }
		for bg in mapped {
			let staged = tempRoot.appendingPathComponent("staged_\(bg.taskIdentifier).png")
			try pngData.write(to: staged)
			await manager.handleBackgroundPageCompleted(
				taskIdentifier: bg.taskIdentifier,
				stagedFileURL: staged,
				httpStatusCode: 200,
				headers: ["Content-Type": "image/png"]
			)
		}

		let completed = try await downloadStore.find(mangaId: 900, chapterId: 901)
		XCTAssertEqual(completed?.downloadStatus, .completed)
		XCTAssertEqual(completed?.downloadedPages, 2)
		let localIndex = try await localIndexStore.find(mangaId: 900)
		XCTAssertNotNil(localIndex)

		// Offline reader reads without network
		let readerRepo = ReaderPageRepository(repositoryFactory: factory, offlineStore: storageManager)
		let offlinePages = try await readerRepo.fetchPages(for: ch1, mangaId: 900)
		XCTAssertEqual(offlinePages.count, 2)
		XCTAssertTrue(offlinePages[0].resolvedURL?.isFileURL == true)
	}

	func testBackgroundRetryCancellationAndIdempotentIntegrityAudit() async throws {
		let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("p51-int-\(UUID().uuidString)")
		defer { try? FileManager.default.removeItem(at: tempRoot) }

		let db = try MangaDatabase(storageMode: .inMemory(name: "p51-int-\(UUID().uuidString)"))
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "p51-int-c-\(UUID().uuidString)"))
		let mangaStore = GRDBMangaStore(database: db)
		let downloadStore = GRDBDownloadStore(database: db)
		let bgTaskStore = GRDBBackgroundDownloadTaskStore(database: db)
		let localIndexStore = GRDBLocalIndexStore(database: db)

		let storageManager = OfflineStorageManager(
			offlineRootURL: tempRoot.appendingPathComponent("OfflineManga", isDirectory: true),
			tempRootURL: tempRoot.appendingPathComponent("DownloadTemp", isDirectory: true)
		)
		let mockSession = MockBgSession()
		let coordinator = BackgroundDownloadCoordinator(
			taskStore: bgTaskStore,
			stagingDirectory: tempRoot.appendingPathComponent("Staging", isDirectory: true),
			sessionAdapter: mockSession
		)

		let manga = Manga(id: 950, title: "Int", url: "/950", publicUrl: "https://bg.fixture/950", sourceName: "BG_FIX")
		try await mangaStore.upsertMangaWithTags(manga)
		try await downloadStore.upsert(
			DownloadChapterRecord(mangaId: 950, chapterId: 951, chapterName: "Ch 1", sourceName: "BG_FIX", status: DownloadStatus.downloading.rawValue, totalPages: 1)
		)

		let taskId = try await coordinator.enqueuePageTask(
			request: URLRequest(url: URL(string: "https://bg.fixture/1.png")!),
			mangaId: 950,
			chapterId: 951,
			pageIndex: 0,
			pageId: 1,
			sourceName: "BG_FIX",
			attempt: 1
		)

		let registry = ParserRegistryActor()
		let stubHTTP = StubHTTPClient()
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: stubHTTP,
			probeRecorder: SourceProbeRecorder(store: GRDBCommunityStatsStore(database: commDB))
		)
		let manager = DownloadManagerActor(
			downloadStore: downloadStore,
			mangaStore: mangaStore,
			localIndexStore: localIndexStore,
			backgroundTaskStore: bgTaskStore,
			backgroundCoordinator: coordinator,
			storageManager: storageManager,
			repositoryFactory: factory,
			httpClient: stubHTTP
		)

		// Failure on attempt 1 schedules retry (attempt 2)
		await manager.handleBackgroundTaskFailed(taskIdentifier: taskId, error: AppError.network(underlying: "Timeout", statusCode: 504))
		let retried = try await bgTaskStore.fetchForChapter(mangaId: 950, chapterId: 951)
		XCTAssertEqual(retried.count, 1)
		XCTAssertEqual(retried.first?.attempt, 2)

		// Pause cancels live background tasks and sets status `.paused`
		try await manager.pause(mangaId: 950, chapterId: 951)
		let pausedRec = try await downloadStore.find(mangaId: 950, chapterId: 951)
		XCTAssertEqual(pausedRec?.downloadStatus, .paused)
		let afterPauseBg = try await bgTaskStore.fetchForChapter(mangaId: 950, chapterId: 951)
		XCTAssertTrue(afterPauseBg.isEmpty)

		// Cancel cleans up task mapping and temp files
		try await manager.cancel(mangaId: 950, chapterId: 951)
		let afterCancel = try await bgTaskStore.fetchForChapter(mangaId: 950, chapterId: 951)
		XCTAssertTrue(afterCancel.isEmpty)

		// Orphan directory without metadata is removed by reconcileOnStartup (idempotent)
		let orphanDir = await storageManager.permanentDirectory(mangaId: 950, chapterId: 999)
		try FileManager.default.createDirectory(at: orphanDir, withIntermediateDirectories: true)
		await manager.reconcileOnStartup()
		await manager.reconcileOnStartup()
		XCTAssertFalse(FileManager.default.fileExists(atPath: orphanDir.path))
	}
}

import Foundation
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork
import KotatsuStorage
import KotatsuParsers
import KotatsuReader
import KotatsuIntegrations

@MainActor
public final class AppContainer {
	public let configuration: AppConfiguration
	public let settings: AppSettings
	public let mangaDatabase: MangaDatabase
	public let communityDatabase: CommunityDatabase

	public let mangaStore: any MangaStoreProtocol
	public let chaptersStore: any ChaptersStoreProtocol
	public let sourcesStore: any SourcesStoreProtocol
	public let favouritesStore: any FavouritesStoreProtocol
	public let historyStore: any HistoryStoreProtocol
	public let bookmarksStore: any BookmarksStoreProtocol
	public let mangaPrefsStore: any MangaPrefsStoreProtocol
	public let readerMangaPrefsStore: any ReaderMangaPrefsStoreProtocol
	public let textHighlightStore: any TextHighlightStoreProtocol
	public let eraseMaskStore: any EraseMaskStoreProtocol
	public let downloadStore: any DownloadStoreProtocol
	public let backgroundTaskStore: any BackgroundDownloadTaskStoreProtocol
	public let localIndexStore: any LocalIndexStoreProtocol
	public let communityStore: any CommunityStoreProtocol
	public let communityStatsStore: any CommunityStatsStoreProtocol

	public let httpClient: any HTTPClientProtocol
	public let imageLoader: any ImageLoading
	public let localStorageManager: any LocalStorageManaging
	public let offlineStorageManager: OfflineStorageManager
	public let backgroundDownloadCoordinator: BackgroundDownloadCoordinator
	public let downloadManager: DownloadManagerActor
	public let loaderContext: any MangaLoaderContextProtocol
	public let parserRegistry: ParserRegistryActor
	public let sourcesRepository: MangaSourcesRepository
	public let probeRecorder: SourceProbeRecorder
	public let mirrorSwitcher: MirrorSwitcher
	public let repositoryFactory: MangaRepositoryFactory
	public let crossSourceSearchService: CrossSourceSearchService
	public let mangaDetailsService: MangaDetailsService
	public let readerPageRepository: any ReaderPageRepositoryProtocol
	public let pagePreloader: PagePreloader
	public let readerDescriptor: any ReaderEngineDescriptor
	public let epubImportService: EPUBImportService
	public let backupService: any BackupServiceProtocol
	public let tracksStore: any TracksStoreProtocol
	public let chapterUpdateChecker: ChapterUpdateChecker

	public let appState: AppState
	public let router: AppRouter
	public let errorCoordinator: ErrorResolutionCoordinator

	private let logger = AppLogger(subsystem: .core, category: "AppContainer")

	public init(
		configuration: AppConfiguration = AppConfiguration(),
		userDefaults: UserDefaults? = nil,
		inMemoryDatabase: Bool = false
	) throws {
		self.configuration = configuration
		let hasAppGroup = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: configuration.appGroupIdentifier) != nil
		let suiteDefaults: UserDefaults
		if let userDefaults {
			suiteDefaults = userDefaults
		} else if hasAppGroup, let groupDefaults = UserDefaults(suiteName: configuration.appGroupIdentifier) {
			suiteDefaults = groupDefaults
		} else {
			suiteDefaults = .standard
		}
		let settings = AppSettings(userDefaults: suiteDefaults)
		self.settings = settings

		let mangaMode: DatabaseStorageMode = inMemoryDatabase
			? .inMemory(name: "kotatsu-test-\(UUID().uuidString)")
			: .file(configuration.mangaDatabaseURL)
		let communityMode: DatabaseStorageMode = inMemoryDatabase
			? .inMemory(name: "community-test-\(UUID().uuidString)")
			: .file(configuration.communityDatabaseURL)

		let mangaDB = try MangaDatabase(storageMode: mangaMode)
		let communityDB = try CommunityDatabase(storageMode: communityMode)
		self.mangaDatabase = mangaDB
		self.communityDatabase = communityDB

		let mangaStore = GRDBMangaStore(database: mangaDB)
		self.mangaStore = mangaStore
		let chaptersStore = GRDBChaptersStore(database: mangaDB)
		self.chaptersStore = chaptersStore
		let sourcesStore = GRDBSourcesStore(database: mangaDB)
		self.sourcesStore = sourcesStore
		let favouritesStore = GRDBFavouritesStore(database: mangaDB)
		self.favouritesStore = favouritesStore
		let historyStore = GRDBHistoryStore(database: mangaDB)
		self.historyStore = historyStore
		let bookmarksStore = GRDBBookmarksStore(database: mangaDB)
		self.bookmarksStore = bookmarksStore
		let mangaPrefsStore = GRDBMangaPrefsStore(database: mangaDB)
		self.mangaPrefsStore = mangaPrefsStore
		let readerMangaPrefsStore = GRDBReaderMangaPrefsStore(database: mangaDB)
		self.readerMangaPrefsStore = readerMangaPrefsStore
		let textHighlightStore = GRDBTextHighlightStore(database: mangaDB)
		self.textHighlightStore = textHighlightStore
		let eraseMaskStore = GRDBEraseMaskStore(database: mangaDB)
		self.eraseMaskStore = eraseMaskStore
		let downloadStore = GRDBDownloadStore(database: mangaDB)
		self.downloadStore = downloadStore
		let backgroundTaskStore = GRDBBackgroundDownloadTaskStore(database: mangaDB)
		self.backgroundTaskStore = backgroundTaskStore
		let localIndexStore = GRDBLocalIndexStore(database: mangaDB)
		self.localIndexStore = localIndexStore
		let tracksStore = TracksStore(database: mangaDB)
		self.tracksStore = tracksStore
		self.communityStore = GRDBCommunityStore(database: communityDB)
		let communityStatsStore = GRDBCommunityStatsStore(database: communityDB)
		self.communityStatsStore = communityStatsStore

		DoHConfigurator.configurePrivacyContext(for: settings.dohProvider)
		let httpClient = URLSessionHTTPClient()
		self.httpClient = httpClient
		let imageLoader = ImageLoaderActor(httpClient: httpClient)
		self.imageLoader = imageLoader

		let storage = LocalStorageManager()
		try? storage.ensureDirectoriesExist()
		self.localStorageManager = storage
		let offlineStorage = OfflineStorageManager()
		self.offlineStorageManager = offlineStorage
		let backgroundCoordinator = BackgroundDownloadCoordinator(taskStore: backgroundTaskStore)
		self.backgroundDownloadCoordinator = backgroundCoordinator

		let router = AppRouter(initialTabs: NavItem.phase1Defaults)
		self.router = router
		self.appState = AppState(settings: settings)
		let errorCoordinator = ErrorResolutionCoordinator(router: router)
		self.errorCoordinator = errorCoordinator

		let loaderContext = MangaLoaderContextImpl(httpClient: httpClient)
		self.loaderContext = loaderContext
		let registry = ParserRegistryActor(
			initialParsers: [
				ShinigamiParser(loaderContext: loaderContext),
				KomikuParser(loaderContext: loaderContext),
				KiryuuParser(loaderContext: loaderContext),
				MangaDexParser(loaderContext: loaderContext),
			]
		)
		self.parserRegistry = registry
		let probeRecorder = SourceProbeRecorder(store: communityStatsStore)
		self.probeRecorder = probeRecorder
		let mirrorSwitcher = MirrorSwitcher()
		self.mirrorSwitcher = mirrorSwitcher

		self.sourcesRepository = MangaSourcesRepository(
			sourcesStore: sourcesStore,
			communityStatsStore: communityStatsStore,
			parserRegistry: registry,
			settings: settings
		)
		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: httpClient,
			mirrorSwitcher: mirrorSwitcher,
			probeRecorder: probeRecorder,
			errorHandler: errorCoordinator
		)
		self.repositoryFactory = factory
		let downloadManager = DownloadManagerActor(
			downloadStore: downloadStore,
			mangaStore: mangaStore,
			localIndexStore: localIndexStore,
			backgroundTaskStore: backgroundTaskStore,
			backgroundCoordinator: backgroundCoordinator,
			storageManager: offlineStorage,
			repositoryFactory: factory,
			httpClient: httpClient
		)
		self.downloadManager = downloadManager
		backgroundCoordinator.attachEventHandler(downloadManager)
		Task {
			await downloadManager.reconcileOnStartup()
		}
		self.crossSourceSearchService = CrossSourceSearchService(repositoryFactory: factory)
		self.mangaDetailsService = MangaDetailsService(
			repositoryFactory: factory,
			mangaStore: mangaStore,
			chaptersStore: chaptersStore,
			favouritesStore: favouritesStore,
			historyStore: historyStore,
			bookmarksStore: bookmarksStore
		)
		let pageRepo = ReaderPageRepository(repositoryFactory: factory, offlineStore: offlineStorage)
		self.readerPageRepository = pageRepo
		self.pagePreloader = PagePreloader(pageRepository: pageRepo, imageLoader: imageLoader)

		self.readerDescriptor = DefaultReaderEngineDescriptor()
		self.epubImportService = EPUBImportService(
			storageManager: storage,
			mangaStore: mangaStore,
			chaptersStore: chaptersStore,
			favouritesStore: favouritesStore,
			database: mangaDB
		)
		self.backupService = KotatsuBackupService(
			eraseMaskStore: eraseMaskStore,
			databaseStore: GRDBBackupDatabaseStore(database: mangaDB),
			storageManager: storage,
			appSettings: settings
		)
		self.chapterUpdateChecker = ChapterUpdateChecker(
			favouritesStore: favouritesStore,
			chaptersStore: chaptersStore,
			tracksStore: tracksStore,
			mangaStore: mangaStore,
			repositoryFactory: factory
		)

		logger.info("AppContainer initialized (inMemoryDatabase=\(inMemoryDatabase))")
	}
}

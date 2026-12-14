import SwiftUI
import KotatsuCore
import KotatsuReader

public struct MainShellView: View {
	@Bindable private var router: AppRouter
	@Bindable private var appState: AppState
	@Bindable private var errorCoordinator: ErrorResolutionCoordinator
	private let container: AppContainer

	public init(container: AppContainer) {
		self.container = container
		self.router = container.router
		self.appState = container.appState
		self.errorCoordinator = container.errorCoordinator
	}

	public var body: some View {
		VStack(spacing: 0) {
			ZStack {
				ForEach(NavItem.phase1Defaults) { tab in
					let isActive = router.selectedTab == tab
					tabContent(for: tab)
						.opacity(isActive ? 1 : 0)
						.allowsHitTesting(isActive)
						.accessibilityHidden(!isActive)
				}
			}
			.frame(maxWidth: .infinity, maxHeight: .infinity)

			AppTabBar(
				items: NavItem.phase1Defaults,
				selected: router.selectedTab,
				onSelect: { router.selectTab($0) }
			)
		}
		.background(AppTheme.backgroundPrimary.ignoresSafeArea())
		.preferredColorScheme(appState.preferredColorScheme)
		.sheet(item: $router.presentedSheet) { sheet in
			modalSheetContent(for: sheet)
				.preferredColorScheme(appState.preferredColorScheme)
		}
		.fullScreenCover(item: $router.presentedReader) { target in
			ReaderHostDestinationView(
				target: target,
				container: container,
				onClose: { router.dismissReader() }
			)
			.preferredColorScheme(appState.preferredColorScheme)
		}
		.alert(
			errorCoordinator.activePrompt?.title ?? "Error",
			isPresented: Binding(
				get: { errorCoordinator.activePrompt != nil },
				set: { presented in
					if !presented { errorCoordinator.completePrompt(retry: false) }
				}
			)
		) {
			if let prompt = errorCoordinator.activePrompt {
				Button(prompt.actionLabel) {
					errorCoordinator.completePrompt(retry: true)
				}
				Button("Cancel", role: .cancel) {
					errorCoordinator.completePrompt(retry: false)
				}
			}
		} message: {
			if let prompt = errorCoordinator.activePrompt {
				Text(prompt.message)
			}
		}
	}

	@ViewBuilder
	private func tabContent(for tab: NavItem) -> some View {
		NavigationStack(path: router.bindingForPath(of: tab)) {
			rootView(for: tab)
				.toolbar(.hidden, for: .navigationBar)
				.navigationDestination(for: AppRoute.self) { route in
					destinationView(for: route)
				}
		}
	}

	@ViewBuilder
	private func rootView(for tab: NavItem) -> some View {
		switch tab {
		case .home:
			HomeView(
				router: router,
				historyStore: container.historyStore,
				favouritesStore: container.favouritesStore,
				imageLoader: container.imageLoader
			)
		case .discover:
			DiscoverView(
				viewModel: DiscoverViewModel(
					sourcesRepository: container.sourcesRepository,
					repositoryFactory: container.repositoryFactory,
					mangaStore: container.mangaStore
				),
				router: router,
				imageLoader: container.imageLoader
			)
		case .library:
			LibraryView(
				viewModel: LibraryViewModel(
					favouritesStore: container.favouritesStore,
					detailsService: container.mangaDetailsService,
					settings: container.settings,
					epubImportService: container.epubImportService,
					tracksStore: container.tracksStore,
					chapterUpdateChecker: container.chapterUpdateChecker
				),
				router: router,
				imageLoader: container.imageLoader
			)
		case .history:
			HistoryView(
				appState: appState,
				historyStore: container.historyStore,
				imageLoader: container.imageLoader,
				router: router
			)
		case .settings:
			SettingsView(appState: appState, router: router)
		case .bookmarks:
			BookmarksView(
				viewModel: BookmarksViewModel(bookmarksStore: container.bookmarksStore),
				router: router
			)
		default:
			HomeView(
				router: router,
				historyStore: container.historyStore,
				favouritesStore: container.favouritesStore,
				imageLoader: container.imageLoader
			)
		}
	}

	@ViewBuilder
	private func destinationView(for route: AppRoute) -> some View {
		switch route {
		case .settingsSection(let section):
			switch section {
			case .appearance:
				AppearanceSettingsView(appState: appState)
			case .reader:
				GlobalReaderSettingsView(settings: container.settings)
			case .sources:
				SourcesSettingsView(sourcesRepository: container.sourcesRepository)
			case .backups:
				BackupSettingsView(backupService: container.backupService)
			case .network:
				NetworkSettingsView(settings: container.settings, imageLoader: container.imageLoader)
			case .storage:
				StorageManagementView(
					viewModel: StorageManagementViewModel(
						storageManager: container.offlineStorageManager,
						downloadManager: container.downloadManager,
						downloadStore: container.downloadStore,
						imageLoader: container.imageLoader
					)
				)
			case .security:
				SecuritySettingsView(appState: appState, historyStore: container.historyStore)
			case .about:
				AboutSettingsView()
			case .tracker, .sync:
				SettingsDetailPlaceholderView(section: section)
			}
		case .search(let query):
			SearchView(
				viewModel: SearchViewModel(
					initialQuery: query,
					searchService: container.crossSourceSearchService,
					sourcesRepository: container.sourcesRepository,
					mangaStore: container.mangaStore
				),
				router: router,
				imageLoader: container.imageLoader
			)
		case .mangaDetails(let mangaId):
			MangaDetailsView(
				viewModel: MangaDetailsViewModel(
					mangaId: mangaId,
					detailsService: container.mangaDetailsService,
					mangaStore: container.mangaStore,
					favouritesStore: container.favouritesStore,
					bookmarksStore: container.bookmarksStore,
					downloadManager: container.downloadManager,
					downloadStore: container.downloadStore,
					tracksStore: container.tracksStore
				),
				router: router,
				imageLoader: container.imageLoader
			)
		case .downloads:
			DownloadManagerView(
				viewModel: DownloadManagerViewModel(
					downloadManager: container.downloadManager,
					mangaStore: container.mangaStore,
					chaptersStore: container.chaptersStore
				)
			)
		case .bookmarks:
			BookmarksView(
				viewModel: BookmarksViewModel(bookmarksStore: container.bookmarksStore),
				router: router
			)
		case .categories:
			CategoryManagementView(favouritesStore: container.favouritesStore)
		case .storageManagement:
			StorageManagementView(
				viewModel: StorageManagementViewModel(
					storageManager: container.offlineStorageManager,
					downloadManager: container.downloadManager,
					downloadStore: container.downloadStore,
					imageLoader: container.imageLoader
				)
			)
		default:
			EmptyStateView(
				systemImage: "doc.text",
				title: "Route Ready",
				message: "Destination screen will be implemented in an upcoming phase."
			)
		}
	}

	@ViewBuilder
	private func modalSheetContent(for sheet: ModalSheetRoute) -> some View {
		switch sheet {
		case .errorDetails(let title, let message):
			ErrorStateView(title: title, message: message)
		case .browser(let url):
			EmptyStateView(systemImage: "safari", title: "Browser", message: url.absoluteString)
		case .cloudFlare(let url, let sourceName):
			EmptyStateView(
				systemImage: "shield",
				title: "Cloudflare Verification",
				message: "\(sourceName): \(url.absoluteString)"
			)
		}
	}
}

private struct ReaderHostDestinationView: View {
	let target: ReaderLaunchTarget
	let container: AppContainer
	let onClose: () -> Void

	@State private var resolvedKind: ReaderContentKind?

	var body: some View {
		Group {
			switch resolvedKind {
			case .none:
				LoadingView(message: "Opening...")
			case .some(.novel):
				NovelReaderView(
					viewModel: NovelReaderViewModel(
						mangaId: target.mangaId,
						initialChapterId: target.chapterId,
						initialPage: target.page,
						mangaStore: container.mangaStore,
						historyStore: container.historyStore,
						readerPrefsStore: container.readerMangaPrefsStore,
						highlightStore: container.textHighlightStore,
						appSettings: container.settings
					),
					onClose: onClose
				)
			case .some(.manga):
				ReaderView(
					viewModel: ReaderViewModel(
						mangaId: target.mangaId,
						initialChapterId: target.chapterId,
						initialPage: target.page,
						mangaStore: container.mangaStore,
						chaptersStore: container.chaptersStore,
						historyStore: container.historyStore,
						mangaPrefsStore: container.mangaPrefsStore,
						repositoryFactory: container.repositoryFactory,
						pageRepository: container.readerPageRepository,
						preloader: container.pagePreloader,
						appSettings: container.settings,
						errorHandler: container.errorCoordinator,
						offlineStore: container.offlineStorageManager,
						eraseMaskStore: container.eraseMaskStore,
						readerPrefsStore: container.readerMangaPrefsStore
					),
					onClose: onClose
				)
			}
		}
		.task(id: target.mangaId) {
			let manga = try? await container.mangaStore.findDomain(mangaId: target.mangaId)
			let contentType: String? = try? container.mangaDatabase.read { db in
				try String.fetchOne(db, sql: "SELECT content_type FROM manga WHERE manga_id = ?", arguments: [target.mangaId])
			}
			resolvedKind = ReaderContentRouter.detectContentKind(
				sourceName: manga?.sourceName ?? "",
				url: manga?.url ?? "",
				persistedContentType: contentType
			)
		}
	}
}

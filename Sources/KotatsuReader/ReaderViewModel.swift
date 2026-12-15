import Foundation
import Observation
import UIKit
import KotatsuCore
import KotatsuDatabase
import KotatsuParsers
import KotatsuStorage

public struct WebtoonChapterSection: Identifiable, Sendable {
	public var id: Int64 { chapter.id }
	public let chapter: MangaChapter
	public let pages: [ReaderPageItem]

	public init(chapter: MangaChapter, pages: [ReaderPageItem]) {
		self.chapter = chapter
		self.pages = pages
	}
}

@Observable
@MainActor
public final class ReaderViewModel {
	public let mangaId: Int64
	public var manga: Manga?
	public var chapters: [MangaChapter] = []
	public var currentChapter: MangaChapter?
	public var pages: [ReaderPageItem] = []
	public var webtoonChapters: [WebtoonChapterSection] = []
	public var spreads: [ReaderSpreadItem] = []
	public var currentPageIndex: Int = 0
	public var currentSpreadIndex: Int = 0
	public var settingsSnapshot: ReaderSettingsSnapshot
	public var preferenceEditScope: PreferenceEditScope = .perManga
	public private(set) var mangaOverrides: ReaderMangaPrefsRecord?
	public private(set) var resolvedPreferences: ResolvedReaderPreferences
	public var isLandscape: Bool = false
	public var zoomCommand: ZoomCommand?
	public var pageJumpRequest: (index: Int, token: UUID)?
	public var webtoonScrollRestoreToken: UUID = UUID()

	public var isLoading: Bool = true
	public var isLoadingNextChapter: Bool = false
	public var isToolbarVisible: Bool = false
	public var errorMessage: String?

	private let initialChapterId: Int64?
	private let initialPage: Int?
	private let mangaStore: any MangaStoreProtocol
	private let chaptersStore: any ChaptersStoreProtocol
	private let historyStore: any HistoryStoreProtocol
	private let mangaPrefsStore: any MangaPrefsStoreProtocol
	private let readerPrefsStore: (any ReaderMangaPrefsStoreProtocol)?
	private let repositoryFactory: MangaRepositoryFactory
	private let pageRepository: any ReaderPageRepositoryProtocol
	private let preloader: PagePreloader
	private let progressManager: ReadingProgressManager
	public let filterPipeline: ImageFilterPipeline
	public let eraseMaskManager: EraseMaskManager
	private let appSettings: AppSettings
	private let errorHandler: (any ErrorResolutionHandling)?
	private let offlineStore: (any OfflineChapterStoreProtocol)?
	private var loadChapterTask: Task<Void, Never>?
	private var prefsPersistTask: Task<Void, Never>?
	private var autoDetectedMode: ReaderMode?
	private var pageAspectRatios: [Int64: CGFloat] = [:]

	public init(
		mangaId: Int64,
		initialChapterId: Int64? = nil,
		initialPage: Int? = nil,
		mangaStore: any MangaStoreProtocol,
		chaptersStore: any ChaptersStoreProtocol,
		historyStore: any HistoryStoreProtocol,
		mangaPrefsStore: any MangaPrefsStoreProtocol,
		repositoryFactory: MangaRepositoryFactory,
		pageRepository: any ReaderPageRepositoryProtocol,
		preloader: PagePreloader,
		appSettings: AppSettings,
		errorHandler: (any ErrorResolutionHandling)? = nil,
		offlineStore: (any OfflineChapterStoreProtocol)? = nil,
		eraseMaskStore: (any EraseMaskStoreProtocol)? = nil,
		readerPrefsStore: (any ReaderMangaPrefsStoreProtocol)? = nil
	) {
		self.mangaId = mangaId
		self.initialChapterId = initialChapterId
		self.initialPage = initialPage
		self.mangaStore = mangaStore
		self.chaptersStore = chaptersStore
		self.historyStore = historyStore
		self.mangaPrefsStore = mangaPrefsStore
		self.readerPrefsStore = readerPrefsStore
		self.repositoryFactory = repositoryFactory
		self.pageRepository = pageRepository
		self.preloader = preloader
		self.progressManager = ReadingProgressManager(
			historyStore: historyStore,
			mangaStore: mangaStore,
			settings: appSettings
		)
		self.filterPipeline = ImageFilterPipeline()
		self.eraseMaskManager = EraseMaskManager(store: eraseMaskStore)
		self.appSettings = appSettings
		self.errorHandler = errorHandler
		self.offlineStore = offlineStore
		let initialResolved = ReaderPreferenceResolver.resolve(
			global: GlobalReaderPreferences.from(appSettings: appSettings),
			overrides: nil
		)
		self.resolvedPreferences = initialResolved
		self.settingsSnapshot = initialResolved.snapshot
		self.eraseMaskManager.brushSize = initialResolved.scribbleBrushSize
		self.eraseMaskManager.colorMode = initialResolved.scribbleColorMode
	}

	public var currentChapterIndex: Int? {
		guard let currentChapter else { return nil }
		return chapters.firstIndex(where: { $0.id == currentChapter.id })
	}

	public var hasPreviousChapter: Bool {
		guard let idx = currentChapterIndex else { return false }
		return idx > 0
	}

	public var hasNextChapter: Bool {
		guard let idx = currentChapterIndex else { return false }
		return idx + 1 < chapters.count
	}

	public var nextChapterLabel: String? {
		guard let idx = currentChapterIndex, idx + 1 < chapters.count else { return nil }
		return chapters[idx + 1].shortDisplayTitle
	}

	public var autoNextChapter: Bool {
		get { appSettings.autoNextChapter }
		set { appSettings.autoNextChapter = newValue }
	}

	public func start() async {
		isLoading = true
		errorMessage = nil
		do {
			guard var loadedManga = try await mangaStore.findDomain(mangaId: mangaId) else {
				throw AppError.database(operation: "reader_load", message: "Manga #\(mangaId) not found in local database.")
			}

			if loadedManga.chapters?.isEmpty ?? true {
				let source = AnyMangaSource(name: loadedManga.sourceName)
				let repo = try await repositoryFactory.resolveRepository(for: source)
				loadedManga = try await repo.getDetails(manga: loadedManga)
				try await mangaStore.upsertMangaWithTags(loadedManga)
				if let remoteChapters = loadedManga.chapters {
					try await chaptersStore.replaceDomainChapters(mangaId: loadedManga.id, chapters: remoteChapters)
				}
			}

			self.manga = loadedManga
			self.mangaOverrides = try? await readerPrefsStore?.find(mangaId: mangaId)
			reapplyResolvedPreferences()
			let allChapters = loadedManga.chapters ?? []
			guard !allChapters.isEmpty else {
				throw AppError.parser(sourceName: loadedManga.sourceName, message: "No chapters available to read.")
			}

			let history = try await historyStore.find(mangaId: mangaId)
			let historyModel = history.map {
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
			let branch = loadedManga.preferredBranch(history: historyModel)
			self.chapters = ChapterListManager
				.organize(chapters: allChapters, selectedBranch: branch, history: historyModel, ascending: true)
				.map(\.chapter)

			let targetChapterId = initialChapterId ?? history?.chapterId ?? chapters.first?.id
			guard let targetChapter = chapters.first(where: { $0.id == targetChapterId }) ?? chapters.first else {
				throw AppError.parser(sourceName: loadedManga.sourceName, message: "Selected chapter could not be resolved.")
			}

			let restoredPage: Int
			if let initialPage {
				restoredPage = initialPage
			} else if history?.chapterId == targetChapter.id {
				restoredPage = history?.page ?? 0
			} else {
				restoredPage = 0
			}

			await openChapter(targetChapter, initialPageIndex: restoredPage)
		} catch {
			isLoading = false
			errorMessage = error.localizedDescription
		}
	}

	public func openChapter(_ chapter: MangaChapter, initialPageIndex: Int = 0) async {
		loadChapterTask?.cancel()
		await preloader.cancelAll()
		if let previous = currentChapter {
			await offlineStore?.endReading(chapterId: previous.id)
		}
		await offlineStore?.beginReading(chapterId: chapter.id)

		currentChapter = chapter
		pages = []
		webtoonChapters = []
		spreads = []
		pageAspectRatios = [:]
		isLoading = true
		isLoadingNextChapter = false
		errorMessage = nil

		loadChapterTask = Task {
			do {
				let loadedPages = try await fetchPagesWithRecovery(for: chapter)
				if Task.isCancelled { return }

				self.pages = loadedPages
				self.webtoonChapters = [WebtoonChapterSection(chapter: chapter, pages: loadedPages)]
				let clampedIndex = min(max(0, initialPageIndex), max(0, loadedPages.count - 1))
				self.currentPageIndex = clampedIndex
				self.webtoonScrollRestoreToken = UUID()

				if mangaOverrides?.readerMode == nil {
					let detectedMode = await DetectReaderModeUseCase.resolveMode(
						mangaId: mangaId,
						prefsStore: mangaPrefsStore,
						settings: appSettings,
						manga: manga
					)
					self.autoDetectedMode = detectedMode
					self.settingsSnapshot.mode = detectedMode
				} else {
					self.autoDetectedMode = nil
				}
				rebuildSpreads()
				syncSpreadIndexToPage(clampedIndex)
				await eraseMaskManager.loadMasks(mangaId: mangaId, chapterId: chapter.id)
				self.isLoading = false

				await preloader.schedulePreload(
					around: clampedIndex,
					in: loadedPages,
					preloadCount: settingsSnapshot.preloadCount
				)
				await saveProgressImmediately()
			} catch is CancellationError {
				self.isLoading = false
			} catch AppError.cancelled {
				self.isLoading = false
			} catch {
				self.isLoading = false
				self.errorMessage = error.localizedDescription
			}
		}

		await loadChapterTask?.value
	}

	public func loadImage(
		for page: ReaderPageItem,
		onProgress: (@Sendable (Double) -> Void)? = nil
	) async throws -> UIImage {
		let image = try await preloader.loadVisiblePage(page, onProgress: onProgress)
		if image.size.height > 0 {
			let ratio = image.size.width / image.size.height
			if pageAspectRatios[page.id] == nil {
				pageAspectRatios[page.id] = ratio
				if mangaOverrides?.readerMode == nil,
				   appSettings.isReaderModeAutoDetectEnabled,
				   settingsSnapshot.mode != .webtoon {
					let detectedMode = await DetectReaderModeUseCase.resolveMode(
						mangaId: mangaId,
						prefsStore: mangaPrefsStore,
						settings: appSettings,
						manga: manga,
						samplePageImage: image,
						sampleAspectRatios: Array(pageAspectRatios.values)
					)
					if detectedMode == .webtoon {
						self.autoDetectedMode = .webtoon
						self.settingsSnapshot.mode = .webtoon
						rebuildSpreads()
					}
				}
				if settingsSnapshot.doublePageOnLandscape && isLandscape {
					rebuildSpreads()
				}
			}
		}
		return image
	}

	public func onPageChanged(to pageIndex: Int) {
		guard !eraseMaskManager.isScribbleMode else { return }
		guard !pages.isEmpty else { return }
		let clamped = min(max(0, pageIndex), pages.count - 1)
		guard clamped != currentPageIndex else { return }
		currentPageIndex = clamped
		syncSpreadIndexToPage(clamped)
		scheduleProgressSave()

		Task {
			await preloader.schedulePreload(
				around: clamped,
				in: pages,
				preloadCount: settingsSnapshot.preloadCount
			)
		}
	}

	public var hasMoreWebtoonChapters: Bool {
		guard let lastChapter = webtoonChapters.last?.chapter ?? currentChapter,
		      let idx = chapters.firstIndex(where: { $0.id == lastChapter.id }) else {
			return false
		}
		return idx + 1 < chapters.count
	}

	public var nextWebtoonChapterLabel: String? {
		guard let lastChapter = webtoonChapters.last?.chapter ?? currentChapter,
		      let idx = chapters.firstIndex(where: { $0.id == lastChapter.id }),
		      idx + 1 < chapters.count else {
			return nil
		}
		return chapters[idx + 1].shortDisplayTitle
	}

	public func onWebtoonPageAppeared(_ item: ReaderPageItem) {
		guard !eraseMaskManager.isScribbleMode else { return }

		if item.chapterId != currentChapter?.id,
		   let section = webtoonChapters.first(where: { $0.chapter.id == item.chapterId }) {
			if let previous = currentChapter {
				Task { await offlineStore?.endReading(chapterId: previous.id) }
			}
			currentChapter = section.chapter
			pages = section.pages
			currentPageIndex = min(max(0, item.index), max(0, section.pages.count - 1))
			Task {
				await offlineStore?.beginReading(chapterId: section.chapter.id)
				await eraseMaskManager.loadMasks(mangaId: mangaId, chapterId: section.chapter.id)
				await saveProgressImmediately()
			}
		} else {
			onPageChanged(to: item.index)
		}

		// Prefetch & seamlessly append the next chapter when nearing the end of the last loaded chapter
		if autoNextChapter,
		   let lastSection = webtoonChapters.last,
		   item.chapterId == lastSection.chapter.id,
		   item.index >= max(0, lastSection.pages.count - 3) {
			Task { await appendNextChapterIfNeeded() }
		}
	}

	public func appendNextChapterIfNeeded() async {
		guard !isLoading, !isLoadingNextChapter, settingsSnapshot.mode == .webtoon else { return }
		guard let lastChapter = webtoonChapters.last?.chapter ?? currentChapter,
		      let lastIdx = chapters.firstIndex(where: { $0.id == lastChapter.id }),
		      lastIdx + 1 < chapters.count else {
			return
		}
		let nextChapter = chapters[lastIdx + 1]
		guard !webtoonChapters.contains(where: { $0.chapter.id == nextChapter.id }) else { return }

		isLoadingNextChapter = true
		defer { isLoadingNextChapter = false }

		do {
			let nextPages = try await fetchPagesWithRecovery(for: nextChapter)
			guard !Task.isCancelled, !nextPages.isEmpty else { return }
			guard !webtoonChapters.contains(where: { $0.chapter.id == nextChapter.id }) else { return }
			webtoonChapters.append(WebtoonChapterSection(chapter: nextChapter, pages: nextPages))
			await preloader.schedulePreload(
				around: 0,
				in: nextPages,
				preloadCount: settingsSnapshot.preloadCount
			)
		} catch {
			// Non-fatal: user can tap retry/continue if network drops
		}
	}

	public func jumpToPage(_ pageIndex: Int) {
		guard !eraseMaskManager.isScribbleMode else { return }
		guard !pages.isEmpty else { return }
		let clamped = min(max(0, pageIndex), pages.count - 1)
		currentPageIndex = clamped
		syncSpreadIndexToPage(clamped)
		pageJumpRequest = (index: clamped, token: UUID())
		scheduleProgressSave()

		Task {
			await preloader.schedulePreload(
				around: clamped,
				in: pages,
				preloadCount: settingsSnapshot.preloadCount
			)
		}
	}

	public func onSpreadChanged(to spreadIndex: Int) {
		guard !eraseMaskManager.isScribbleMode else { return }
		guard spreads.indices.contains(spreadIndex) else { return }
		currentSpreadIndex = spreadIndex
		if let pageIdx = spreads[spreadIndex].primaryPage?.index {
			currentPageIndex = pageIdx
			scheduleProgressSave()
			Task {
				await preloader.schedulePreload(
					around: pageIdx,
					in: pages,
					preloadCount: settingsSnapshot.preloadCount
				)
			}
		}
	}

	public func nextPage() {
		if currentSpreadIndex + 1 < spreads.count {
			onSpreadChanged(to: currentSpreadIndex + 1)
		} else if hasNextChapter, appSettings.autoNextChapter {
			Task { await goToNextChapter() }
		}
	}

	public func previousPage() {
		if currentSpreadIndex > 0 {
			onSpreadChanged(to: currentSpreadIndex - 1)
		} else if hasPreviousChapter {
			Task { await goToPreviousChapter() }
		}
	}

	public func goToPreviousChapter() async {
		guard let idx = currentChapterIndex, idx > 0 else { return }
		if let manga { await progressManager.flush(manga: manga) }
		await openChapter(chapters[idx - 1], initialPageIndex: 0)
	}

	public func goToNextChapter() async {
		guard let idx = currentChapterIndex, idx + 1 < chapters.count else { return }
		if let manga { await progressManager.flush(manga: manga) }
		await openChapter(chapters[idx + 1], initialPageIndex: 0)
	}

	public func updateMode(_ newMode: ReaderMode) {
		switch preferenceEditScope {
		case .perManga:
			var record = mangaOverrides ?? ReaderMangaPrefsRecord(mangaId: mangaId)
			record.readerMode = newMode.rawValue
			mangaOverrides = record
			reapplyResolvedPreferences()
			enqueuePrefsPersist { [readerPrefsStore, mangaPrefsStore, mangaId] in
				try? await readerPrefsStore?.upsert(record)
				try? await mangaPrefsStore.setReaderMode(mangaId: mangaId, mode: newMode.rawValue)
			}
		case .global:
			appSettings.defaultReaderMode = ReaderModePreference(rawValue: newMode.rawValue) ?? .standard
			reapplyResolvedPreferences()
		}
	}

	public func updateSettings(_ transform: (inout ReaderSettingsSnapshot) -> Void) {
		var draft = settingsSnapshot
		transform(&draft)

		switch preferenceEditScope {
		case .global:
			appSettings.readerZoomMode = draft.zoomMode
			appSettings.readerBackground = draft.background
			appSettings.isReaderDoubleOnLandscape = draft.doublePageOnLandscape
			appSettings.readerPageGap = draft.pageGap
			appSettings.readerPreloadCount = draft.preloadCount
			appSettings.showPageNumbers = draft.showPageNumbers
			appSettings.isReaderKeepScreenOn = draft.keepScreenAwake
			appSettings.isReaderFullscreen = draft.isFullscreen
			appSettings.readerBrightness = draft.brightness
			appSettings.readerMaxZoomScale = draft.maxZoomScale
			appSettings.readerDoubleTapZoomScale = draft.doubleTapZoomScale
			appSettings.resetZoomOnPageChange = draft.resetZoomOnPageChange
			appSettings.isTapZonesEnabled = draft.isTapZonesEnabled
			appSettings.tapZoneEdgeWidth = draft.tapZoneEdgeWidth
			appSettings.tapZoneCenterActionRaw = draft.tapZoneCenterAction.rawValue
			appSettings.isImageFilterEnabled = draft.imageFilter.isEnabled
			appSettings.imageFilterBrightness = draft.imageFilter.brightness
			appSettings.imageFilterContrast = draft.imageFilter.contrast
			appSettings.imageFilterSaturation = draft.imageFilter.saturation
			appSettings.imageFilterGrayscale = draft.imageFilter.isGrayscale
			appSettings.imageFilterSepia = draft.imageFilter.isSepia
			appSettings.imageFilterInverted = draft.imageFilter.isInverted
			reapplyResolvedPreferences()
		case .perManga:
			var record = mangaOverrides ?? ReaderMangaPrefsRecord(mangaId: mangaId)
			if draft.mode != settingsSnapshot.mode { record.readerMode = draft.mode.rawValue }
			if draft.zoomMode != settingsSnapshot.zoomMode { record.zoomMode = draft.zoomMode.rawValue }
			if draft.background != settingsSnapshot.background { record.background = draft.background.rawValue }
			if draft.doublePageOnLandscape != settingsSnapshot.doublePageOnLandscape { record.doublePageOnLandscape = draft.doublePageOnLandscape }
			if draft.pageGap != settingsSnapshot.pageGap { record.pageGap = draft.pageGap }
			if draft.preloadCount != settingsSnapshot.preloadCount { record.preloadCount = draft.preloadCount }
			if draft.showPageNumbers != settingsSnapshot.showPageNumbers { record.showPageNumbers = draft.showPageNumbers }
			if draft.keepScreenAwake != settingsSnapshot.keepScreenAwake { record.keepScreenAwake = draft.keepScreenAwake }
			if draft.isFullscreen != settingsSnapshot.isFullscreen { record.isFullscreen = draft.isFullscreen }
			if draft.maxZoomScale != settingsSnapshot.maxZoomScale { record.maxZoomScale = draft.maxZoomScale }
			if draft.doubleTapZoomScale != settingsSnapshot.doubleTapZoomScale { record.doubleTapZoomScale = draft.doubleTapZoomScale }
			if draft.resetZoomOnPageChange != settingsSnapshot.resetZoomOnPageChange { record.resetZoomOnPageChange = draft.resetZoomOnPageChange }
			if draft.isTapZonesEnabled != settingsSnapshot.isTapZonesEnabled { record.isTapZonesEnabled = draft.isTapZonesEnabled }
			if draft.tapZoneEdgeWidth != settingsSnapshot.tapZoneEdgeWidth { record.tapZoneEdgeWidth = draft.tapZoneEdgeWidth }
			if draft.tapZoneCenterAction != settingsSnapshot.tapZoneCenterAction { record.tapZoneCenterAction = draft.tapZoneCenterAction.rawValue }
			if draft.imageFilter.isEnabled != settingsSnapshot.imageFilter.isEnabled { record.isFilterEnabled = draft.imageFilter.isEnabled }
			if draft.imageFilter.brightness != settingsSnapshot.imageFilter.brightness { record.cfBrightness = draft.imageFilter.brightness }
			if draft.imageFilter.contrast != settingsSnapshot.imageFilter.contrast { record.cfContrast = draft.imageFilter.contrast }
			if draft.imageFilter.saturation != settingsSnapshot.imageFilter.saturation { record.cfSaturation = draft.imageFilter.saturation }
			if draft.imageFilter.isGrayscale != settingsSnapshot.imageFilter.isGrayscale { record.cfGrayscale = draft.imageFilter.isGrayscale }
			if draft.imageFilter.isSepia != settingsSnapshot.imageFilter.isSepia { record.cfSepia = draft.imageFilter.isSepia }
			if draft.imageFilter.isInverted != settingsSnapshot.imageFilter.isInverted { record.cfInvert = draft.imageFilter.isInverted }
			mangaOverrides = record
			reapplyResolvedPreferences()
			enqueuePrefsPersist { [readerPrefsStore] in
				try? await readerPrefsStore?.upsert(record)
			}
		}
	}

	public func updateScribblePreferences(brushSize: Double? = nil, colorMode: EraseMaskColorMode? = nil) {
		switch preferenceEditScope {
		case .global:
			if let brushSize { appSettings.scribbleBrushSize = brushSize }
			if let colorMode { appSettings.scribbleColorModeRaw = colorMode.rawValue }
			reapplyResolvedPreferences()
		case .perManga:
			var record = mangaOverrides ?? ReaderMangaPrefsRecord(mangaId: mangaId)
			if let brushSize { record.scribbleBrushSize = brushSize }
			if let colorMode { record.scribbleColorMode = colorMode.rawValue }
			mangaOverrides = record
			reapplyResolvedPreferences()
			enqueuePrefsPersist { [readerPrefsStore] in
				try? await readerPrefsStore?.upsert(record)
			}
		}
	}

	public func resetFieldToGlobal(_ field: ReaderPreferenceField) {
		guard let current = mangaOverrides else { return }
		let updated = ReaderPreferenceResolver.clearingField(field, in: current)
		let global = GlobalReaderPreferences.from(appSettings: appSettings)
		let checkResolved = ReaderPreferenceResolver.resolve(global: global, overrides: updated)
		if checkResolved.hasAnyOverride {
			mangaOverrides = updated
			reapplyResolvedPreferences()
			enqueuePrefsPersist { [readerPrefsStore] in
				try? await readerPrefsStore?.upsert(updated)
			}
		} else {
			mangaOverrides = nil
			reapplyResolvedPreferences()
			enqueuePrefsPersist { [readerPrefsStore, mangaId] in
				try? await readerPrefsStore?.delete(mangaId: mangaId)
			}
		}
	}

	public func resetAllMangaOverrides() {
		mangaOverrides = nil
		reapplyResolvedPreferences()
		enqueuePrefsPersist { [readerPrefsStore, mangaId] in
			try? await readerPrefsStore?.delete(mangaId: mangaId)
		}
	}

	public func resetGlobalDefaults() {
		appSettings.resetReaderDefaults()
		reapplyResolvedPreferences()
	}

	public func resetImageFilters() {
		updateSettings { $0.imageFilter = .default }
	}

	public func reapplyResolvedPreferences() {
		let global = GlobalReaderPreferences.from(appSettings: appSettings)
		let resolved = ReaderPreferenceResolver.resolve(global: global, overrides: mangaOverrides)
		resolvedPreferences = resolved
		var effectiveSnapshot = resolved.snapshot
		if mangaOverrides?.readerMode == nil, let autoDetectedMode {
			effectiveSnapshot.mode = autoDetectedMode
		}
		settingsSnapshot = effectiveSnapshot
		eraseMaskManager.brushSize = resolved.scribbleBrushSize
		eraseMaskManager.colorMode = resolved.scribbleColorMode
		rebuildSpreads()
		syncSpreadIndexToPage(currentPageIndex)
	}

	private func enqueuePrefsPersist(_ operation: @escaping @Sendable () async -> Void) {
		let previous = prefsPersistTask
		prefsPersistTask = Task {
			await previous?.value
			await operation()
		}
	}

	public var currentEraseKey: ErasePageKey? {
		guard let currentChapter else { return nil }
		return ErasePageKey(mangaId: mangaId, chapterId: currentChapter.id, pageIndex: currentPageIndex)
	}

	public func toggleScribbleMode() {
		eraseMaskManager.isScribbleMode.toggle()
	}

	public func handleTap(atNormalizedPoint point: CGPoint, isZoomed: Bool) {
		guard !eraseMaskManager.isScribbleMode else { return }
		let action = TapGridDispatcher.resolveAction(
			normalizedPoint: point,
			mode: settingsSnapshot.mode,
			isZoomed: isZoomed,
			isTapZonesEnabled: settingsSnapshot.isTapZonesEnabled,
			edgeWidth: CGFloat(settingsSnapshot.tapZoneEdgeWidth),
			centerAction: settingsSnapshot.tapZoneCenterAction
		)
		executeTapAction(action)
	}

	public func executeTapAction(_ action: TapAction) {
		switch action {
		case .previousPage:
			previousPage()
		case .nextPage:
			nextPage()
		case .scrollUp, .scrollDown:
			break
		case .previousChapter:
			Task { await goToPreviousChapter() }
		case .nextChapter:
			Task { await goToNextChapter() }
		case .toggleToolbar:
			toggleToolbar()
		case .none:
			break
		}
	}

	public func sendZoomCommand(_ kind: ZoomCommand.Kind) {
		zoomCommand = ZoomCommand(kind: kind)
	}

	public func updateLandscape(_ landscape: Bool) {
		guard isLandscape != landscape else { return }
		isLandscape = landscape
		rebuildSpreads()
		syncSpreadIndexToPage(currentPageIndex)
	}

	public func toggleToolbar() {
		isToolbarVisible.toggle()
	}

	public func closeReader() async {
		loadChapterTask?.cancel()
		await preloader.cancelAll()
		await filterPipeline.clearCache()
		eraseMaskManager.clearSessionState()
		if let currentChapter {
			await offlineStore?.endReading(chapterId: currentChapter.id)
		}
		if let manga {
			await progressManager.flush(manga: manga)
		}
	}

	private func fetchPagesWithRecovery(for chapter: MangaChapter) async throws -> [ReaderPageItem] {
		do {
			return try await pageRepository.fetchPages(for: chapter, mangaId: mangaId)
		} catch let error as AppError {
			if case .cloudFlareProtected = error, let errorHandler, await errorHandler.resolve(error) {
				return try await pageRepository.fetchPages(for: chapter, mangaId: mangaId)
			}
			if case .authRequired = error, let errorHandler, await errorHandler.resolve(error) {
				return try await pageRepository.fetchPages(for: chapter, mangaId: mangaId)
			}
			throw error
		}
	}

	private func rebuildSpreads() {
		let useDouble = settingsSnapshot.doublePageOnLandscape
			&& isLandscape
			&& (settingsSnapshot.mode == .standard || settingsSnapshot.mode == .reversed)
		spreads = ReaderSpreadBuilder.buildSpreads(
			from: pages,
			isDoublePage: useDouble,
			isRTL: settingsSnapshot.mode == .reversed,
			knownAspectRatios: pageAspectRatios
		)
	}

	private func syncSpreadIndexToPage(_ pageIndex: Int) {
		if let idx = spreads.firstIndex(where: { $0.pages.contains(where: { $0.index == pageIndex }) }) {
			currentSpreadIndex = idx
		} else {
			currentSpreadIndex = 0
		}
	}

	private func scheduleProgressSave() {
		guard let manga, let currentChapter, let chapterIndex = currentChapterIndex else { return }
		Task {
			await progressManager.scheduleSave(
				manga: manga,
				chapterId: currentChapter.id,
				page: currentPageIndex,
				totalPages: pages.count,
				chapterIndex: chapterIndex,
				totalChapters: chapters.count
			)
		}
	}

	private func saveProgressImmediately() async {
		guard let manga, let currentChapter, let chapterIndex = currentChapterIndex else { return }
		await progressManager.scheduleSave(
			manga: manga,
			chapterId: currentChapter.id,
			page: currentPageIndex,
			totalPages: pages.count,
			chapterIndex: chapterIndex,
			totalChapters: chapters.count
		)
		await progressManager.flush(manga: manga)
	}
}

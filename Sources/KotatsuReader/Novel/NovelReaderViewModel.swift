import Foundation
import Observation
import UIKit
import KotatsuCore
import KotatsuDatabase

@Observable
@MainActor
public final class NovelReaderViewModel {
	public let mangaId: Int64
	public var manga: Manga?
	public var document: EPUBDocument?
	public var spineItems: [EPUBManifestItem] = []
	public var toc: [EPUBTOCEntry] = []
	public var currentChapterIndex: Int = 0
	public var currentContent: EPUBChapterContent?
	public var highlights: [TextHighlightRecord] = []
	public var activeSelection: NovelTextSelection?
	public var loadedImages: [String: UIImage] = [:]
	public var pendingRestoreCharacterOffset: Int?
	public var pendingScrollToAnchor: String?
	public var currentCharacterOffset: Int = 0
	public var currentScrollFraction: Double = 0.0

	public var preferenceEditScope: PreferenceEditScope = .perManga
	public private(set) var mangaOverrides: ReaderMangaPrefsRecord?
	public var novelPreferences: NovelReaderPreferences
	public var ttsPreferences: NovelTTSPreferences
	public private(set) var resolvedPreferences: ResolvedReaderPreferences
	public let speechEngine: NovelSpeechEngine
	public var isTTSControlsVisible: Bool = false

	public var isLoading: Bool = true
	public var isToolbarVisible: Bool = false
	public var errorMessage: String?

	private let initialChapterId: Int64?
	private let initialPage: Int?
	private let mangaStore: any MangaStoreProtocol
	private let historyStore: any HistoryStoreProtocol
	private let readerPrefsStore: (any ReaderMangaPrefsStoreProtocol)?
	private let highlightStore: (any TextHighlightStoreProtocol)?
	private let appSettings: AppSettings
	private let progressManager: ReadingProgressManager
	private var bookSession: EPUBBookSession?
	private var prefsPersistTask: Task<Void, Never>?
	private var totalChapterCharacters: Int = 1
	private var pendingAutoPlayTTSOnLoad: Bool = false

	public init(
		mangaId: Int64,
		initialChapterId: Int64? = nil,
		initialPage: Int? = nil,
		mangaStore: any MangaStoreProtocol,
		historyStore: any HistoryStoreProtocol,
		readerPrefsStore: (any ReaderMangaPrefsStoreProtocol)? = nil,
		highlightStore: (any TextHighlightStoreProtocol)? = nil,
		appSettings: AppSettings
	) {
		self.mangaId = mangaId
		self.initialChapterId = initialChapterId
		self.initialPage = initialPage
		self.mangaStore = mangaStore
		self.historyStore = historyStore
		self.readerPrefsStore = readerPrefsStore
		self.highlightStore = highlightStore
		self.appSettings = appSettings
		self.progressManager = ReadingProgressManager(
			historyStore: historyStore,
			mangaStore: mangaStore,
			settings: appSettings
		)
		let resolved = ReaderPreferenceResolver.resolve(
			global: GlobalReaderPreferences.from(appSettings: appSettings),
			overrides: nil
		)
		self.resolvedPreferences = resolved
		self.novelPreferences = resolved.novel
		self.ttsPreferences = resolved.tts
		self.speechEngine = NovelSpeechEngine(preferences: resolved.tts)
		bindSpeechCallbacks()
	}

	private func bindSpeechCallbacks() {
		speechEngine.onChapterFinished = { [weak self] in
			guard let self else { return }
			if self.ttsPreferences.autoNextChapter && self.hasNextChapter {
				self.pendingAutoPlayTTSOnLoad = true
				await self.openChapter(at: self.currentChapterIndex + 1)
			}
		}
		speechEngine.onNextChapterRequested = { [weak self] in
			guard let self else { return }
			let wasActive = self.speechEngine.state.isActive
			self.pendingAutoPlayTTSOnLoad = wasActive
			await self.goToNextChapter()
		}
		speechEngine.onPreviousChapterRequested = { [weak self] in
			guard let self else { return }
			let wasActive = self.speechEngine.state.isActive
			self.pendingAutoPlayTTSOnLoad = wasActive
			await self.goToPreviousChapter()
		}
		speechEngine.onSegmentProgress = { [weak self] segment in
			guard let self else { return }
			let total = max(1, self.totalChapterCharacters)
			let fraction = Double(segment.nsRange.location) / Double(total)
			self.onScrollChanged(
				characterOffset: segment.nsRange.location,
				totalCharacters: total,
				scrollFraction: fraction
			)
		}
	}

	public var hasPreviousChapter: Bool {
		currentChapterIndex > 0
	}

	public var hasNextChapter: Bool {
		currentChapterIndex + 1 < spineItems.count
	}

	public var currentChapterTitle: String {
		if let title = currentContent?.title, !title.isEmpty {
			return title
		}
		if let item = spineItems[safe: currentChapterIndex] {
			if let tocMatch = findTOCEntry(href: item.href, in: toc) {
				return tocMatch.title
			}
		}
		return "Chapter \(currentChapterIndex + 1)"
	}

	public var overallBookProgress: Double {
		guard !spineItems.isEmpty else { return 0 }
		let chapterPart = Double(currentChapterIndex) + min(1.0, max(0.0, currentScrollFraction))
		return min(1.0, max(0.0, chapterPart / Double(spineItems.count)))
	}

	public func start() async {
		isLoading = true
		errorMessage = nil
		do {
			guard let loadedManga = try await mangaStore.findDomain(mangaId: mangaId) else {
				throw AppError.database(operation: "novel_load", message: "Book #\(mangaId) not found.")
			}
			self.manga = loadedManga
			self.mangaOverrides = try? await readerPrefsStore?.find(mangaId: mangaId)
			reapplyPreferences()

			let fileURL = resolveEPUBURL(from: loadedManga)
			let session = try await EPUBBookSession(url: fileURL)
			self.bookSession = session
			let doc = await session.document
			self.document = doc
			self.spineItems = doc.spineManifestItems
			self.toc = doc.toc

			guard !spineItems.isEmpty else {
				throw EPUBError.missingOPF
			}

			let history = try? await historyStore.find(mangaId: mangaId)
			let targetChapterIdx: Int
			if let initialChapterId {
				targetChapterIdx = min(max(0, Int(initialChapterId)), spineItems.count - 1)
			} else if let history {
				targetChapterIdx = min(max(0, Int(history.chapterId)), spineItems.count - 1)
			} else {
				targetChapterIdx = 0
			}

			let restoreOffset = initialPage ?? (history.map { $0.page })
			await openChapter(at: targetChapterIdx, restoreCharacterOffset: restoreOffset)
		} catch {
			self.isLoading = false
			self.errorMessage = error.localizedDescription
		}
	}

	public func openChapter(
		at index: Int,
		anchor: String? = nil,
		restoreCharacterOffset: Int? = nil
	) async {
		guard let bookSession, spineItems.indices.contains(index) else { return }
		// Stop any active utterance from the previous chapter immediately before async load
		let shouldAutoPlayAfterLoad = pendingAutoPlayTTSOnLoad
		speechEngine.stop()
		pendingAutoPlayTTSOnLoad = shouldAutoPlayAfterLoad
		if let manga {
			await progressManager.flush(manga: manga)
		}

		isLoading = true
		errorMessage = nil
		do {
			let content = try await bookSession.loadChapter(atSpineIndex: index)
			var images: [String: UIImage] = [:]
			for block in content.blocks {
				if case .image(let path, _) = block.kind, images[path] == nil {
					if let img = try? await bookSession.loadImage(at: path) {
						images[path] = img
					}
				}
			}

			self.currentChapterIndex = index
			self.currentContent = content
			self.highlights = (try? await highlightStore?.fetch(mangaId: mangaId, chapterId: Int64(index))) ?? []
			self.activeSelection = nil
			self.loadedImages = images
			self.pendingScrollToAnchor = anchor
			self.pendingRestoreCharacterOffset = anchor == nil ? restoreCharacterOffset : nil
			self.currentCharacterOffset = restoreCharacterOffset ?? 0
			self.isLoading = false

			// Segment immediately with fallback offsets so headless tests & fast TTS work even before UI layout
			let fallbackRanges = content.blocks.map { _ in NSRange(location: 0, length: 0) }
			let segments = NovelSpeechSegmenter.segment(content: content, blockCharacterRanges: fallbackRanges)
			self.speechEngine.load(
				segments: segments,
				bookTitle: document?.metadata.title ?? manga?.title ?? "Book",
				chapterTitle: currentChapterTitle,
				startAtCharacterOffset: currentCharacterOffset
			)
			if pendingAutoPlayTTSOnLoad {
				pendingAutoPlayTTSOnLoad = false
				speechEngine.play(fromSegmentIndex: 0)
			}
		} catch {
			self.isLoading = false
			self.errorMessage = error.localizedDescription
		}
	}

	public func goToPreviousChapter() async {
		guard hasPreviousChapter else { return }
		await openChapter(at: currentChapterIndex - 1)
	}

	public func goToNextChapter() async {
		guard hasNextChapter else { return }
		await openChapter(at: currentChapterIndex + 1)
	}

	public func navigateToTOCEntry(_ entry: EPUBTOCEntry) async {
		if let idx = spineItems.firstIndex(where: { $0.href == entry.href }) {
			await openChapter(at: idx, anchor: entry.anchor)
		}
	}

	public func handleInternalLink(_ href: String) async {
		let parts = href.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
		let path = String(parts[0])
		let anchor = parts.count > 1 ? String(parts[1]) : nil

		if path.isEmpty, let anchor {
			pendingScrollToAnchor = anchor
			return
		}
		if let idx = spineItems.firstIndex(where: { $0.href == path }) {
			if idx == currentChapterIndex {
				pendingScrollToAnchor = anchor
			} else {
				await openChapter(at: idx, anchor: anchor)
			}
		}
	}

	private var pendingSaveTask: Task<Void, Never>?

	public func onScrollChanged(characterOffset: Int, totalCharacters: Int, scrollFraction: Double) {
		self.currentCharacterOffset = max(0, characterOffset)
		self.currentScrollFraction = min(1.0, max(0.0, scrollFraction))
		guard let manga else { return }
		let totalChars = max(1, totalCharacters)
		let chapterIdx = currentChapterIndex
		let totalChapters = max(1, spineItems.count)
		let scroll = Float(currentScrollFraction)
		let previousTask = pendingSaveTask
		pendingSaveTask = Task {
			await previousTask?.value
			await progressManager.scheduleSave(
				manga: manga,
				chapterId: Int64(chapterIdx),
				page: max(0, characterOffset),
				totalPages: totalChars,
				chapterIndex: chapterIdx,
				totalChapters: totalChapters,
				scroll: scroll
			)
		}
	}

	public func addHighlightFromSelection(color: Int = 0) async {
		guard let selection = activeSelection, !selection.quote.isEmpty else { return }
		let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
		let record = TextHighlightRecord(
			mangaId: mangaId,
			chapterId: Int64(currentChapterIndex),
			startBlock: selection.startBlock,
			startOffset: selection.startOffset,
			endBlock: selection.endBlock,
			endOffset: selection.endOffset,
			color: color,
			note: nil,
			quote: selection.quote,
			createdAt: nowMs
		)
		if let highlightStore, let saved = try? await highlightStore.insert(record) {
			highlights.append(saved)
		} else {
			highlights.append(record)
		}
		activeSelection = nil
	}

	public func deleteHighlight(id: Int64) async {
		highlights.removeAll { $0.id == id }
		try? await highlightStore?.delete(id: id)
	}

	public func toggleToolbar() {
		isToolbarVisible.toggle()
	}

	public func updateNovelPreferences(_ transform: (inout NovelReaderPreferences) -> Void) {
		var draft = novelPreferences
		transform(&draft)
		switch preferenceEditScope {
		case .global:
			appSettings.novelFontFamilyRaw = draft.fontFamily.rawValue
			appSettings.novelFontSize = draft.fontSize
			appSettings.novelLineSpacing = draft.lineSpacing
			appSettings.novelParagraphSpacing = draft.paragraphSpacing
			appSettings.novelTextAlignmentRaw = draft.textAlignment.rawValue
			appSettings.novelHorizontalMargin = draft.horizontalMargin
			appSettings.novelThemeRaw = draft.theme.rawValue
			reapplyPreferences()
		case .perManga:
			var record = mangaOverrides ?? ReaderMangaPrefsRecord(mangaId: mangaId)
			if draft.fontFamily != novelPreferences.fontFamily { record.novelFontFamily = draft.fontFamily.rawValue }
			if draft.fontSize != novelPreferences.fontSize { record.novelFontSize = draft.fontSize }
			if draft.lineSpacing != novelPreferences.lineSpacing { record.novelLineSpacing = draft.lineSpacing }
			if draft.paragraphSpacing != novelPreferences.paragraphSpacing { record.novelParagraphSpacing = draft.paragraphSpacing }
			if draft.textAlignment != novelPreferences.textAlignment { record.novelTextAlignment = draft.textAlignment.rawValue }
			if draft.horizontalMargin != novelPreferences.horizontalMargin { record.novelHorizontalMargin = draft.horizontalMargin }
			if draft.theme != novelPreferences.theme { record.novelTheme = draft.theme.rawValue }
			mangaOverrides = record
			reapplyPreferences()
			enqueuePrefsPersist { [readerPrefsStore] in
				try? await readerPrefsStore?.upsert(record)
			}
		}
	}

	public func resetFieldToGlobal(_ field: ReaderPreferenceField) {
		guard let current = mangaOverrides else { return }
		let updated = ReaderPreferenceResolver.clearingField(field, in: current)
		let global = GlobalReaderPreferences.from(appSettings: appSettings)
		let check = ReaderPreferenceResolver.resolve(global: global, overrides: updated)
		if check.hasAnyOverride {
			mangaOverrides = updated
			reapplyPreferences()
			enqueuePrefsPersist { [readerPrefsStore] in
				try? await readerPrefsStore?.upsert(updated)
			}
		} else {
			mangaOverrides = nil
			reapplyPreferences()
			enqueuePrefsPersist { [readerPrefsStore, mangaId] in
				try? await readerPrefsStore?.delete(mangaId: mangaId)
			}
		}
	}

	public func resetAllMangaOverrides() {
		mangaOverrides = nil
		reapplyPreferences()
		enqueuePrefsPersist { [readerPrefsStore, mangaId] in
			try? await readerPrefsStore?.delete(mangaId: mangaId)
		}
	}

	public func resetGlobalDefaults() {
		appSettings.resetReaderDefaults()
		reapplyPreferences()
	}

	public func updateBlockCharacterRanges(_ ranges: [NSRange], totalCharacters: Int) {
		self.totalChapterCharacters = max(1, totalCharacters)
		guard let content = currentContent else { return }
		let segments = NovelSpeechSegmenter.segment(content: content, blockCharacterRanges: ranges)
		let wasPlaying = speechEngine.state == .playing
		let currentSegIdx = speechEngine.currentSegmentIndex
		speechEngine.load(
			segments: segments,
			bookTitle: document?.metadata.title ?? manga?.title ?? "Book",
			chapterTitle: currentChapterTitle,
			startAtCharacterOffset: currentCharacterOffset
		)
		if wasPlaying, segments.indices.contains(currentSegIdx) {
			speechEngine.play(fromSegmentIndex: currentSegIdx)
		}
	}

	public func toggleTTS() {
		if speechEngine.state == .playing {
			speechEngine.pause()
		} else if speechEngine.state == .paused {
			speechEngine.resume()
		} else {
			isTTSControlsVisible = true
			speechEngine.play()
		}
	}

	public func updateTTSPreferences(_ transform: (inout NovelTTSPreferences) -> Void) {
		var draft = ttsPreferences
		transform(&draft)
		switch preferenceEditScope {
		case .global:
			appSettings.ttsVoiceIdentifier = draft.voiceIdentifier
			appSettings.ttsLanguageCode = draft.languageCode
			appSettings.ttsSpeakingRate = Double(draft.speakingRate)
			appSettings.ttsPitchMultiplier = Double(draft.pitchMultiplier)
			appSettings.ttsAutoNextChapter = draft.autoNextChapter
			appSettings.ttsAutoScroll = draft.autoScroll
			appSettings.ttsSentenceHighlighting = draft.sentenceHighlighting
			reapplyPreferences()
		case .perManga:
			var record = mangaOverrides ?? ReaderMangaPrefsRecord(mangaId: mangaId)
			if draft.voiceIdentifier != ttsPreferences.voiceIdentifier { record.ttsVoiceIdentifier = draft.voiceIdentifier }
			if draft.languageCode != ttsPreferences.languageCode { record.ttsLanguageCode = draft.languageCode }
			if draft.speakingRate != ttsPreferences.speakingRate { record.ttsSpeakingRate = Double(draft.speakingRate) }
			if draft.pitchMultiplier != ttsPreferences.pitchMultiplier { record.ttsPitchMultiplier = Double(draft.pitchMultiplier) }
			if draft.autoNextChapter != ttsPreferences.autoNextChapter { record.ttsAutoNextChapter = draft.autoNextChapter }
			if draft.autoScroll != ttsPreferences.autoScroll { record.ttsAutoScroll = draft.autoScroll }
			if draft.sentenceHighlighting != ttsPreferences.sentenceHighlighting { record.ttsSentenceHighlighting = draft.sentenceHighlighting }
			mangaOverrides = record
			reapplyPreferences()
			enqueuePrefsPersist { [readerPrefsStore] in
				try? await readerPrefsStore?.upsert(record)
			}
		}
	}

	public func closeReader() async {
		speechEngine.stop()
		await pendingSaveTask?.value
		pendingSaveTask = nil
		if let manga {
			await progressManager.flush(manga: manga)
		}
	}

	private func reapplyPreferences() {
		let resolved = ReaderPreferenceResolver.resolve(
			global: GlobalReaderPreferences.from(appSettings: appSettings),
			overrides: mangaOverrides
		)
		resolvedPreferences = resolved
		novelPreferences = resolved.novel
		ttsPreferences = resolved.tts
		speechEngine.updatePreferences(resolved.tts)
	}

	private func enqueuePrefsPersist(_ operation: @escaping @Sendable () async -> Void) {
		let previous = prefsPersistTask
		prefsPersistTask = Task {
			await previous?.value
			await operation()
		}
	}

	private func resolveEPUBURL(from manga: Manga) -> URL {
		if manga.url.hasPrefix("file://"), let url = URL(string: manga.url) {
			return url
		}
		return URL(fileURLWithPath: manga.url)
	}

	private func findTOCEntry(href: String, in entries: [EPUBTOCEntry]) -> EPUBTOCEntry? {
		for entry in entries {
			if entry.href == href { return entry }
			if let child = findTOCEntry(href: href, in: entry.children) {
				return child
			}
		}
		return nil
	}
}

private extension Array {
	subscript(safe index: Int) -> Element? {
		indices.contains(index) ? self[index] : nil
	}
}

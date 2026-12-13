import Foundation
import KotatsuCore
import KotatsuDatabase

public enum ReaderPreferenceField: String, CaseIterable, Sendable {
	case readerMode
	case zoomMode
	case background
	case doublePageOnLandscape
	case pageGap
	case preloadCount
	case showPageNumbers
	case keepScreenAwake
	case isFullscreen
	case maxZoomScale
	case doubleTapZoomScale
	case resetZoomOnPageChange
	case isTapZonesEnabled
	case tapZoneEdgeWidth
	case tapZoneCenterAction
	case isFilterEnabled
	case filterBrightness
	case filterContrast
	case filterSaturation
	case filterGrayscale
	case filterSepia
	case filterInverted
	case scribbleBrushSize
	case scribbleColorMode
	case novelFontFamily
	case novelFontSize
	case novelLineSpacing
	case novelParagraphSpacing
	case novelTextAlignment
	case novelHorizontalMargin
	case novelTheme
	case ttsVoiceIdentifier
	case ttsLanguageCode
	case ttsSpeakingRate
	case ttsPitchMultiplier
	case ttsAutoNextChapter
	case ttsAutoScroll
	case ttsSentenceHighlighting
}

public enum ReaderPreferenceSource: Equatable, Sendable {
	case global
	case mangaOverride
}

public enum PreferenceEditScope: String, CaseIterable, Sendable {
	case perManga = "This Manga"
	case global = "Global Defaults"
}

public struct GlobalReaderPreferences: Equatable, Sendable {
	public var mode: ReaderMode
	public var zoomMode: ZoomModePreference
	public var background: ReaderBackgroundPreference
	public var doublePageOnLandscape: Bool
	public var pageGap: Double
	public var preloadCount: Int
	public var showPageNumbers: Bool
	public var keepScreenAwake: Bool
	public var isFullscreen: Bool
	public var brightness: Double?
	public var maxZoomScale: Double
	public var doubleTapZoomScale: Double
	public var resetZoomOnPageChange: Bool
	public var isTapZonesEnabled: Bool
	public var tapZoneEdgeWidth: Double
	public var tapZoneCenterAction: TapAction
	public var imageFilter: ImageFilterConfiguration
	public var scribbleBrushSize: Double
	public var scribbleColorMode: EraseMaskColorMode
	public var novel: NovelReaderPreferences
	public var tts: NovelTTSPreferences

	public init(
		mode: ReaderMode = .standard,
		zoomMode: ZoomModePreference = .fitCenter,
		background: ReaderBackgroundPreference = .systemDefault,
		doublePageOnLandscape: Bool = false,
		pageGap: Double = 0,
		preloadCount: Int = 3,
		showPageNumbers: Bool = true,
		keepScreenAwake: Bool = true,
		isFullscreen: Bool = false,
		brightness: Double? = nil,
		maxZoomScale: Double = 5.0,
		doubleTapZoomScale: Double = 2.5,
		resetZoomOnPageChange: Bool = true,
		isTapZonesEnabled: Bool = true,
		tapZoneEdgeWidth: Double = 0.25,
		tapZoneCenterAction: TapAction = .toggleToolbar,
		imageFilter: ImageFilterConfiguration = .default,
		scribbleBrushSize: Double = 0.035,
		scribbleColorMode: EraseMaskColorMode = .backgroundMatch,
		novel: NovelReaderPreferences = NovelReaderPreferences(),
		tts: NovelTTSPreferences = NovelTTSPreferences()
	) {
		self.mode = mode
		self.zoomMode = zoomMode
		self.background = background
		self.doublePageOnLandscape = doublePageOnLandscape
		self.pageGap = pageGap
		self.preloadCount = preloadCount
		self.showPageNumbers = showPageNumbers
		self.keepScreenAwake = keepScreenAwake
		self.isFullscreen = isFullscreen
		self.brightness = brightness
		self.maxZoomScale = maxZoomScale
		self.doubleTapZoomScale = doubleTapZoomScale
		self.resetZoomOnPageChange = resetZoomOnPageChange
		self.isTapZonesEnabled = isTapZonesEnabled
		self.tapZoneEdgeWidth = tapZoneEdgeWidth
		self.tapZoneCenterAction = tapZoneCenterAction
		self.imageFilter = imageFilter
		self.scribbleBrushSize = scribbleBrushSize
		self.scribbleColorMode = scribbleColorMode
		self.novel = novel
		self.tts = tts
	}

	@MainActor
	public static func from(appSettings: AppSettings) -> GlobalReaderPreferences {
		GlobalReaderPreferences(
			mode: ReaderMode(rawValue: appSettings.defaultReaderMode.rawValue) ?? .standard,
			zoomMode: appSettings.readerZoomMode,
			background: appSettings.readerBackground,
			doublePageOnLandscape: appSettings.isReaderDoubleOnLandscape,
			pageGap: appSettings.readerPageGap,
			preloadCount: appSettings.readerPreloadCount,
			showPageNumbers: appSettings.showPageNumbers,
			keepScreenAwake: appSettings.isReaderKeepScreenOn,
			isFullscreen: appSettings.isReaderFullscreen,
			brightness: appSettings.readerBrightness,
			maxZoomScale: appSettings.readerMaxZoomScale,
			doubleTapZoomScale: appSettings.readerDoubleTapZoomScale,
			resetZoomOnPageChange: appSettings.resetZoomOnPageChange,
			isTapZonesEnabled: appSettings.isTapZonesEnabled,
			tapZoneEdgeWidth: appSettings.tapZoneEdgeWidth,
			tapZoneCenterAction: TapAction(rawValue: appSettings.tapZoneCenterActionRaw) ?? .toggleToolbar,
			imageFilter: ImageFilterConfiguration(
				isEnabled: appSettings.isImageFilterEnabled,
				brightness: appSettings.imageFilterBrightness,
				contrast: appSettings.imageFilterContrast,
				saturation: appSettings.imageFilterSaturation,
				isGrayscale: appSettings.imageFilterGrayscale,
				isSepia: appSettings.imageFilterSepia,
				isInverted: appSettings.imageFilterInverted
			),
			scribbleBrushSize: appSettings.scribbleBrushSize,
			scribbleColorMode: EraseMaskColorMode(rawValue: appSettings.scribbleColorModeRaw) ?? .backgroundMatch,
			novel: NovelReaderPreferences(
				fontFamily: NovelFontFamily(rawValue: appSettings.novelFontFamilyRaw) ?? .serif,
				fontSize: appSettings.novelFontSize,
				lineSpacing: appSettings.novelLineSpacing,
				paragraphSpacing: appSettings.novelParagraphSpacing,
				textAlignment: NovelTextAlignment(rawValue: appSettings.novelTextAlignmentRaw) ?? .natural,
				horizontalMargin: appSettings.novelHorizontalMargin,
				theme: NovelTheme(rawValue: appSettings.novelThemeRaw) ?? .light
			),
			tts: NovelTTSPreferences(
				voiceIdentifier: appSettings.ttsVoiceIdentifier,
				languageCode: appSettings.ttsLanguageCode,
				speakingRate: Float(appSettings.ttsSpeakingRate),
				pitchMultiplier: Float(appSettings.ttsPitchMultiplier),
				autoNextChapter: appSettings.ttsAutoNextChapter,
				autoScroll: appSettings.ttsAutoScroll,
				sentenceHighlighting: appSettings.ttsSentenceHighlighting
			)
		)
	}
}

public struct ResolvedReaderPreferences: Equatable, Sendable {
	public let snapshot: ReaderSettingsSnapshot
	public let scribbleBrushSize: Double
	public let scribbleColorMode: EraseMaskColorMode
	public let novel: NovelReaderPreferences
	public let tts: NovelTTSPreferences
	public let sources: [ReaderPreferenceField: ReaderPreferenceSource]

	public func isOverridden(_ field: ReaderPreferenceField) -> Bool {
		sources[field] == .mangaOverride
	}

	public var hasAnyOverride: Bool {
		sources.values.contains(.mangaOverride)
	}
}

public enum ReaderPreferenceResolver {
	/// Resolves effective preferences as `Per-Manga Override ?? Global Preference` field by field.
	public static func resolve(
		global: GlobalReaderPreferences,
		overrides: ReaderMangaPrefsRecord?
	) -> ResolvedReaderPreferences {
		var sources: [ReaderPreferenceField: ReaderPreferenceSource] = [:]

		func pick<T>(_ field: ReaderPreferenceField, _ overrideVal: T?, _ globalVal: T) -> T {
			if let overrideVal {
				sources[field] = .mangaOverride
				return overrideVal
			}
			sources[field] = .global
			return globalVal
		}

		func pickOptional<T>(_ field: ReaderPreferenceField, _ overrideVal: T?, _ globalVal: T?) -> T? {
			if let overrideVal {
				sources[field] = .mangaOverride
				return overrideVal
			}
			sources[field] = .global
			return globalVal
		}

		let resolvedMode = pick(
			.readerMode,
			overrides?.readerMode.flatMap(ReaderMode.init(rawValue:)),
			global.mode
		)
		let resolvedZoomMode = pick(
			.zoomMode,
			overrides?.zoomMode.flatMap(ZoomModePreference.init(rawValue:)),
			global.zoomMode
		)
		let resolvedBackground = pick(
			.background,
			overrides?.background.flatMap(ReaderBackgroundPreference.init(rawValue:)),
			global.background
		)
		let resolvedDoublePage = pick(.doublePageOnLandscape, overrides?.doublePageOnLandscape, global.doublePageOnLandscape)
		let resolvedPageGap = pick(.pageGap, overrides?.pageGap, global.pageGap)
		let resolvedPreload = pick(.preloadCount, overrides?.preloadCount, global.preloadCount)
		let resolvedShowPageNumbers = pick(.showPageNumbers, overrides?.showPageNumbers, global.showPageNumbers)
		let resolvedKeepAwake = pick(.keepScreenAwake, overrides?.keepScreenAwake, global.keepScreenAwake)
		let resolvedFullscreen = pick(.isFullscreen, overrides?.isFullscreen, global.isFullscreen)
		let resolvedMaxZoom = pick(.maxZoomScale, overrides?.maxZoomScale, global.maxZoomScale)
		let resolvedDoubleTapZoom = pick(.doubleTapZoomScale, overrides?.doubleTapZoomScale, global.doubleTapZoomScale)
		let resolvedResetZoom = pick(.resetZoomOnPageChange, overrides?.resetZoomOnPageChange, global.resetZoomOnPageChange)
		let resolvedTapZones = pick(.isTapZonesEnabled, overrides?.isTapZonesEnabled, global.isTapZonesEnabled)
		let resolvedEdgeWidth = pick(.tapZoneEdgeWidth, overrides?.tapZoneEdgeWidth, global.tapZoneEdgeWidth)
		let resolvedCenterAction = pick(
			.tapZoneCenterAction,
			overrides?.tapZoneCenterAction.flatMap(TapAction.init(rawValue:)),
			global.tapZoneCenterAction
		)

		let filter = ImageFilterConfiguration(
			isEnabled: pick(.isFilterEnabled, overrides?.isFilterEnabled, global.imageFilter.isEnabled),
			brightness: pick(.filterBrightness, overrides?.cfBrightness, global.imageFilter.brightness),
			contrast: pick(.filterContrast, overrides?.cfContrast, global.imageFilter.contrast),
			saturation: pick(.filterSaturation, overrides?.cfSaturation, global.imageFilter.saturation),
			isGrayscale: pick(.filterGrayscale, overrides?.cfGrayscale, global.imageFilter.isGrayscale),
			isSepia: pick(.filterSepia, overrides?.cfSepia, global.imageFilter.isSepia),
			isInverted: pick(.filterInverted, overrides?.cfInvert, global.imageFilter.isInverted)
		)

		let brushSize = pick(.scribbleBrushSize, overrides?.scribbleBrushSize, global.scribbleBrushSize)
		let colorMode = pick(
			.scribbleColorMode,
			overrides?.scribbleColorMode.flatMap(EraseMaskColorMode.init(rawValue:)),
			global.scribbleColorMode
		)

		let novelPrefs = NovelReaderPreferences(
			fontFamily: pick(.novelFontFamily, overrides?.novelFontFamily.flatMap(NovelFontFamily.init(rawValue:)), global.novel.fontFamily),
			fontSize: pick(.novelFontSize, overrides?.novelFontSize, global.novel.fontSize),
			lineSpacing: pick(.novelLineSpacing, overrides?.novelLineSpacing, global.novel.lineSpacing),
			paragraphSpacing: pick(.novelParagraphSpacing, overrides?.novelParagraphSpacing, global.novel.paragraphSpacing),
			textAlignment: pick(.novelTextAlignment, overrides?.novelTextAlignment.flatMap(NovelTextAlignment.init(rawValue:)), global.novel.textAlignment),
			horizontalMargin: pick(.novelHorizontalMargin, overrides?.novelHorizontalMargin, global.novel.horizontalMargin),
			theme: pick(.novelTheme, overrides?.novelTheme.flatMap(NovelTheme.init(rawValue:)), global.novel.theme)
		)

		let ttsPrefs = NovelTTSPreferences(
			voiceIdentifier: pickOptional(.ttsVoiceIdentifier, overrides?.ttsVoiceIdentifier, global.tts.voiceIdentifier),
			languageCode: pick(.ttsLanguageCode, overrides?.ttsLanguageCode, global.tts.languageCode),
			speakingRate: pick(.ttsSpeakingRate, overrides?.ttsSpeakingRate.map(Float.init), global.tts.speakingRate),
			pitchMultiplier: pick(.ttsPitchMultiplier, overrides?.ttsPitchMultiplier.map(Float.init), global.tts.pitchMultiplier),
			autoNextChapter: pick(.ttsAutoNextChapter, overrides?.ttsAutoNextChapter, global.tts.autoNextChapter),
			autoScroll: pick(.ttsAutoScroll, overrides?.ttsAutoScroll, global.tts.autoScroll),
			sentenceHighlighting: pick(.ttsSentenceHighlighting, overrides?.ttsSentenceHighlighting, global.tts.sentenceHighlighting)
		)

		let snapshot = ReaderSettingsSnapshot(
			mode: resolvedMode,
			zoomMode: resolvedZoomMode,
			background: resolvedBackground,
			doublePageOnLandscape: resolvedDoublePage,
			pageGap: resolvedPageGap,
			preloadCount: resolvedPreload,
			showPageNumbers: resolvedShowPageNumbers,
			keepScreenAwake: resolvedKeepAwake,
			isFullscreen: resolvedFullscreen,
			brightness: global.brightness,
			maxZoomScale: resolvedMaxZoom,
			doubleTapZoomScale: resolvedDoubleTapZoom,
			resetZoomOnPageChange: resolvedResetZoom,
			isTapZonesEnabled: resolvedTapZones,
			tapZoneEdgeWidth: resolvedEdgeWidth,
			tapZoneCenterAction: resolvedCenterAction,
			imageFilter: filter
		)

		return ResolvedReaderPreferences(
			snapshot: snapshot,
			scribbleBrushSize: brushSize,
			scribbleColorMode: colorMode,
			novel: novelPrefs,
			tts: ttsPrefs,
			sources: sources
		)
	}

	public static func clearingField(
		_ field: ReaderPreferenceField,
		in record: ReaderMangaPrefsRecord
	) -> ReaderMangaPrefsRecord {
		var copy = record
		switch field {
		case .readerMode: copy.readerMode = nil
		case .zoomMode: copy.zoomMode = nil
		case .background: copy.background = nil
		case .doublePageOnLandscape: copy.doublePageOnLandscape = nil
		case .pageGap: copy.pageGap = nil
		case .preloadCount: copy.preloadCount = nil
		case .showPageNumbers: copy.showPageNumbers = nil
		case .keepScreenAwake: copy.keepScreenAwake = nil
		case .isFullscreen: copy.isFullscreen = nil
		case .maxZoomScale: copy.maxZoomScale = nil
		case .doubleTapZoomScale: copy.doubleTapZoomScale = nil
		case .resetZoomOnPageChange: copy.resetZoomOnPageChange = nil
		case .isTapZonesEnabled: copy.isTapZonesEnabled = nil
		case .tapZoneEdgeWidth: copy.tapZoneEdgeWidth = nil
		case .tapZoneCenterAction: copy.tapZoneCenterAction = nil
		case .isFilterEnabled: copy.isFilterEnabled = nil
		case .filterBrightness: copy.cfBrightness = nil
		case .filterContrast: copy.cfContrast = nil
		case .filterSaturation: copy.cfSaturation = nil
		case .filterGrayscale: copy.cfGrayscale = nil
		case .filterSepia: copy.cfSepia = nil
		case .filterInverted: copy.cfInvert = nil
		case .scribbleBrushSize: copy.scribbleBrushSize = nil
		case .scribbleColorMode: copy.scribbleColorMode = nil
		case .novelFontFamily: copy.novelFontFamily = nil
		case .novelFontSize: copy.novelFontSize = nil
		case .novelLineSpacing: copy.novelLineSpacing = nil
		case .novelParagraphSpacing: copy.novelParagraphSpacing = nil
		case .novelTextAlignment: copy.novelTextAlignment = nil
		case .novelHorizontalMargin: copy.novelHorizontalMargin = nil
		case .novelTheme: copy.novelTheme = nil
		case .ttsVoiceIdentifier: copy.ttsVoiceIdentifier = nil
		case .ttsLanguageCode: copy.ttsLanguageCode = nil
		case .ttsSpeakingRate: copy.ttsSpeakingRate = nil
		case .ttsPitchMultiplier: copy.ttsPitchMultiplier = nil
		case .ttsAutoNextChapter: copy.ttsAutoNextChapter = nil
		case .ttsAutoScroll: copy.ttsAutoScroll = nil
		case .ttsSentenceHighlighting: copy.ttsSentenceHighlighting = nil
		}
		return copy
	}
}

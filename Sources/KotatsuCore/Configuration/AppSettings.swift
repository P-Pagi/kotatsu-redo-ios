import Foundation
import Observation

public enum ReaderModePreference: Int, Codable, Sendable, CaseIterable {
	case standard = 0
	case reversed = 1
	case webtoon = 2
	case vertical = 3
}

public enum ListModePreference: String, Codable, Sendable, CaseIterable {
	case list = "LIST"
	case detailedList = "DETAILED_LIST"
	case grid = "GRID"
}

public enum ThemeModePreference: Int, Codable, Sendable, CaseIterable {
	case system = 0
	case light = 1
	case dark = 2
}

public enum DoHProviderPreference: String, Codable, Sendable, CaseIterable {
	case none = "NONE"
	case google = "GOOGLE"
	case cloudflare = "CLOUDFLARE"
	case adguard = "ADGUARD"
	case zeroMs = "ZERO_MS"
}

public enum ZoomModePreference: String, Codable, Sendable, CaseIterable {
	case fitCenter = "FIT_CENTER"
	case fitWidth = "FIT_WIDTH"
	case fitHeight = "FIT_HEIGHT"
	case fitScreen = "FIT_SCREEN"
}

public enum ReaderBackgroundPreference: String, Codable, Sendable, CaseIterable {
	case systemDefault = "DEFAULT"
	case black = "BLACK"
	case white = "WHITE"
	case sepia = "SEPIA"
}

@Observable
public final class AppSettings: @unchecked Sendable {
	private enum Keys {
		static let theme = "theme"
		static let listMode = "list_mode_2"
		static let gridSize = "grid_size"
		static let readerMode = "reader_mode"
		static let readerModeDetect = "reader_mode_detect"
		static let readerDoublePages = "reader_double_pages"
		static let readerFullscreen = "reader_fullscreen"
		static let readerScreenOn = "reader_screen_on"
		static let isIncognito = "incognito"
		static let isNsfwDisabled = "no_nsfw"
		static let isTrackerEnabled = "tracker_enabled"
		static let trackerWifiOnly = "tracker_wifi"
		static let dohProvider = "doh"
		static let sslBypass = "ssl_bypass"
		static let syncPeriodHours = "sync_period"
		static let navMain = "nav_main"
		static let zoomMode = "zoom_mode"
		static let readerBackground = "reader_background"
		static let readerPageGap = "webtoon_gaps"
		static let readerPreloadCount = "reader_preload_count"
		static let showPageNumbers = "pages_numbers"
		static let readerBrightness = "reader_brightness"
		static let maxZoomScale = "reader_max_zoom"
		static let doubleTapZoomScale = "reader_double_tap_zoom"
		static let resetZoomOnPageChange = "reader_reset_zoom_on_page"
		static let isTapZonesEnabled = "reader_tap_zones_enabled"
		static let tapZoneEdgeWidth = "reader_tap_zone_edge_width"
		static let tapZoneCenterAction = "reader_tap_zone_center_action"
		static let filterEnabled = "reader_filter_enabled"
		static let filterBrightness = "cf_brightness"
		static let filterContrast = "cf_contrast"
		static let filterSaturation = "cf_saturation"
		static let filterGrayscale = "cf_grayscale"
		static let filterSepia = "cf_book"
		static let filterInverted = "cf_inverted"
		static let scribbleBrushSize = "scribble_brush_size"
		static let scribbleColorMode = "scribble_color_mode"
		static let novelFontFamily = "novel_font_family"
		static let novelFontSize = "novel_font_size"
		static let novelLineSpacing = "novel_line_spacing"
		static let novelParagraphSpacing = "novel_paragraph_spacing"
		static let novelTextAlignment = "novel_text_alignment"
		static let novelHorizontalMargin = "novel_horizontal_margin"
		static let novelTheme = "novel_theme"
		static let ttsVoiceIdentifier = "tts_voice_identifier"
		static let ttsLanguageCode = "tts_language_code"
		static let ttsSpeakingRate = "tts_speaking_rate"
		static let ttsPitchMultiplier = "tts_pitch_multiplier"
		static let ttsAutoNextChapter = "tts_auto_next_chapter"
		static let ttsAutoScroll = "tts_auto_scroll"
		static let ttsSentenceHighlighting = "tts_sentence_highlighting"
		static let autoNextChapter = "reader_auto_next_chapter"
	}

	private let defaults: UserDefaults

	public var themeMode: ThemeModePreference {
		didSet { defaults.set(themeMode.rawValue, forKey: Keys.theme) }
	}

	public var listMode: ListModePreference {
		didSet { defaults.set(listMode.rawValue, forKey: Keys.listMode) }
	}

	public var gridSizePercent: Int {
		didSet { defaults.set(gridSizePercent, forKey: Keys.gridSize) }
	}

	public var defaultReaderMode: ReaderModePreference {
		didSet { defaults.set(defaultReaderMode.rawValue, forKey: Keys.readerMode) }
	}

	public var isReaderModeAutoDetectEnabled: Bool {
		didSet { defaults.set(isReaderModeAutoDetectEnabled, forKey: Keys.readerModeDetect) }
	}

	public var isReaderDoubleOnLandscape: Bool {
		didSet { defaults.set(isReaderDoubleOnLandscape, forKey: Keys.readerDoublePages) }
	}

	public var isReaderFullscreen: Bool {
		didSet { defaults.set(isReaderFullscreen, forKey: Keys.readerFullscreen) }
	}

	public var isReaderKeepScreenOn: Bool {
		didSet { defaults.set(isReaderKeepScreenOn, forKey: Keys.readerScreenOn) }
	}

	public var isIncognitoModeEnabled: Bool {
		didSet { defaults.set(isIncognitoModeEnabled, forKey: Keys.isIncognito) }
	}

	public var isNsfwContentDisabled: Bool {
		didSet { defaults.set(isNsfwContentDisabled, forKey: Keys.isNsfwDisabled) }
	}

	public var isTrackerEnabled: Bool {
		didSet { defaults.set(isTrackerEnabled, forKey: Keys.isTrackerEnabled) }
	}

	public var isTrackerWifiOnly: Bool {
		didSet { defaults.set(isTrackerWifiOnly, forKey: Keys.trackerWifiOnly) }
	}

	public var dohProvider: DoHProviderPreference {
		didSet { defaults.set(dohProvider.rawValue, forKey: Keys.dohProvider) }
	}

	public var isSSLBypassEnabled: Bool {
		didSet { defaults.set(isSSLBypassEnabled, forKey: Keys.sslBypass) }
	}

	public var syncPeriodHours: Int {
		didSet { defaults.set(syncPeriodHours, forKey: Keys.syncPeriodHours) }
	}

	public var mainNavItems: [NavItem] {
		didSet {
			defaults.set(mainNavItems.map(\.rawValue), forKey: Keys.navMain)
		}
	}

	public var readerZoomMode: ZoomModePreference {
		didSet { defaults.set(readerZoomMode.rawValue, forKey: Keys.zoomMode) }
	}

	public var readerBackground: ReaderBackgroundPreference {
		didSet { defaults.set(readerBackground.rawValue, forKey: Keys.readerBackground) }
	}

	public var readerPageGap: Double {
		didSet { defaults.set(readerPageGap, forKey: Keys.readerPageGap) }
	}

	public var readerPreloadCount: Int {
		didSet { defaults.set(readerPreloadCount, forKey: Keys.readerPreloadCount) }
	}

	public var showPageNumbers: Bool {
		didSet { defaults.set(showPageNumbers, forKey: Keys.showPageNumbers) }
	}

	public var readerBrightness: Double? {
		didSet {
			if let readerBrightness {
				defaults.set(readerBrightness, forKey: Keys.readerBrightness)
			} else {
				defaults.removeObject(forKey: Keys.readerBrightness)
			}
		}
	}

	public var readerMaxZoomScale: Double {
		didSet { defaults.set(readerMaxZoomScale, forKey: Keys.maxZoomScale) }
	}

	public var readerDoubleTapZoomScale: Double {
		didSet { defaults.set(readerDoubleTapZoomScale, forKey: Keys.doubleTapZoomScale) }
	}

	public var resetZoomOnPageChange: Bool {
		didSet { defaults.set(resetZoomOnPageChange, forKey: Keys.resetZoomOnPageChange) }
	}

	public var isTapZonesEnabled: Bool {
		didSet { defaults.set(isTapZonesEnabled, forKey: Keys.isTapZonesEnabled) }
	}

	public var tapZoneEdgeWidth: Double {
		didSet { defaults.set(tapZoneEdgeWidth, forKey: Keys.tapZoneEdgeWidth) }
	}

	public var tapZoneCenterActionRaw: String {
		didSet { defaults.set(tapZoneCenterActionRaw, forKey: Keys.tapZoneCenterAction) }
	}

	public var isImageFilterEnabled: Bool {
		didSet { defaults.set(isImageFilterEnabled, forKey: Keys.filterEnabled) }
	}

	public var imageFilterBrightness: Double {
		didSet { defaults.set(imageFilterBrightness, forKey: Keys.filterBrightness) }
	}

	public var imageFilterContrast: Double {
		didSet { defaults.set(imageFilterContrast, forKey: Keys.filterContrast) }
	}

	public var imageFilterSaturation: Double {
		didSet { defaults.set(imageFilterSaturation, forKey: Keys.filterSaturation) }
	}

	public var imageFilterGrayscale: Bool {
		didSet { defaults.set(imageFilterGrayscale, forKey: Keys.filterGrayscale) }
	}

	public var imageFilterSepia: Bool {
		didSet { defaults.set(imageFilterSepia, forKey: Keys.filterSepia) }
	}

	public var imageFilterInverted: Bool {
		didSet { defaults.set(imageFilterInverted, forKey: Keys.filterInverted) }
	}

	public var scribbleBrushSize: Double {
		didSet { defaults.set(scribbleBrushSize, forKey: Keys.scribbleBrushSize) }
	}

	public var scribbleColorModeRaw: Int {
		didSet { defaults.set(scribbleColorModeRaw, forKey: Keys.scribbleColorMode) }
	}

	public var novelFontFamilyRaw: Int {
		didSet { defaults.set(novelFontFamilyRaw, forKey: Keys.novelFontFamily) }
	}

	public var novelFontSize: Double {
		didSet { defaults.set(novelFontSize, forKey: Keys.novelFontSize) }
	}

	public var novelLineSpacing: Double {
		didSet { defaults.set(novelLineSpacing, forKey: Keys.novelLineSpacing) }
	}

	public var novelParagraphSpacing: Double {
		didSet { defaults.set(novelParagraphSpacing, forKey: Keys.novelParagraphSpacing) }
	}

	public var novelTextAlignmentRaw: Int {
		didSet { defaults.set(novelTextAlignmentRaw, forKey: Keys.novelTextAlignment) }
	}

	public var novelHorizontalMargin: Double {
		didSet { defaults.set(novelHorizontalMargin, forKey: Keys.novelHorizontalMargin) }
	}

	public var novelThemeRaw: Int {
		didSet { defaults.set(novelThemeRaw, forKey: Keys.novelTheme) }
	}

	public var ttsVoiceIdentifier: String? {
		didSet {
			if let ttsVoiceIdentifier {
				defaults.set(ttsVoiceIdentifier, forKey: Keys.ttsVoiceIdentifier)
			} else {
				defaults.removeObject(forKey: Keys.ttsVoiceIdentifier)
			}
		}
	}

	public var ttsLanguageCode: String {
		didSet { defaults.set(ttsLanguageCode, forKey: Keys.ttsLanguageCode) }
	}

	public var ttsSpeakingRate: Double {
		didSet { defaults.set(ttsSpeakingRate, forKey: Keys.ttsSpeakingRate) }
	}

	public var ttsPitchMultiplier: Double {
		didSet { defaults.set(ttsPitchMultiplier, forKey: Keys.ttsPitchMultiplier) }
	}

	public var ttsAutoNextChapter: Bool {
		didSet { defaults.set(ttsAutoNextChapter, forKey: Keys.ttsAutoNextChapter) }
	}

	public var ttsAutoScroll: Bool {
		didSet { defaults.set(ttsAutoScroll, forKey: Keys.ttsAutoScroll) }
	}

	public var ttsSentenceHighlighting: Bool {
		didSet { defaults.set(ttsSentenceHighlighting, forKey: Keys.ttsSentenceHighlighting) }
	}

	public var autoNextChapter: Bool {
		didSet { defaults.set(autoNextChapter, forKey: Keys.autoNextChapter) }
	}

	public init(userDefaults: UserDefaults = .standard) {
		self.defaults = userDefaults

		if let rawTheme = userDefaults.object(forKey: Keys.theme) as? Int,
		   let parsedTheme = ThemeModePreference(rawValue: rawTheme) {
			self.themeMode = parsedTheme
		} else {
			// Light appearance as the initial default per Phase 1 specification
			self.themeMode = .light
		}

		if let rawList = userDefaults.string(forKey: Keys.listMode),
		   let parsedList = ListModePreference(rawValue: rawList) {
			self.listMode = parsedList
		} else {
			self.listMode = .grid
		}

		let storedGrid = userDefaults.integer(forKey: Keys.gridSize)
		self.gridSizePercent = storedGrid > 0 ? storedGrid : 100

		let rawReader = userDefaults.object(forKey: Keys.readerMode) as? Int ?? ReaderModePreference.standard.rawValue
		self.defaultReaderMode = ReaderModePreference(rawValue: rawReader) ?? .standard

		self.isReaderModeAutoDetectEnabled = userDefaults.object(forKey: Keys.readerModeDetect) as? Bool ?? true
		self.isReaderDoubleOnLandscape = userDefaults.object(forKey: Keys.readerDoublePages) as? Bool ?? false
		self.isReaderFullscreen = userDefaults.object(forKey: Keys.readerFullscreen) as? Bool ?? true
		self.isReaderKeepScreenOn = userDefaults.object(forKey: Keys.readerScreenOn) as? Bool ?? true
		self.isIncognitoModeEnabled = userDefaults.object(forKey: Keys.isIncognito) as? Bool ?? false
		self.isNsfwContentDisabled = userDefaults.object(forKey: Keys.isNsfwDisabled) as? Bool ?? false
		self.isTrackerEnabled = userDefaults.object(forKey: Keys.isTrackerEnabled) as? Bool ?? true
		self.isTrackerWifiOnly = userDefaults.object(forKey: Keys.trackerWifiOnly) as? Bool ?? false

		if let rawDoH = userDefaults.string(forKey: Keys.dohProvider),
		   let parsedDoH = DoHProviderPreference(rawValue: rawDoH) {
			self.dohProvider = parsedDoH
		} else {
			self.dohProvider = .none
		}

		self.isSSLBypassEnabled = userDefaults.object(forKey: Keys.sslBypass) as? Bool ?? false
		self.syncPeriodHours = userDefaults.object(forKey: Keys.syncPeriodHours) as? Int ?? 6

		if let rawNav = userDefaults.stringArray(forKey: Keys.navMain) {
			let parsed = rawNav.compactMap(NavItem.init(rawValue:))
			self.mainNavItems = parsed.isEmpty ? NavItem.phase1Defaults : parsed
		} else {
			self.mainNavItems = NavItem.phase1Defaults
		}

		self.readerZoomMode = userDefaults.string(forKey: Keys.zoomMode)
			.flatMap(ZoomModePreference.init(rawValue:)) ?? .fitCenter
		self.readerBackground = userDefaults.string(forKey: Keys.readerBackground)
			.flatMap(ReaderBackgroundPreference.init(rawValue:)) ?? .systemDefault
		self.readerPageGap = userDefaults.object(forKey: Keys.readerPageGap) as? Double ?? 0
		let storedPreload = userDefaults.integer(forKey: Keys.readerPreloadCount)
		self.readerPreloadCount = storedPreload > 0 ? storedPreload : 3
		self.showPageNumbers = userDefaults.object(forKey: Keys.showPageNumbers) as? Bool ?? true
		self.readerBrightness = userDefaults.object(forKey: Keys.readerBrightness) as? Double
		let storedMaxZoom = userDefaults.double(forKey: Keys.maxZoomScale)
		self.readerMaxZoomScale = storedMaxZoom > 1.0 ? storedMaxZoom : 5.0
		let storedDoubleTapZoom = userDefaults.double(forKey: Keys.doubleTapZoomScale)
		self.readerDoubleTapZoomScale = storedDoubleTapZoom > 1.0 ? storedDoubleTapZoom : 2.5
		self.resetZoomOnPageChange = userDefaults.object(forKey: Keys.resetZoomOnPageChange) as? Bool ?? true
		self.isTapZonesEnabled = userDefaults.object(forKey: Keys.isTapZonesEnabled) as? Bool ?? true
		let storedEdge = userDefaults.double(forKey: Keys.tapZoneEdgeWidth)
		self.tapZoneEdgeWidth = (storedEdge >= 0.1 && storedEdge <= 0.4) ? storedEdge : 0.25
		self.tapZoneCenterActionRaw = userDefaults.string(forKey: Keys.tapZoneCenterAction) ?? "TOGGLE_UI"
		self.isImageFilterEnabled = userDefaults.bool(forKey: Keys.filterEnabled)
		self.imageFilterBrightness = userDefaults.object(forKey: Keys.filterBrightness) as? Double ?? 0.0
		let storedContrast = userDefaults.object(forKey: Keys.filterContrast) as? Double ?? 1.0
		self.imageFilterContrast = storedContrast
		let storedSat = userDefaults.object(forKey: Keys.filterSaturation) as? Double ?? 1.0
		self.imageFilterSaturation = storedSat
		self.imageFilterGrayscale = userDefaults.bool(forKey: Keys.filterGrayscale)
		self.imageFilterSepia = userDefaults.bool(forKey: Keys.filterSepia)
		self.imageFilterInverted = userDefaults.bool(forKey: Keys.filterInverted)
		let storedBrush = userDefaults.double(forKey: Keys.scribbleBrushSize)
		self.scribbleBrushSize = (storedBrush >= 0.005 && storedBrush <= 0.15) ? storedBrush : 0.035
		self.scribbleColorModeRaw = userDefaults.integer(forKey: Keys.scribbleColorMode)

		self.novelFontFamilyRaw = userDefaults.integer(forKey: Keys.novelFontFamily)
		let storedFontSize = userDefaults.double(forKey: Keys.novelFontSize)
		self.novelFontSize = (storedFontSize >= 12 && storedFontSize <= 36) ? storedFontSize : 18
		let storedLine = userDefaults.double(forKey: Keys.novelLineSpacing)
		self.novelLineSpacing = (storedLine >= 1.0 && storedLine <= 2.5) ? storedLine : 1.45
		let storedPara = userDefaults.object(forKey: Keys.novelParagraphSpacing) as? Double ?? 12
		self.novelParagraphSpacing = storedPara
		self.novelTextAlignmentRaw = userDefaults.integer(forKey: Keys.novelTextAlignment)
		let storedMargin = userDefaults.object(forKey: Keys.novelHorizontalMargin) as? Double ?? 20
		self.novelHorizontalMargin = storedMargin
		self.novelThemeRaw = userDefaults.integer(forKey: Keys.novelTheme)

		self.ttsVoiceIdentifier = userDefaults.string(forKey: Keys.ttsVoiceIdentifier)
		self.ttsLanguageCode = userDefaults.string(forKey: Keys.ttsLanguageCode)
			?? Locale.current.language.languageCode?.identifier
			?? "en"
		let storedRate = userDefaults.object(forKey: Keys.ttsSpeakingRate) as? Double ?? 0.5
		self.ttsSpeakingRate = (storedRate >= 0.1 && storedRate <= 1.0) ? storedRate : 0.5
		let storedPitch = userDefaults.object(forKey: Keys.ttsPitchMultiplier) as? Double ?? 1.0
		self.ttsPitchMultiplier = (storedPitch >= 0.5 && storedPitch <= 2.0) ? storedPitch : 1.0
		self.ttsAutoNextChapter = userDefaults.object(forKey: Keys.ttsAutoNextChapter) as? Bool ?? true
		self.ttsAutoScroll = userDefaults.object(forKey: Keys.ttsAutoScroll) as? Bool ?? true
		self.ttsSentenceHighlighting = userDefaults.object(forKey: Keys.ttsSentenceHighlighting) as? Bool ?? true
		self.autoNextChapter = userDefaults.object(forKey: Keys.autoNextChapter) as? Bool ?? true
	}

	public func resetReaderDefaults() {
		defaultReaderMode = .standard
		isReaderModeAutoDetectEnabled = true
		isReaderDoubleOnLandscape = false
		isReaderFullscreen = false
		isReaderKeepScreenOn = true
		readerZoomMode = .fitCenter
		readerBackground = .systemDefault
		readerPageGap = 0
		readerPreloadCount = 3
		showPageNumbers = true
		readerBrightness = nil
		readerMaxZoomScale = 5.0
		readerDoubleTapZoomScale = 2.5
		resetZoomOnPageChange = true
		isTapZonesEnabled = true
		tapZoneEdgeWidth = 0.25
		tapZoneCenterActionRaw = "TOGGLE_UI"
		isImageFilterEnabled = false
		imageFilterBrightness = 0.0
		imageFilterContrast = 1.0
		imageFilterSaturation = 1.0
		imageFilterGrayscale = false
		imageFilterSepia = false
		imageFilterInverted = false
		scribbleBrushSize = 0.035
		scribbleColorModeRaw = 0
		novelFontFamilyRaw = 0
		novelFontSize = 18
		novelLineSpacing = 1.45
		novelParagraphSpacing = 12
		novelTextAlignmentRaw = 0
		novelHorizontalMargin = 20
		novelThemeRaw = 0
		ttsVoiceIdentifier = nil
		ttsLanguageCode = Locale.current.language.languageCode?.identifier ?? "en"
		ttsSpeakingRate = 0.5
		ttsPitchMultiplier = 1.0
		ttsAutoNextChapter = true
		ttsAutoScroll = true
		ttsSentenceHighlighting = true
		autoNextChapter = true
	}
}

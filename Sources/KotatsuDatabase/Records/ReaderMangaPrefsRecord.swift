import Foundation
import GRDB

public struct ReaderMangaPrefsRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "reader_manga_preferences"

	public var mangaId: Int64
	public var readerMode: Int?
	public var zoomMode: String?
	public var background: String?
	public var doublePageOnLandscape: Bool?
	public var pageGap: Double?
	public var preloadCount: Int?
	public var showPageNumbers: Bool?
	public var keepScreenAwake: Bool?
	public var isFullscreen: Bool?
	public var maxZoomScale: Double?
	public var doubleTapZoomScale: Double?
	public var resetZoomOnPageChange: Bool?
	public var isTapZonesEnabled: Bool?
	public var tapZoneEdgeWidth: Double?
	public var tapZoneCenterAction: String?
	public var isFilterEnabled: Bool?
	public var cfBrightness: Double?
	public var cfContrast: Double?
	public var cfSaturation: Double?
	public var cfGrayscale: Bool?
	public var cfSepia: Bool?
	public var cfInvert: Bool?
	public var scribbleBrushSize: Double?
	public var scribbleColorMode: Int?
	public var novelFontFamily: Int?
	public var novelFontSize: Double?
	public var novelLineSpacing: Double?
	public var novelParagraphSpacing: Double?
	public var novelTextAlignment: Int?
	public var novelHorizontalMargin: Double?
	public var novelTheme: Int?
	public var ttsVoiceIdentifier: String?
	public var ttsLanguageCode: String?
	public var ttsSpeakingRate: Double?
	public var ttsPitchMultiplier: Double?
	public var ttsAutoNextChapter: Bool?
	public var ttsAutoScroll: Bool?
	public var ttsSentenceHighlighting: Bool?
	public var createdAt: Int64
	public var updatedAt: Int64

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case readerMode = "reader_mode"
		case zoomMode = "zoom_mode"
		case background
		case doublePageOnLandscape = "double_page_on_landscape"
		case pageGap = "page_gap"
		case preloadCount = "preload_count"
		case showPageNumbers = "show_page_numbers"
		case keepScreenAwake = "keep_screen_awake"
		case isFullscreen = "is_fullscreen"
		case maxZoomScale = "max_zoom_scale"
		case doubleTapZoomScale = "double_tap_zoom_scale"
		case resetZoomOnPageChange = "reset_zoom_on_page_change"
		case isTapZonesEnabled = "is_tap_zones_enabled"
		case tapZoneEdgeWidth = "tap_zone_edge_width"
		case tapZoneCenterAction = "tap_zone_center_action"
		case isFilterEnabled = "is_filter_enabled"
		case cfBrightness = "cf_brightness"
		case cfContrast = "cf_contrast"
		case cfSaturation = "cf_saturation"
		case cfGrayscale = "cf_grayscale"
		case cfSepia = "cf_sepia"
		case cfInvert = "cf_invert"
		case scribbleBrushSize = "scribble_brush_size"
		case scribbleColorMode = "scribble_color_mode"
		case novelFontFamily = "novel_font_family"
		case novelFontSize = "novel_font_size"
		case novelLineSpacing = "novel_line_spacing"
		case novelParagraphSpacing = "novel_paragraph_spacing"
		case novelTextAlignment = "novel_text_alignment"
		case novelHorizontalMargin = "novel_horizontal_margin"
		case novelTheme = "novel_theme"
		case ttsVoiceIdentifier = "tts_voice_identifier"
		case ttsLanguageCode = "tts_language_code"
		case ttsSpeakingRate = "tts_speaking_rate"
		case ttsPitchMultiplier = "tts_pitch_multiplier"
		case ttsAutoNextChapter = "tts_auto_next_chapter"
		case ttsAutoScroll = "tts_auto_scroll"
		case ttsSentenceHighlighting = "tts_sentence_highlighting"
		case createdAt = "created_at"
		case updatedAt = "updated_at"
	}

	public init(
		mangaId: Int64,
		readerMode: Int? = nil,
		zoomMode: String? = nil,
		background: String? = nil,
		doublePageOnLandscape: Bool? = nil,
		pageGap: Double? = nil,
		preloadCount: Int? = nil,
		showPageNumbers: Bool? = nil,
		keepScreenAwake: Bool? = nil,
		isFullscreen: Bool? = nil,
		maxZoomScale: Double? = nil,
		doubleTapZoomScale: Double? = nil,
		resetZoomOnPageChange: Bool? = nil,
		isTapZonesEnabled: Bool? = nil,
		tapZoneEdgeWidth: Double? = nil,
		tapZoneCenterAction: String? = nil,
		isFilterEnabled: Bool? = nil,
		cfBrightness: Double? = nil,
		cfContrast: Double? = nil,
		cfSaturation: Double? = nil,
		cfGrayscale: Bool? = nil,
		cfSepia: Bool? = nil,
		cfInvert: Bool? = nil,
		scribbleBrushSize: Double? = nil,
		scribbleColorMode: Int? = nil,
		novelFontFamily: Int? = nil,
		novelFontSize: Double? = nil,
		novelLineSpacing: Double? = nil,
		novelParagraphSpacing: Double? = nil,
		novelTextAlignment: Int? = nil,
		novelHorizontalMargin: Double? = nil,
		novelTheme: Int? = nil,
		ttsVoiceIdentifier: String? = nil,
		ttsLanguageCode: String? = nil,
		ttsSpeakingRate: Double? = nil,
		ttsPitchMultiplier: Double? = nil,
		ttsAutoNextChapter: Bool? = nil,
		ttsAutoScroll: Bool? = nil,
		ttsSentenceHighlighting: Bool? = nil,
		createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
		updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
	) {
		self.mangaId = mangaId
		self.readerMode = readerMode
		self.zoomMode = zoomMode
		self.background = background
		self.doublePageOnLandscape = doublePageOnLandscape
		self.pageGap = pageGap
		self.preloadCount = preloadCount
		self.showPageNumbers = showPageNumbers
		self.keepScreenAwake = keepScreenAwake
		self.isFullscreen = isFullscreen
		self.maxZoomScale = maxZoomScale
		self.doubleTapZoomScale = doubleTapZoomScale
		self.resetZoomOnPageChange = resetZoomOnPageChange
		self.isTapZonesEnabled = isTapZonesEnabled
		self.tapZoneEdgeWidth = tapZoneEdgeWidth
		self.tapZoneCenterAction = tapZoneCenterAction
		self.isFilterEnabled = isFilterEnabled
		self.cfBrightness = cfBrightness
		self.cfContrast = cfContrast
		self.cfSaturation = cfSaturation
		self.cfGrayscale = cfGrayscale
		self.cfSepia = cfSepia
		self.cfInvert = cfInvert
		self.scribbleBrushSize = scribbleBrushSize
		self.scribbleColorMode = scribbleColorMode
		self.novelFontFamily = novelFontFamily
		self.novelFontSize = novelFontSize
		self.novelLineSpacing = novelLineSpacing
		self.novelParagraphSpacing = novelParagraphSpacing
		self.novelTextAlignment = novelTextAlignment
		self.novelHorizontalMargin = novelHorizontalMargin
		self.novelTheme = novelTheme
		self.ttsVoiceIdentifier = ttsVoiceIdentifier
		self.ttsLanguageCode = ttsLanguageCode
		self.ttsSpeakingRate = ttsSpeakingRate
		self.ttsPitchMultiplier = ttsPitchMultiplier
		self.ttsAutoNextChapter = ttsAutoNextChapter
		self.ttsAutoScroll = ttsAutoScroll
		self.ttsSentenceHighlighting = ttsSentenceHighlighting
		self.createdAt = createdAt
		self.updatedAt = updatedAt
	}
}

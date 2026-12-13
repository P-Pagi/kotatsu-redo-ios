import Foundation
import KotatsuCore
import KotatsuDatabase

public enum BackupSection: String, Codable, CaseIterable, Sendable {
	case manga = "MANGA"
	case tags = "TAGS"
	case mangaTags = "MANGA_TAGS"
	case chapters = "CHAPTERS"
	case categories = "CATEGORIES"
	case favourites = "FAVOURITES"
	case bookmarks = "BOOKMARKS"
	case history = "HISTORY"
	case sources = "SOURCES"
	case sourcePresets = "SOURCE_PRESETS"
	case preferences = "PREFERENCES"
	case readerPreferences = "READER_PREFERENCES"
	case hiddenImages = "HIDDEN_IMAGES"
	case textHighlights = "TEXT_HIGHLIGHTS"
	case textBookSettings = "TEXT_BOOK_SETTINGS"
	case scrobblings = "SCROBBLINGS"
	case scrobblingsOrphans = "SCROBBLINGS_ORPHANS"
	case stats = "STATS"
	case tracks = "TRACKS"
	case trackLogs = "TRACK_LOGS"
	case settings = "SETTINGS"
	case assets = "ASSETS"

	public var archiveFileName: String {
		switch self {
		case .manga: return "manga.json"
		case .tags: return "tags.json"
		case .mangaTags: return "manga_tags.json"
		case .chapters: return "chapters.json"
		case .categories: return "categories.json"
		case .favourites: return "favourites.json"
		case .bookmarks: return "bookmarks.json"
		case .history: return "history.json"
		case .sources: return "sources.json"
		case .sourcePresets: return "source_presets.json"
		case .preferences: return "preferences.json"
		case .readerPreferences: return "reader_preferences.json"
		case .hiddenImages: return "hidden_images.json"
		case .textHighlights: return "text_highlights.json"
		case .textBookSettings: return "text_book_settings.json"
		case .scrobblings: return "scrobblings.json"
		case .scrobblingsOrphans: return "scrobblings_orphans.json"
		case .stats: return "stats.json"
		case .tracks: return "tracks.json"
		case .trackLogs: return "track_logs.json"
		case .settings: return "settings.json"
		case .assets: return "assets_manifest.json"
		}
	}
}

public struct BackupSecurityLimits: Sendable {
	public let maxArchiveBytes: Int64
	public let maxSingleEntryBytes: Int64
	public let maxJSONPayloadBytes: Int64
	public let maxTotalExtractedBytes: Int64
	public let maxEntryCount: Int

	public init(
		maxArchiveBytes: Int64 = 500 * 1024 * 1024,
		maxSingleEntryBytes: Int64 = 150 * 1024 * 1024,
		maxJSONPayloadBytes: Int64 = 50 * 1024 * 1024,
		maxTotalExtractedBytes: Int64 = 1024 * 1024 * 1024,
		maxEntryCount: Int = 5_000
	) {
		self.maxArchiveBytes = maxArchiveBytes
		self.maxSingleEntryBytes = maxSingleEntryBytes
		self.maxJSONPayloadBytes = maxJSONPayloadBytes
		self.maxTotalExtractedBytes = maxTotalExtractedBytes
		self.maxEntryCount = maxEntryCount
	}

	public static let `default` = BackupSecurityLimits()
}

public enum BackupError: Error, LocalizedError, Equatable, Sendable {
	case unreadableArchive
	case unsupportedVersion(Int)
	case corruptSection(String)
	case missingManifestSection(String)
	case checksumMismatch(String)
	case securityViolation(String)
	case sizeLimitExceeded
	case duplicateEntry(String)
	case writeFailed(String)
	case assetRestoreFailed(String)

	public var errorDescription: String? {
		switch self {
		case .unreadableArchive: return "Backup archive (.bk.zip) could not be opened."
		case .unsupportedVersion(let version): return "Unsupported backup version: \(version)."
		case .corruptSection(let name): return "Backup section \(name) is corrupt or unreadable."
		case .missingManifestSection(let name): return "Backup is missing declared section: \(name)."
		case .checksumMismatch(let name): return "Checksum mismatch detected for \(name)."
		case .securityViolation(let detail): return "Blocked unsafe backup entry: \(detail)."
		case .sizeLimitExceeded: return "Backup archive exceeds safe size or extraction limits."
		case .duplicateEntry(let path): return "Duplicate archive entry detected: \(path)."
		case .writeFailed(let detail): return "Failed to write backup archive: \(detail)"
		case .assetRestoreFailed(let detail): return "Failed to restore backup file asset: \(detail)"
		}
	}
}

public struct BackupIndex: Codable, Equatable, Sendable {
	public static let currentVersion = 2

	public let version: Int
	public let appVersion: String?
	public let createdAt: Int64
	public let sections: [String]

	public init(
		version: Int = BackupIndex.currentVersion,
		appVersion: String? = "1.0.0",
		createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
		sections: [String] = BackupSection.allCases.map(\.rawValue)
	) {
		self.version = version
		self.appVersion = appVersion
		self.createdAt = createdAt
		self.sections = sections
	}
}

public struct BackupManifestSectionEntry: Codable, Equatable, Sendable {
	public let section: String
	public let fileName: String
	public let byteSize: Int64
	public let sha256: String
	public let recordCount: Int

	public init(section: String, fileName: String, byteSize: Int64, sha256: String, recordCount: Int) {
		self.section = section
		self.fileName = fileName
		self.byteSize = byteSize
		self.sha256 = sha256
		self.recordCount = recordCount
	}
}

public struct BackupAssetEntry: Codable, Equatable, Sendable {
	public let relativePath: String
	public let archivePath: String
	public let byteSize: Int64
	public let sha256: String

	public init(relativePath: String, archivePath: String, byteSize: Int64, sha256: String) {
		self.relativePath = relativePath
		self.archivePath = archivePath
		self.byteSize = byteSize
		self.sha256 = sha256
	}
}

public struct BackupManifest: Codable, Equatable, Sendable {
	public static let currentFormatVersion = 2

	public let formatVersion: Int
	public let appVersion: String
	public let createdAt: Int64
	public let sections: [BackupManifestSectionEntry]
	public let assets: [BackupAssetEntry]

	public init(
		formatVersion: Int = BackupManifest.currentFormatVersion,
		appVersion: String = "1.0.0",
		createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
		sections: [BackupManifestSectionEntry],
		assets: [BackupAssetEntry] = []
	) {
		self.formatVersion = formatVersion
		self.appVersion = appVersion
		self.createdAt = createdAt
		self.sections = sections
		self.assets = assets
	}
}

public struct AppSettingsBackupSnapshot: Codable, Equatable, Sendable {
	public let themeModeRaw: Int
	public let listModeRaw: String
	public let gridSizePercent: Int
	public let defaultReaderModeRaw: Int
	public let isReaderDoubleOnLandscape: Bool
	public let isReaderFullscreen: Bool
	public let isReaderKeepScreenOn: Bool
	public let readerZoomModeRaw: String
	public let readerBackgroundRaw: String
	public let readerPageGap: Double
	public let readerPreloadCount: Int
	public let showPageNumbers: Bool
	public let readerMaxZoomScale: Double
	public let readerDoubleTapZoomScale: Double
	public let resetZoomOnPageChange: Bool
	public let isTapZonesEnabled: Bool
	public let tapZoneEdgeWidth: Double
	public let tapZoneCenterActionRaw: String
	public let isImageFilterEnabled: Bool
	public let imageFilterBrightness: Double
	public let imageFilterContrast: Double
	public let imageFilterSaturation: Double
	public let imageFilterGrayscale: Bool
	public let imageFilterSepia: Bool
	public let imageFilterInverted: Bool
	public let scribbleBrushSize: Double
	public let scribbleColorModeRaw: Int
	public let novelFontFamilyRaw: Int
	public let novelFontSize: Double
	public let novelLineSpacing: Double
	public let novelParagraphSpacing: Double
	public let novelTextAlignmentRaw: Int
	public let novelHorizontalMargin: Double
	public let novelThemeRaw: Int
	public let ttsLanguageCode: String
	public let ttsSpeakingRate: Double
	public let ttsPitchMultiplier: Double
	public let ttsAutoNextChapter: Bool
	public let ttsAutoScroll: Bool
	public let ttsSentenceHighlighting: Bool

	@MainActor
	public static func capture(from s: AppSettings) -> AppSettingsBackupSnapshot {
		AppSettingsBackupSnapshot(
			themeModeRaw: s.themeMode.rawValue,
			listModeRaw: s.listMode.rawValue,
			gridSizePercent: s.gridSizePercent,
			defaultReaderModeRaw: s.defaultReaderMode.rawValue,
			isReaderDoubleOnLandscape: s.isReaderDoubleOnLandscape,
			isReaderFullscreen: s.isReaderFullscreen,
			isReaderKeepScreenOn: s.isReaderKeepScreenOn,
			readerZoomModeRaw: s.readerZoomMode.rawValue,
			readerBackgroundRaw: s.readerBackground.rawValue,
			readerPageGap: s.readerPageGap,
			readerPreloadCount: s.readerPreloadCount,
			showPageNumbers: s.showPageNumbers,
			readerMaxZoomScale: s.readerMaxZoomScale,
			readerDoubleTapZoomScale: s.readerDoubleTapZoomScale,
			resetZoomOnPageChange: s.resetZoomOnPageChange,
			isTapZonesEnabled: s.isTapZonesEnabled,
			tapZoneEdgeWidth: s.tapZoneEdgeWidth,
			tapZoneCenterActionRaw: s.tapZoneCenterActionRaw,
			isImageFilterEnabled: s.isImageFilterEnabled,
			imageFilterBrightness: s.imageFilterBrightness,
			imageFilterContrast: s.imageFilterContrast,
			imageFilterSaturation: s.imageFilterSaturation,
			imageFilterGrayscale: s.imageFilterGrayscale,
			imageFilterSepia: s.imageFilterSepia,
			imageFilterInverted: s.imageFilterInverted,
			scribbleBrushSize: s.scribbleBrushSize,
			scribbleColorModeRaw: s.scribbleColorModeRaw,
			novelFontFamilyRaw: s.novelFontFamilyRaw,
			novelFontSize: s.novelFontSize,
			novelLineSpacing: s.novelLineSpacing,
			novelParagraphSpacing: s.novelParagraphSpacing,
			novelTextAlignmentRaw: s.novelTextAlignmentRaw,
			novelHorizontalMargin: s.novelHorizontalMargin,
			novelThemeRaw: s.novelThemeRaw,
			ttsLanguageCode: s.ttsLanguageCode,
			ttsSpeakingRate: s.ttsSpeakingRate,
			ttsPitchMultiplier: s.ttsPitchMultiplier,
			ttsAutoNextChapter: s.ttsAutoNextChapter,
			ttsAutoScroll: s.ttsAutoScroll,
			ttsSentenceHighlighting: s.ttsSentenceHighlighting
		)
	}

	@MainActor
	public func apply(to s: AppSettings) {
		if let theme = ThemeModePreference(rawValue: themeModeRaw) { s.themeMode = theme }
		if let list = ListModePreference(rawValue: listModeRaw) { s.listMode = list }
		s.gridSizePercent = gridSizePercent
		if let mode = ReaderModePreference(rawValue: defaultReaderModeRaw) { s.defaultReaderMode = mode }
		s.isReaderDoubleOnLandscape = isReaderDoubleOnLandscape
		s.isReaderFullscreen = isReaderFullscreen
		s.isReaderKeepScreenOn = isReaderKeepScreenOn
		if let zm = ZoomModePreference(rawValue: readerZoomModeRaw) { s.readerZoomMode = zm }
		if let bg = ReaderBackgroundPreference(rawValue: readerBackgroundRaw) { s.readerBackground = bg }
		s.readerPageGap = readerPageGap
		s.readerPreloadCount = readerPreloadCount
		s.showPageNumbers = showPageNumbers
		s.readerMaxZoomScale = readerMaxZoomScale
		s.readerDoubleTapZoomScale = readerDoubleTapZoomScale
		s.resetZoomOnPageChange = resetZoomOnPageChange
		s.isTapZonesEnabled = isTapZonesEnabled
		s.tapZoneEdgeWidth = tapZoneEdgeWidth
		s.tapZoneCenterActionRaw = tapZoneCenterActionRaw
		s.isImageFilterEnabled = isImageFilterEnabled
		s.imageFilterBrightness = imageFilterBrightness
		s.imageFilterContrast = imageFilterContrast
		s.imageFilterSaturation = imageFilterSaturation
		s.imageFilterGrayscale = imageFilterGrayscale
		s.imageFilterSepia = imageFilterSepia
		s.imageFilterInverted = imageFilterInverted
		s.scribbleBrushSize = scribbleBrushSize
		s.scribbleColorModeRaw = scribbleColorModeRaw
		s.novelFontFamilyRaw = novelFontFamilyRaw
		s.novelFontSize = novelFontSize
		s.novelLineSpacing = novelLineSpacing
		s.novelParagraphSpacing = novelParagraphSpacing
		s.novelTextAlignmentRaw = novelTextAlignmentRaw
		s.novelHorizontalMargin = novelHorizontalMargin
		s.novelThemeRaw = novelThemeRaw
		s.ttsLanguageCode = ttsLanguageCode
		s.ttsSpeakingRate = ttsSpeakingRate
		s.ttsPitchMultiplier = ttsPitchMultiplier
		s.ttsAutoNextChapter = ttsAutoNextChapter
		s.ttsAutoScroll = ttsAutoScroll
		s.ttsSentenceHighlighting = ttsSentenceHighlighting
	}
}

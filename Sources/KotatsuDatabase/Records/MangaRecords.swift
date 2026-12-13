import Foundation
import GRDB

public struct MangaRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "manga"

	public var mangaId: Int64
	public var title: String
	public var altTitle: String?
	public var url: String
	public var publicUrl: String
	public var rating: Float
	public var nsfw: Bool
	public var contentRating: String?
	public var coverUrl: String
	public var largeCoverUrl: String?
	public var state: String?
	public var author: String?
	public var source: String

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case title
		case altTitle = "alt_title"
		case url
		case publicUrl = "public_url"
		case rating
		case nsfw
		case contentRating = "content_rating"
		case coverUrl = "cover_url"
		case largeCoverUrl = "large_cover_url"
		case state
		case author
		case source
	}

	public init(
		mangaId: Int64,
		title: String,
		altTitle: String? = nil,
		url: String,
		publicUrl: String,
		rating: Float = -1,
		nsfw: Bool = false,
		contentRating: String? = nil,
		coverUrl: String,
		largeCoverUrl: String? = nil,
		state: String? = nil,
		author: String? = nil,
		source: String
	) {
		self.mangaId = mangaId
		self.title = title
		self.altTitle = altTitle
		self.url = url
		self.publicUrl = publicUrl
		self.rating = rating
		self.nsfw = nsfw
		self.contentRating = contentRating
		self.coverUrl = coverUrl
		self.largeCoverUrl = largeCoverUrl
		self.state = state
		self.author = author
		self.source = source
	}
}

public struct TagRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "tags"

	public var tagId: Int64
	public var title: String
	public var key: String
	public var source: String
	public var pinned: Bool

	enum CodingKeys: String, CodingKey {
		case tagId = "tag_id"
		case title
		case key
		case source
		case pinned
	}

	public init(tagId: Int64, title: String, key: String, source: String, pinned: Bool = false) {
		self.tagId = tagId
		self.title = title
		self.key = key
		self.source = source
		self.pinned = pinned
	}
}

public struct MangaTagsRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "manga_tags"

	public var mangaId: Int64
	public var tagId: Int64

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case tagId = "tag_id"
	}

	public init(mangaId: Int64, tagId: Int64) {
		self.mangaId = mangaId
		self.tagId = tagId
	}
}

public struct ChapterRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "chapters"

	public var chapterId: Int64
	public var mangaId: Int64
	public var name: String
	public var number: Float
	public var volume: Int
	public var url: String
	public var scanlator: String?
	public var uploadDate: Int64
	public var branch: String?
	public var source: String
	public var index: Int

	enum CodingKeys: String, CodingKey {
		case chapterId = "chapter_id"
		case mangaId = "manga_id"
		case name
		case number
		case volume
		case url
		case scanlator
		case uploadDate = "upload_date"
		case branch
		case source
		case index
	}

	public init(
		chapterId: Int64,
		mangaId: Int64,
		name: String,
		number: Float,
		volume: Int = 0,
		url: String,
		scanlator: String? = nil,
		uploadDate: Int64 = 0,
		branch: String? = nil,
		source: String,
		index: Int
	) {
		self.chapterId = chapterId
		self.mangaId = mangaId
		self.name = name
		self.number = number
		self.volume = volume
		self.url = url
		self.scanlator = scanlator
		self.uploadDate = uploadDate
		self.branch = branch
		self.source = source
		self.index = index
	}
}

public struct MangaPrefsRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "preferences"

	public var mangaId: Int64
	public var mode: Int
	public var cfBrightness: Float
	public var cfContrast: Float
	public var cfInvert: Bool
	public var cfGrayscale: Bool
	public var cfBook: Bool
	public var titleOverride: String?
	public var coverOverride: String?
	public var contentRatingOverride: String?

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case mode
		case cfBrightness = "cf_brightness"
		case cfContrast = "cf_contrast"
		case cfInvert = "cf_invert"
		case cfGrayscale = "cf_grayscale"
		case cfBook = "cf_book"
		case titleOverride = "title_override"
		case coverOverride = "cover_override"
		case contentRatingOverride = "content_rating_override"
	}

	public init(
		mangaId: Int64,
		mode: Int = 0,
		cfBrightness: Float = 0,
		cfContrast: Float = 0,
		cfInvert: Bool = false,
		cfGrayscale: Bool = false,
		cfBook: Bool = false,
		titleOverride: String? = nil,
		coverOverride: String? = nil,
		contentRatingOverride: String? = nil
	) {
		self.mangaId = mangaId
		self.mode = mode
		self.cfBrightness = cfBrightness
		self.cfContrast = cfContrast
		self.cfInvert = cfInvert
		self.cfGrayscale = cfGrayscale
		self.cfBook = cfBook
		self.titleOverride = titleOverride
		self.coverOverride = coverOverride
		self.contentRatingOverride = contentRatingOverride
	}
}

public struct MangaSourceRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "sources"

	public var source: String
	public var enabled: Bool
	public var sortKey: Int
	public var addedIn: Int
	public var usedAt: Int64
	public var pinned: Bool
	public var cfState: Int

	enum CodingKeys: String, CodingKey {
		case source
		case enabled
		case sortKey = "sort_key"
		case addedIn = "added_in"
		case usedAt = "used_at"
		case pinned
		case cfState = "cf_state"
	}

	public init(
		source: String,
		enabled: Bool = true,
		sortKey: Int = 0,
		addedIn: Int = 0,
		usedAt: Int64 = 0,
		pinned: Bool = false,
		cfState: Int = 0
	) {
		self.source = source
		self.enabled = enabled
		self.sortKey = sortKey
		self.addedIn = addedIn
		self.usedAt = usedAt
		self.pinned = pinned
		self.cfState = cfState
	}
}

public struct SourcePresetRecord: Codable, FetchableRecord, MutablePersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "source_presets"

	public var presetId: Int64?
	public var title: String
	public var languages: String
	public var sources: String
	public var createdAt: Int64
	public var sortKey: Int
	public var deletedAt: Int64

	enum CodingKeys: String, CodingKey {
		case presetId = "preset_id"
		case title
		case languages
		case sources
		case createdAt = "created_at"
		case sortKey = "sort_key"
		case deletedAt = "deleted_at"
	}

	public init(
		presetId: Int64? = nil,
		title: String,
		languages: String,
		sources: String,
		createdAt: Int64,
		sortKey: Int = 0,
		deletedAt: Int64 = 0
	) {
		self.presetId = presetId
		self.title = title
		self.languages = languages
		self.sources = sources
		self.createdAt = createdAt
		self.sortKey = sortKey
		self.deletedAt = deletedAt
	}

	public mutating func didInsert(_ inserted: InsertionSuccess) {
		presetId = inserted.rowID
	}
}

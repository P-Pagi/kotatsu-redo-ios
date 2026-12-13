import Foundation

public enum MangaContentType: String, Codable, Sendable, CaseIterable {
	case manga = "MANGA"
	case novel = "NOVEL"
	case epub = "EPUB"
}

public enum MangaState: String, Codable, Sendable, CaseIterable {
	case ongoing = "ONGOING"
	case finished = "FINISHED"
	case abandoned = "ABANDONED"
	case paused = "PAUSED"
	case upcoming = "UPCOMING"
	case restricted = "RESTRICTED"
}

public enum ContentRating: String, Codable, Sendable, CaseIterable {
	case safe = "SAFE"
	case suggestive = "SUGGESTIVE"
	case adult = "ADULT"
}

public enum Demographic: String, Codable, Sendable, CaseIterable {
	case shounen = "SHOUNEN"
	case shoujo = "SHOUJO"
	case seinen = "SEINEN"
	case josei = "JOSEI"
	case kodomo = "KODOMO"
	case none = "NONE"
}

public struct MangaTag: Identifiable, Hashable, Codable, Sendable {
	public let id: Int64
	public let title: String
	public let key: String
	public let sourceName: String
	public let isPinned: Bool

	public init(id: Int64, title: String, key: String, sourceName: String, isPinned: Bool = false) {
		self.id = id
		self.title = title
		self.key = key
		self.sourceName = sourceName
		self.isPinned = isPinned
	}
}

public struct MangaChapter: Identifiable, Hashable, Codable, Sendable {
	public let id: Int64
	public let title: String?
	public let number: Float
	public let volume: Int
	public let url: String
	public let scanlator: String?
	public let uploadDate: Int64
	public let branch: String?
	public let sourceName: String

	public init(
		id: Int64,
		title: String? = nil,
		number: Float = 0,
		volume: Int = 0,
		url: String,
		scanlator: String? = nil,
		uploadDate: Int64 = 0,
		branch: String? = nil,
		sourceName: String
	) {
		self.id = id
		self.title = title
		self.number = number
		self.volume = volume
		self.url = url
		self.scanlator = scanlator
		self.uploadDate = uploadDate
		self.branch = branch
		self.sourceName = sourceName
	}

	public var shortDisplayTitle: String {
		Self.formatShortTitle(number: number)
	}

	public static func formatShortTitle(number: Float) -> String {
		if number.truncatingRemainder(dividingBy: 1) == 0 {
			return "Chapter \(Int(number))"
		}
		return "Chapter \(number)"
	}
}

public struct MangaPage: Identifiable, Hashable, Codable, Sendable {
	public let id: Int64
	public let url: String
	public let preview: String?
	public let sourceName: String

	public init(id: Int64, url: String, preview: String? = nil, sourceName: String) {
		self.id = id
		self.url = url
		self.preview = preview
		self.sourceName = sourceName
	}
}

public struct MangaHistory: Hashable, Codable, Sendable {
	public let createdAt: Int64
	public let updatedAt: Int64
	public let chapterId: Int64
	public let page: Int
	public let scroll: Float
	public let percent: Float
	public let chaptersCount: Int

	public init(
		createdAt: Int64,
		updatedAt: Int64,
		chapterId: Int64,
		page: Int,
		scroll: Float,
		percent: Float,
		chaptersCount: Int = 0
	) {
		self.createdAt = createdAt
		self.updatedAt = updatedAt
		self.chapterId = chapterId
		self.page = page
		self.scroll = scroll
		self.percent = percent
		self.chaptersCount = chaptersCount
	}
}

public struct MangaOverride: Hashable, Codable, Sendable {
	public let coverUrl: String?
	public let title: String?
	public let contentRating: ContentRating?

	public init(coverUrl: String? = nil, title: String? = nil, contentRating: ContentRating? = nil) {
		self.coverUrl = coverUrl
		self.title = title
		self.contentRating = contentRating
	}
}

public struct Manga: Identifiable, Hashable, Codable, Sendable {
	public let id: Int64
	public let title: String
	public let altTitles: Set<String>
	public let url: String
	public let publicUrl: String
	public let rating: Float
	public let contentRating: ContentRating?
	public let coverUrl: String?
	public let largeCoverUrl: String?
	public let tags: Set<MangaTag>
	public let state: MangaState?
	public let authors: Set<String>
	public let description: String?
	public let chapters: [MangaChapter]?
	public let sourceName: String

	public init(
		id: Int64,
		title: String,
		altTitles: Set<String> = [],
		url: String,
		publicUrl: String,
		rating: Float = -1,
		contentRating: ContentRating? = nil,
		coverUrl: String? = nil,
		largeCoverUrl: String? = nil,
		tags: Set<MangaTag> = [],
		state: MangaState? = nil,
		authors: Set<String> = [],
		description: String? = nil,
		chapters: [MangaChapter]? = nil,
		sourceName: String
	) {
		self.id = id
		self.title = title
		self.altTitles = altTitles
		self.url = url
		self.publicUrl = publicUrl
		self.rating = rating
		self.contentRating = contentRating
		self.coverUrl = coverUrl
		self.largeCoverUrl = largeCoverUrl
		self.tags = tags
		self.state = state
		self.authors = authors
		self.description = description
		self.chapters = chapters
		self.sourceName = sourceName
	}

	public var isNsfw: Bool {
		contentRating == .adult
	}
}

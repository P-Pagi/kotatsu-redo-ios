import Foundation

public enum SortOrder: String, Codable, Sendable, CaseIterable {
	case updated = "UPDATED"
	case updatedAsc = "UPDATED_ASC"
	case popularity = "POPULARITY"
	case popularityAsc = "POPULARITY_ASC"
	case rating = "RATING"
	case newest = "NEWEST"
	case newestAsc = "NEWEST_ASC"
	case alphabetical = "ALPHABETICAL"
	case alphabeticalDesc = "ALPHABETICAL_DESC"
	case added = "ADDED"
	case addedAsc = "ADDED_ASC"
	case relevance = "RELEVANCE"
}

public enum ListSortOrder: String, Codable, Sendable, CaseIterable {
	case added = "ADDED"
	case newest = "NEWEST"
	case oldest = "OLDEST"
	case alphabetic = "ALPHABETIC"
	case alphabeticReverse = "ALPHABETIC_REVERSE"
	case rating = "RATING"
	case newChapters = "NEW_CHAPTERS"
	case progress = "PROGRESS"
	case unread = "UNREAD"
	case lastRead = "LAST_READ"
	case longAgoRead = "LONG_AGO_READ"
	case updated = "UPDATED"
}

public struct MangaListFilter: Hashable, Codable, Sendable {
	public var query: String?
	public var tags: Set<MangaTag>
	public var tagsExclude: Set<MangaTag>
	public var states: Set<MangaState>
	public var contentRating: Set<ContentRating>
	public var types: Set<ContentType>
	public var demographics: Set<Demographic>
	public var year: Int
	public var yearFrom: Int
	public var yearTo: Int
	public var author: String?
	public var localeIdentifier: String?

	public init(
		query: String? = nil,
		tags: Set<MangaTag> = [],
		tagsExclude: Set<MangaTag> = [],
		states: Set<MangaState> = [],
		contentRating: Set<ContentRating> = [],
		types: Set<ContentType> = [],
		demographics: Set<Demographic> = [],
		year: Int = 0,
		yearFrom: Int = 0,
		yearTo: Int = 0,
		author: String? = nil,
		localeIdentifier: String? = nil
	) {
		self.query = query
		self.tags = tags
		self.tagsExclude = tagsExclude
		self.states = states
		self.contentRating = contentRating
		self.types = types
		self.demographics = demographics
		self.year = year
		self.yearFrom = yearFrom
		self.yearTo = yearTo
		self.author = author
		self.localeIdentifier = localeIdentifier
	}

	public var isEmpty: Bool {
		(query?.isEmpty ?? true)
			&& tags.isEmpty
			&& tagsExclude.isEmpty
			&& states.isEmpty
			&& contentRating.isEmpty
			&& types.isEmpty
			&& demographics.isEmpty
			&& year == 0
			&& yearFrom == 0
			&& yearTo == 0
			&& (author?.isEmpty ?? true)
			&& localeIdentifier == nil
	}
}

public enum ListFilterOption: Hashable, Sendable {
	case downloaded
	case newChapters
	case completed
	case tag(MangaTag)
	case source(String)
	case contentType(ContentType)
	case inverted(BoxedListFilterOption)

	public var groupKey: String {
		switch self {
		case .downloaded: return "downloaded"
		case .newChapters: return "new_chapters"
		case .completed: return "completed"
		case .tag: return "tag"
		case .source: return "source"
		case .contentType: return "content_type"
		case .inverted(let inner): return "not_\(inner.option.groupKey)"
		}
	}
}

public final class BoxedListFilterOption: Hashable, @unchecked Sendable {
	public let option: ListFilterOption

	public init(_ option: ListFilterOption) {
		self.option = option
	}

	public static func == (lhs: BoxedListFilterOption, rhs: BoxedListFilterOption) -> Bool {
		lhs.option == rhs.option
	}

	public func hash(into hasher: inout Hasher) {
		hasher.combine(option)
	}
}

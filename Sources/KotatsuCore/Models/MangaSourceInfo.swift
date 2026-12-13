import Foundation

public enum SourceAvailability: Int, Codable, Sendable, Equatable {
	case available = 0
	case cloudFlareBlocked = 1
	case circuitBreakerOpen = 2
	case broken = 3
	case disabled = 4
}

public struct MangaSourceInfo: Identifiable, Hashable, Sendable {
	public var id: String { source.name }
	public let source: AnyMangaSource
	public var isEnabled: Bool
	public var isPinned: Bool
	public var sortKey: Int
	public var addedIn: Int
	public var usedAt: Int64
	public var cfState: Int
	public var isBroken: Bool
	public var availability: SourceAvailability

	public init(
		source: AnyMangaSource,
		isEnabled: Bool = false,
		isPinned: Bool = false,
		sortKey: Int = 0,
		addedIn: Int = 0,
		usedAt: Int64 = 0,
		cfState: Int = 0,
		isBroken: Bool = false,
		availability: SourceAvailability = .available
	) {
		self.source = source
		self.isEnabled = isEnabled
		self.isPinned = isPinned
		self.sortKey = sortKey
		self.addedIn = addedIn
		self.usedAt = usedAt
		self.cfState = cfState
		self.isBroken = isBroken
		self.availability = isEnabled ? availability : .disabled
	}
}

public struct MangaListFilterCapabilities: Hashable, Codable, Sendable {
	public let isSearchSupported: Bool
	public let isSearchWithFiltersSupported: Bool
	public let isMultipleTagsSupported: Bool
	public let isTagsExclusionSupported: Bool
	public let isAuthorSearchSupported: Bool
	public let isYearSupported: Bool
	public let isYearRangeSupported: Bool
	public let isOriginalLocaleSupported: Bool

	public init(
		isSearchSupported: Bool = true,
		isSearchWithFiltersSupported: Bool = false,
		isMultipleTagsSupported: Bool = false,
		isTagsExclusionSupported: Bool = false,
		isAuthorSearchSupported: Bool = false,
		isYearSupported: Bool = false,
		isYearRangeSupported: Bool = false,
		isOriginalLocaleSupported: Bool = false
	) {
		self.isSearchSupported = isSearchSupported
		self.isSearchWithFiltersSupported = isSearchWithFiltersSupported
		self.isMultipleTagsSupported = isMultipleTagsSupported
		self.isTagsExclusionSupported = isTagsExclusionSupported
		self.isAuthorSearchSupported = isAuthorSearchSupported
		self.isYearSupported = isYearSupported
		self.isYearRangeSupported = isYearRangeSupported
		self.isOriginalLocaleSupported = isOriginalLocaleSupported
	}
}

public struct MangaListFilterOptions: Hashable, Sendable {
	public let availableTags: Set<MangaTag>
	public let availableStates: Set<MangaState>
	public let availableContentRating: Set<ContentRating>
	public let availableContentTypes: Set<ContentType>
	public let availableDemographics: Set<Demographic>
	public let availableLocales: [String]

	public init(
		availableTags: Set<MangaTag> = [],
		availableStates: Set<MangaState> = [],
		availableContentRating: Set<ContentRating> = [],
		availableContentTypes: Set<ContentType> = [],
		availableDemographics: Set<Demographic> = [],
		availableLocales: [String] = []
	) {
		self.availableTags = availableTags
		self.availableStates = availableStates
		self.availableContentRating = availableContentRating
		self.availableContentTypes = availableContentTypes
		self.availableDemographics = availableDemographics
		self.availableLocales = availableLocales
	}
}

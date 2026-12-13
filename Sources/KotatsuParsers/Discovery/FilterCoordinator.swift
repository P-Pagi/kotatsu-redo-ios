import Foundation
import KotatsuCore

public struct SourceFilterState: Equatable, Sendable {
	public var sortOrder: KotatsuCore.SortOrder
	public var filter: MangaListFilter
	public var availableSortOrders: [KotatsuCore.SortOrder]
	public var capabilities: MangaListFilterCapabilities
	public var options: MangaListFilterOptions

	public init(
		sortOrder: KotatsuCore.SortOrder = .popularity,
		filter: MangaListFilter = MangaListFilter(),
		availableSortOrders: [KotatsuCore.SortOrder] = [.popularity, .updated, .newest],
		capabilities: MangaListFilterCapabilities = MangaListFilterCapabilities(),
		options: MangaListFilterOptions = MangaListFilterOptions()
	) {
		self.sortOrder = sortOrder
		self.filter = filter
		self.availableSortOrders = availableSortOrders
		self.capabilities = capabilities
		self.options = options
	}

	/// Strips any filter fields that the target source does not advertise as supported.
	public func sanitizedFilter() -> MangaListFilter? {
		var result = MangaListFilter()

		if capabilities.isSearchSupported {
			let q = filter.query?.trimmingCharacters(in: .whitespacesAndNewlines)
			result.query = (q?.isEmpty == false) ? q : nil
		}

		let hasQuery = result.query != nil
		if hasQuery && !capabilities.isSearchWithFiltersSupported {
			return result.isEmpty ? nil : result
		}

		if !filter.tags.isEmpty {
			result.tags = capabilities.isMultipleTagsSupported
				? filter.tags
				: Set(filter.tags.prefix(1))
		}
		if capabilities.isTagsExclusionSupported {
			result.tagsExclude = filter.tagsExclude
		}
		if capabilities.isAuthorSearchSupported {
			result.author = filter.author
		}
		if capabilities.isYearSupported {
			result.year = filter.year
		}
		if capabilities.isYearRangeSupported {
			result.yearFrom = filter.yearFrom
			result.yearTo = filter.yearTo
		}
		if capabilities.isOriginalLocaleSupported {
			result.localeIdentifier = filter.localeIdentifier
		}

		result.states = filter.states.intersection(options.availableStates.isEmpty ? filter.states : options.availableStates)
		result.contentRating = filter.contentRating
		result.types = filter.types
		result.demographics = filter.demographics

		return result.isEmpty ? nil : result
	}

	public func sanitizedSortOrder() -> KotatsuCore.SortOrder {
		if availableSortOrders.contains(sortOrder) {
			return sortOrder
		}
		return availableSortOrders.first ?? .popularity
	}
}

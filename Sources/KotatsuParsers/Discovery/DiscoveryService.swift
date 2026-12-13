import Foundation
import KotatsuCore

public struct DiscoveryPageResult: Sendable {
	public let items: [Manga]
	public let hasMore: Bool
	public let offset: Int
}

public actor DiscoverySessionActor {
	private let repositoryFactory: MangaRepositoryFactory
	private var seenIds: Set<Int64> = []
	private var nextOffset: Int = 0
	private var isFetching: Bool = false
	private var hasMore: Bool = true
	private var activeSourceName: String?
	private var activeFilterState: SourceFilterState = SourceFilterState()

	public init(repositoryFactory: MangaRepositoryFactory) {
		self.repositoryFactory = repositoryFactory
	}

	public func configure(source: AnyMangaSource, filterState: SourceFilterState) {
		activeSourceName = source.name
		activeFilterState = filterState
		resetPagination()
	}

	public func resetPagination() {
		seenIds.removeAll()
		nextOffset = 0
		isFetching = false
		hasMore = true
	}

	public func loadCapabilitiesAndOptions(for source: AnyMangaSource) async throws -> (Set<KotatsuCore.SortOrder>, MangaListFilterCapabilities, MangaListFilterOptions) {
		let repo = try await repositoryFactory.resolveRepository(for: source)
		let options = try await repo.getFilterOptions()
		return (repo.sortOrders, repo.filterCapabilities, options)
	}

	public func loadNextPage(source: AnyMangaSource) async throws -> DiscoveryPageResult? {
		guard !isFetching, hasMore else { return nil }
		if activeSourceName != source.name {
			activeSourceName = source.name
			resetPagination()
		}

		isFetching = true
		defer { isFetching = false }

		let currentOffset = nextOffset
		let repo = try await repositoryFactory.resolveRepository(for: source)
		let order = activeFilterState.sanitizedSortOrder()
		let filter = activeFilterState.sanitizedFilter()

		let rawItems = try await repo.getList(offset: currentOffset, order: order, filter: filter)
		try Task.checkCancellation()

		var deduplicated: [Manga] = []
		deduplicated.reserveCapacity(rawItems.count)
		for manga in rawItems where seenIds.insert(manga.id).inserted {
			deduplicated.append(manga)
		}

		if rawItems.isEmpty || deduplicated.isEmpty {
			hasMore = false
		} else {
			nextOffset = currentOffset + rawItems.count
			hasMore = true
		}

		return DiscoveryPageResult(
			items: deduplicated,
			hasMore: hasMore,
			offset: currentOffset
		)
	}
}

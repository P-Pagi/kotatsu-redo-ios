import Foundation
import Observation
import KotatsuCore
import KotatsuDatabase
import KotatsuParsers

@Observable
@MainActor
public final class DiscoverViewModel {
	public var sources: [MangaSourceInfo] = []
	public var selectedSource: MangaSourceInfo?
	public var filterState = SourceFilterState()
	public var items: [Manga] = []
	public var isLoading: Bool = false
	public var isLoadingMore: Bool = false
	public var hasMore: Bool = true
	public var errorMessage: String?

	private let sourcesRepository: MangaSourcesRepository
	private let session: DiscoverySessionActor
	private let mangaStore: any MangaStoreProtocol
	private var activeTask: Task<Void, Never>?

	public init(
		sourcesRepository: MangaSourcesRepository,
		repositoryFactory: MangaRepositoryFactory,
		mangaStore: any MangaStoreProtocol
	) {
		self.sourcesRepository = sourcesRepository
		self.session = DiscoverySessionActor(repositoryFactory: repositoryFactory)
		self.mangaStore = mangaStore
	}

	public var enabledSources: [MangaSourceInfo] {
		sources.filter(\.isEnabled)
	}

	public func loadSources() async {
		do {
			try await sourcesRepository.syncRegisteredSources()
			let all = try await sourcesRepository.getAllSourcesInfo()
			self.sources = all
			if selectedSource == nil {
				selectedSource = all.first(where: \.isEnabled)
			}
			if let selectedSource {
				await selectSource(selectedSource)
			}
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	public func setSourceEnabled(_ info: MangaSourceInfo, enabled: Bool) async {
		do {
			try await sourcesRepository.setEnabled(info.source.name, enabled: enabled)
			let all = try await sourcesRepository.getAllSourcesInfo()
			self.sources = all
			if !enabled, selectedSource?.source.name == info.source.name {
				selectedSource = all.first(where: \.isEnabled)
				items = []
				if let next = selectedSource {
					await selectSource(next)
				}
			} else if enabled, selectedSource == nil,
			          let updated = all.first(where: { $0.source.name == info.source.name }) {
				await selectSource(updated)
			}
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	public func enableAndSelectSource(_ info: MangaSourceInfo) async {
		do {
			if !info.isEnabled {
				try await sourcesRepository.setEnabled(info.source.name, enabled: true)
			}
			let all = try await sourcesRepository.getAllSourcesInfo()
			self.sources = all
			if let updated = all.first(where: { $0.source.name == info.source.name }) {
				await selectSource(updated)
			}
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	public func currentDomain(for sourceName: String) async -> String {
		await sourcesRepository.getBaseURL(for: sourceName) ?? ""
	}

	public func setCustomDomain(_ domain: String, for sourceName: String) async {
		let trimmed = domain.trimmingCharacters(in: .whitespacesAndNewlines)
		await sourcesRepository.setCustomDomain(sourceName, domain: trimmed.isEmpty ? nil : trimmed)
		if selectedSource?.source.name == sourceName {
			await refresh()
		}
	}

	public func selectSource(_ info: MangaSourceInfo) async {
		activeTask?.cancel()
		selectedSource = info
		items = []
		hasMore = true
		errorMessage = nil

		guard info.availability != .circuitBreakerOpen else {
			errorMessage = "\(info.source.title) is temporarily paused due to repeated failures."
			return
		}

		isLoading = true
		do {
			let (sortOrders, capabilities, options) = try await session.loadCapabilitiesAndOptions(for: info.source)
			let orderedSorts = Array(sortOrders).sorted { $0.rawValue < $1.rawValue }
			let defaultOrder = orderedSorts.contains(.popularity) ? KotatsuCore.SortOrder.popularity : (orderedSorts.first ?? .updated)
			filterState = SourceFilterState(
				sortOrder: defaultOrder,
				filter: MangaListFilter(),
				availableSortOrders: orderedSorts,
				capabilities: capabilities,
				options: options
			)
			await session.configure(source: info.source, filterState: filterState)
			await fetchNextPage(isInitial: true)
		} catch is CancellationError {
			isLoading = false
		} catch AppError.cancelled {
			isLoading = false
		} catch {
			isLoading = false
			errorMessage = error.localizedDescription
		}
	}

	public func applyFilterState(_ newState: SourceFilterState) {
		guard let source = selectedSource else { return }
		activeTask?.cancel()
		filterState = newState
		items = []
		hasMore = true
		errorMessage = nil
		isLoading = true

		activeTask = Task {
			await session.configure(source: source.source, filterState: newState)
			await fetchNextPage(isInitial: true)
		}
	}

	public func refresh() async {
		guard let source = selectedSource else {
			await loadSources()
			return
		}
		activeTask?.cancel()
		items = []
		hasMore = true
		errorMessage = nil
		isLoading = true
		await session.configure(source: source.source, filterState: filterState)
		await fetchNextPage(isInitial: true)
	}

	public func loadNextPageIfNeeded(currentItem: Manga) {
		guard !isLoading, !isLoadingMore, hasMore else { return }
		guard let index = items.firstIndex(where: { $0.id == currentItem.id }),
		      index >= max(0, items.count - 4) else {
			return
		}
		activeTask = Task {
			await fetchNextPage(isInitial: false)
		}
	}

	public func toggleSourceEnabled(_ info: MangaSourceInfo) async {
		do {
			try await sourcesRepository.setEnabled(info.source.name, enabled: !info.isEnabled)
			sources = try await sourcesRepository.getAllSourcesInfo()
			if selectedSource?.source.name == info.source.name,
			   let updated = sources.first(where: { $0.source.name == info.source.name }) {
				selectedSource = updated
			}
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	public func cacheSeedManga(_ manga: Manga) {
		Task {
			try? await mangaStore.upsertDomain(manga)
		}
	}

	private func fetchNextPage(isInitial: Bool) async {
		guard let source = selectedSource else {
			isLoading = false
			return
		}
		if isInitial {
			isLoading = true
		} else {
			isLoadingMore = true
		}
		defer {
			isLoading = false
			isLoadingMore = false
		}

		do {
			if let result = try await session.loadNextPage(source: source.source) {
				items.append(contentsOf: result.items)
				hasMore = result.hasMore
				await sourcesRepository.recordUsage(source.source.name)
			} else {
				hasMore = false
			}
		} catch is CancellationError {
			return
		} catch AppError.cancelled {
			return
		} catch {
			errorMessage = error.localizedDescription
		}
	}
}

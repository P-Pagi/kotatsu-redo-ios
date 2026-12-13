import Foundation
import Observation
import KotatsuCore
import KotatsuDatabase
import KotatsuParsers

public struct SourceSearchSection: Identifiable, Sendable {
	public enum LoadState: Sendable {
		case loading
		case loaded([Manga])
		case failed(String)
	}

	public var id: String { source.name }
	public let source: AnyMangaSource
	public var state: LoadState

	public init(source: AnyMangaSource, state: LoadState) {
		self.source = source
		self.state = state
	}
}

@Observable
@MainActor
public final class SearchViewModel {
	public var query: String
	public var availableSources: [MangaSourceInfo] = []
	public var selectedSourceNames: Set<String> = []
	public var sections: [SourceSearchSection] = []
	public var isSearching: Bool = false

	private let searchService: CrossSourceSearchService
	private let sourcesRepository: MangaSourcesRepository
	private let mangaStore: any MangaStoreProtocol
	private var searchTask: Task<Void, Never>?
	private var debounceTask: Task<Void, Never>?

	public init(
		initialQuery: String? = nil,
		searchService: CrossSourceSearchService,
		sourcesRepository: MangaSourcesRepository,
		mangaStore: any MangaStoreProtocol
	) {
		self.query = initialQuery ?? ""
		self.searchService = searchService
		self.sourcesRepository = sourcesRepository
		self.mangaStore = mangaStore
	}

	public func loadSources() async {
		do {
			try await sourcesRepository.syncRegisteredSources()
			let all = try await sourcesRepository.getAllSourcesInfo()
			availableSources = all
			if selectedSourceNames.isEmpty {
				let enabled = all.filter(\.isEnabled).map(\.source.name)
				selectedSourceNames = Set(enabled.isEmpty ? all.map(\.source.name) : enabled)
			}
			if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
				executeSearchNow()
			}
		} catch {
			// Surface empty sources cleanly
		}
	}

	public func onQueryChanged(_ newValue: String) {
		query = newValue
		debounceTask?.cancel()
		let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else {
			cancelSearch()
			sections = []
			return
		}
		debounceTask = Task {
			try? await Task.sleep(nanoseconds: 350_000_000)
			if !Task.isCancelled {
				executeSearchNow()
			}
		}
	}

	public func executeSearchNow() {
		debounceTask?.cancel()
		searchTask?.cancel()

		let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else {
			sections = []
			isSearching = false
			return
		}

		let targetSources = availableSources
			.filter { selectedSourceNames.contains($0.source.name) }
			.map(\.source)

		guard !targetSources.isEmpty else {
			sections = []
			isSearching = false
			return
		}

		sections = targetSources.map { SourceSearchSection(source: $0, state: .loading) }
		isSearching = true

		searchTask = Task {
			for await event in searchService.search(query: trimmed, sources: targetSources) {
				if Task.isCancelled { break }
				switch event {
				case .started(let source):
					updateSection(for: source, state: .loading)
				case .completed(let source, let results):
					updateSection(for: source, state: .loaded(results))
				case .failed(let source, let message):
					updateSection(for: source, state: .failed(message))
				}
			}
			if !Task.isCancelled {
				isSearching = false
			}
		}
	}

	public func cancelSearch() {
		debounceTask?.cancel()
		searchTask?.cancel()
		isSearching = false
	}

	public func toggleSource(_ sourceName: String) {
		if selectedSourceNames.contains(sourceName) {
			selectedSourceNames.remove(sourceName)
		} else {
			selectedSourceNames.insert(sourceName)
		}
	}

	public func cacheSeedManga(_ manga: Manga) {
		Task {
			try? await mangaStore.upsertDomain(manga)
		}
	}

	private func updateSection(for source: AnyMangaSource, state: SourceSearchSection.LoadState) {
		if let idx = sections.firstIndex(where: { $0.source.name == source.name }) {
			sections[idx].state = state
		} else {
			sections.append(SourceSearchSection(source: source, state: state))
		}
	}
}

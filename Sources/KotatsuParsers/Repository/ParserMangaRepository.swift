import Foundation
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork

public protocol ErrorResolutionHandling: Sendable {
	func resolve(_ error: Error) async -> Bool
}

public final class ParserMangaRepository: MangaRepositoryProtocol, @unchecked Sendable {
	public let source: AnyMangaSource
	public let sortOrders: Set<KotatsuCore.SortOrder>
	public let filterCapabilities: MangaListFilterCapabilities

	private let parser: any MangaParserProtocol
	private let httpClient: any HTTPClientProtocol
	private let mirrorSwitcher: MirrorSwitcher
	private let probeRecorder: SourceProbeRecorder
	private let detailsCache = MemoryContentCacheActor<Int64, Manga>(ttl: 300)
	private let pagesCache = MemoryContentCacheActor<Int64, [MangaPage]>(ttl: 600)
	private let relatedCache = MemoryContentCacheActor<Int64, [Manga]>(ttl: 600)
	private let mutex = MultiMutexActor<Int64>()
	private let errorHandler: (any ErrorResolutionHandling)?

	public init(
		parser: any MangaParserProtocol,
		httpClient: any HTTPClientProtocol,
		mirrorSwitcher: MirrorSwitcher,
		probeRecorder: SourceProbeRecorder,
		errorHandler: (any ErrorResolutionHandling)? = nil
	) {
		self.parser = parser
		self.source = parser.source
		self.sortOrders = parser.sortOrders
		self.filterCapabilities = parser.filterCapabilities
		self.httpClient = httpClient
		self.mirrorSwitcher = mirrorSwitcher
		self.probeRecorder = probeRecorder
		self.errorHandler = errorHandler
	}

	public func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga] {
		try await executeWithRecovery {
			try await self.probeRecorder.measure(sourceName: self.source.name) {
				try await self.parser.getList(offset: offset, order: order, filter: filter)
			}
		}
	}

	public func getDetails(manga: Manga) async throws -> Manga {
		try await mutex.withLock(for: manga.id) {
			if let cached = await self.detailsCache.get(manga.id) {
				return cached
			}
			let loaded = try await self.executeWithRecovery {
				try await self.probeRecorder.measure(sourceName: self.source.name) {
					try await self.parser.getDetails(manga: manga)
				}
			}
			await self.detailsCache.set(loaded, for: manga.id)
			return loaded
		}
	}

	public func getPages(chapter: MangaChapter) async throws -> [MangaPage] {
		try await mutex.withLock(for: chapter.id) {
			if let cached = await self.pagesCache.get(chapter.id) {
				return cached
			}
			let loaded = try await self.executeWithRecovery {
				try await self.probeRecorder.measure(sourceName: self.source.name) {
					try await self.parser.getPages(chapter: chapter)
				}
			}
			await self.pagesCache.set(loaded, for: chapter.id)
			return loaded
		}
	}

	public func getPageUrl(page: MangaPage) async throws -> String {
		try await executeWithRecovery {
			try await self.parser.getPageUrl(page: page)
		}
	}

	public func getFilterOptions() async throws -> MangaListFilterOptions {
		try await executeWithRecovery {
			try await self.parser.getFilterOptions()
		}
	}

	public func getRelated(seed: Manga) async throws -> [Manga] {
		try await mutex.withLock(for: seed.id) {
			if let cached = await self.relatedCache.get(seed.id) {
				return cached
			}
			let loaded = try await self.executeWithRecovery {
				try await self.parser.getRelated(seed: seed)
			}
			await self.relatedCache.set(loaded, for: seed.id)
			return loaded
		}
	}

	private func executeWithRecovery<T: Sendable>(
		_ operation: @Sendable () async throws -> T
	) async throws -> T {
		do {
			return try await operation()
		} catch let error as AppError {
			switch error {
			case .cloudFlareProtected, .authRequired:
				if let errorHandler, await errorHandler.resolve(error) {
					return try await operation()
				}
				throw error
			case .network(_, let statusCode) where statusCode == nil || (statusCode ?? 0) >= 500:
				if await mirrorSwitcher.trySwitchMirror(
					for: source,
					domains: parser.domains,
					httpClient: httpClient
				) != nil {
					return try await operation()
				}
				throw error
			default:
				throw error
			}
		}
	}
}

public actor MangaRepositoryFactory: MangaRepositoryFactoryProtocol {
	private final class WeakBox {
		weak var value: AnyObject?
		init(_ value: AnyObject) { self.value = value }
	}

	private let parserRegistry: ParserRegistryActor
	private let httpClient: any HTTPClientProtocol
	private let mirrorSwitcher: MirrorSwitcher
	private let probeRecorder: SourceProbeRecorder
	private let errorHandler: (any ErrorResolutionHandling)?
	private var cache: [String: WeakBox] = [:]

	public init(
		parserRegistry: ParserRegistryActor,
		httpClient: any HTTPClientProtocol,
		mirrorSwitcher: MirrorSwitcher = MirrorSwitcher(),
		probeRecorder: SourceProbeRecorder,
		errorHandler: (any ErrorResolutionHandling)? = nil
	) {
		self.parserRegistry = parserRegistry
		self.httpClient = httpClient
		self.mirrorSwitcher = mirrorSwitcher
		self.probeRecorder = probeRecorder
		self.errorHandler = errorHandler
	}

	public nonisolated func create(source: AnyMangaSource) -> any MangaRepositoryProtocol {
		// Synchronous protocol conformance returns a lazy delegating proxy or resolved repository
		DelegatingMangaRepository(source: source, factory: self)
	}

	public func resolveRepository(for source: AnyMangaSource) async throws -> any MangaRepositoryProtocol {
		if let existing = cache[source.name]?.value as? any MangaRepositoryProtocol {
			return existing
		}
		guard let parser = await parserRegistry.parser(for: source.name) else {
			throw AppError.unsupportedSource(sourceName: source.name)
		}
		let repo = ParserMangaRepository(
			parser: parser,
			httpClient: httpClient,
			mirrorSwitcher: mirrorSwitcher,
			probeRecorder: probeRecorder,
			errorHandler: errorHandler
		)
		cache[source.name] = WeakBox(repo)
		return repo
	}
}

private final class DelegatingMangaRepository: MangaRepositoryProtocol, @unchecked Sendable {
	let source: AnyMangaSource
	let sortOrders: Set<KotatsuCore.SortOrder> = Set(KotatsuCore.SortOrder.allCases)
	let filterCapabilities = MangaListFilterCapabilities()
	private let factory: MangaRepositoryFactory

	init(source: AnyMangaSource, factory: MangaRepositoryFactory) {
		self.source = source
		self.factory = factory
	}

	func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga] {
		try await factory.resolveRepository(for: source).getList(offset: offset, order: order, filter: filter)
	}

	func getDetails(manga: Manga) async throws -> Manga {
		try await factory.resolveRepository(for: source).getDetails(manga: manga)
	}

	func getPages(chapter: MangaChapter) async throws -> [MangaPage] {
		try await factory.resolveRepository(for: source).getPages(chapter: chapter)
	}

	func getPageUrl(page: MangaPage) async throws -> String {
		try await factory.resolveRepository(for: source).getPageUrl(page: page)
	}

	func getFilterOptions() async throws -> MangaListFilterOptions {
		try await factory.resolveRepository(for: source).getFilterOptions()
	}

	func getRelated(seed: Manga) async throws -> [Manga] {
		try await factory.resolveRepository(for: source).getRelated(seed: seed)
	}
}

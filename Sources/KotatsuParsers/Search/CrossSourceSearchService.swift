import Foundation
import KotatsuCore

public enum CrossSourceSearchEvent: Sendable {
	case started(source: AnyMangaSource)
	case completed(source: AnyMangaSource, results: [Manga])
	case failed(source: AnyMangaSource, message: String)
}

public final class CrossSourceSearchService: Sendable {
	private let repositoryFactory: MangaRepositoryFactory
	private let maxParallelism: Int
	private let logger = AppLogger(subsystem: .parsers, category: "CrossSourceSearch")

	public init(repositoryFactory: MangaRepositoryFactory, maxParallelism: Int = 4) {
		self.repositoryFactory = repositoryFactory
		self.maxParallelism = max(1, maxParallelism)
	}

	public func search(
		query: String,
		sources: [AnyMangaSource]
	) -> AsyncStream<CrossSourceSearchEvent> {
		let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
		let factory = repositoryFactory
		let limit = maxParallelism
		let log = logger

		return AsyncStream { continuation in
			let task = Task {
				guard !trimmed.isEmpty, !sources.isEmpty else {
					continuation.finish()
					return
				}

				let semaphore = AsyncSemaphore(value: limit)
				let filter = MangaListFilter(query: trimmed)

				await withTaskGroup(of: Void.self) { group in
					for source in sources {
						if Task.isCancelled { break }
						group.addTask {
							await semaphore.withPermit {
								if Task.isCancelled { return }
								continuation.yield(.started(source: source))
								do {
									let repo = try await factory.resolveRepository(for: source)
									let order = repo.sortOrders.contains(.relevance) ? KotatsuCore.SortOrder.relevance : repo.sortOrders.first
									let raw = try await repo.getList(offset: 0, order: order, filter: filter)
									if Task.isCancelled { return }

									var seen: Set<Int64> = []
									let unique = raw.filter { seen.insert($0.id).inserted }
									continuation.yield(.completed(source: source, results: unique))
								} catch is CancellationError {
									return
								} catch AppError.cancelled {
									return
								} catch {
									log.warning("Search failed for \(source.name): \(error.localizedDescription)")
									continuation.yield(.failed(source: source, message: error.localizedDescription))
								}
							}
						}
					}
				}
				continuation.finish()
			}

			continuation.onTermination = { _ in
				task.cancel()
			}
		}
	}
}

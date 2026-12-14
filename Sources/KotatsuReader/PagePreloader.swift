import Foundation
import UIKit
import KotatsuCore
import KotatsuNetwork

public actor PagePreloader {
	private let pageRepository: any ReaderPageRepositoryProtocol
	private let imageLoader: any ImageLoading
	private let semaphore = AsyncSemaphore(value: 2)
	private var activeTasks: [Int64: Task<Void, Never>] = [:]
	private var activeChapterId: Int64?

	public init(
		pageRepository: any ReaderPageRepositoryProtocol,
		imageLoader: any ImageLoading
	) {
		self.pageRepository = pageRepository
		self.imageLoader = imageLoader
	}

	public func loadVisiblePage(
		_ item: ReaderPageItem,
		onProgress: (@Sendable (Double) -> Void)? = nil
	) async throws -> UIImage {
		let url = try await pageRepository.resolveImageURL(for: item)
		return try await imageLoader.loadImage(from: url, sourceName: item.page.sourceName, onProgress: onProgress)
	}

	public func schedulePreload(
		around currentIndex: Int,
		in pages: [ReaderPageItem],
		preloadCount: Int
	) {
		guard !pages.isEmpty, preloadCount > 0 else { return }
		let chapterId = pages[0].chapterId
		if activeChapterId != chapterId {
			cancelAll()
			activeChapterId = chapterId
		}

		var targetIndices: [Int] = []
		for offset in 1...preloadCount {
			let next = currentIndex + offset
			if next < pages.count {
				targetIndices.append(next)
			}
		}
		if currentIndex - 1 >= 0 {
			targetIndices.append(currentIndex - 1)
		}

		let targetIds = Set(targetIndices.map { pages[$0].id })
		for (pageId, task) in activeTasks where !targetIds.contains(pageId) {
			task.cancel()
			activeTasks.removeValue(forKey: pageId)
		}

		for idx in targetIndices {
			let item = pages[idx]
			guard activeTasks[item.id] == nil else { continue }
			let task = Task {
				await semaphore.withPermit {
					if Task.isCancelled { return }
					do {
						let url = try await pageRepository.resolveImageURL(for: item)
						if Task.isCancelled { return }
						_ = try await imageLoader.loadImage(from: url, sourceName: item.page.sourceName)
					} catch {
						// Preload failures are non-fatal; visible page load handles retry UI
					}
				}
			}
			activeTasks[item.id] = task
		}
	}

	public func cancelAll() {
		for task in activeTasks.values {
			task.cancel()
		}
		activeTasks.removeAll()
		activeChapterId = nil
	}
}

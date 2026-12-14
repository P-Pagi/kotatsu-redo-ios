import Foundation
import KotatsuCore

public struct ChapterDisplayItem: Identifiable, Hashable, Sendable {
	public var id: Int64 { chapter.id }
	public let chapter: MangaChapter
	public let isCurrent: Bool
	public let isRead: Bool

	public init(chapter: MangaChapter, isCurrent: Bool, isRead: Bool) {
		self.chapter = chapter
		self.isCurrent = isCurrent
		self.isRead = isRead
	}
}

public enum ChapterListManager {
	public static func branches(in chapters: [MangaChapter]) -> [String?] {
		var seen: Set<String?> = []
		var ordered: [String?] = []
		for ch in chapters where seen.insert(ch.branch).inserted {
			ordered.append(ch.branch)
		}
		return ordered
	}

	public static func organize(
		chapters: [MangaChapter],
		selectedBranch: String?,
		history: MangaHistory?,
		ascending: Bool
	) -> [ChapterDisplayItem] {
		var seenIds: Set<Int64> = []
		let filtered = chapters.filter { chapter in
			chapter.branch == selectedBranch && seenIds.insert(chapter.id).inserted
		}

		// Preserve natural source order when numbers are missing (0 or equal), otherwise sort by volume/number
		let sorted: [MangaChapter]
		let hasExplicitNumbers = filtered.contains(where: { $0.number > 0 })
		if hasExplicitNumbers {
			let baseSorted = filtered.enumerated().sorted { lhs, rhs in
				if lhs.element.volume != rhs.element.volume {
					return lhs.element.volume < rhs.element.volume
				}
				if lhs.element.number != rhs.element.number && lhs.element.number > 0 && rhs.element.number > 0 {
					return lhs.element.number < rhs.element.number
				}
				return lhs.offset < rhs.offset
			}.map(\.element)
			sorted = ascending ? baseSorted : baseSorted.reversed()
		} else {
			sorted = ascending ? filtered : filtered.reversed()
		}

		let currentIndex = history.flatMap { h in
			sorted.firstIndex(where: { $0.id == h.chapterId })
		}

		return sorted.enumerated().map { idx, chapter in
			let isCurrent = history?.chapterId == chapter.id
			let isRead: Bool
			if let currentIndex {
				let isBeforeCurrent = ascending ? (idx < currentIndex) : (idx > currentIndex)
				let isCompletedLastChapter = isCurrent && (history?.percent ?? 0) >= 0.999
				isRead = isBeforeCurrent || isCompletedLastChapter
			} else {
				isRead = false
			}
			return ChapterDisplayItem(chapter: chapter, isCurrent: isCurrent, isRead: isRead)
		}
	}
}

import Foundation

public extension Manga {
	func preferredBranch(history: MangaHistory?) -> String? {
		guard let chapters, !chapters.isEmpty else { return nil }
		if let history, let current = chapters.first(where: { $0.id == history.chapterId }) {
			return current.branch
		}
		let groups = Dictionary(grouping: chapters, by: \.branch)
		if groups.count == 1 {
			return groups.keys.first ?? nil
		}
		for lang in Locale.preferredLanguages {
			let locale = Locale(identifier: lang)
			let displayLang = locale.localizedString(forLanguageCode: lang) ?? lang
			if let matched = groups.keys.compactMap({ $0 }).first(where: {
				$0.localizedCaseInsensitiveContains(displayLang) || $0.localizedCaseInsensitiveContains(lang)
			}) {
				return matched
			}
		}
		return groups.max(by: { $0.value.count < $1.value.count })?.key ?? nil
	}
}

public enum StableIDGenerator {
	/// Deterministic 64-bit FNV-1a hash for generating stable Manga/Chapter/Tag IDs from source + URL/key.
	public static func generate(sourceName: String, urlOrKey: String) -> Int64 {
		let input = "\(sourceName):\(urlOrKey)"
		var hash: UInt64 = 14695981039346656037
		let prime: UInt64 = 1099511628211
		for byte in input.utf8 {
			hash ^= UInt64(byte)
			hash = hash &* prime
		}
		return Int64(bitPattern: hash & 0x7FFF_FFFF_FFFF_FFFF)
	}
}

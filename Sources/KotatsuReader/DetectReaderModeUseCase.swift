import Foundation
import UIKit
import KotatsuCore
import KotatsuDatabase

public enum DetectReaderModeUseCase {
	private static let webtoonTagKeywords: Set<String> = [
		"manhwa", "manhua", "webtoon", "long strip", "long_strip", "long-strip", "vertical"
	]

	public static func resolveMode(
		mangaId: Int64,
		prefsStore: any MangaPrefsStoreProtocol,
		settings: AppSettings,
		manga: Manga? = nil,
		samplePageImage: UIImage? = nil,
		sampleAspectRatios: [CGFloat] = []
	) async -> ReaderMode {
		if let prefs = try? await prefsStore.find(mangaId: mangaId),
		   prefs.mode >= 0,
		   let explicit = ReaderMode(rawValue: prefs.mode) {
			return explicit
		}

		if settings.isReaderModeAutoDetectEnabled {
			if let manga, isWebtoonMetadata(manga) {
				return .webtoon
			}
			if let image = samplePageImage {
				let size = image.size
				if size.width > 0 && size.width * 1.8 < size.height {
					return .webtoon
				}
			}
			if sampleAspectRatios.contains(where: { $0 > 0 && $0 <= (1.0 / 1.8) }) {
				return .webtoon
			}
		}

		return ReaderMode(rawValue: settings.defaultReaderMode.rawValue) ?? .standard
	}

	private static func isWebtoonMetadata(_ manga: Manga) -> Bool {
		for tag in manga.tags {
			let key = tag.key.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
			let title = tag.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
			if webtoonTagKeywords.contains(key) || webtoonTagKeywords.contains(title) {
				return true
			}
		}
		return false
	}
}

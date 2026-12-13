import Foundation
import UIKit
import KotatsuCore
import KotatsuDatabase

public enum DetectReaderModeUseCase {
	public static func resolveMode(
		mangaId: Int64,
		prefsStore: any MangaPrefsStoreProtocol,
		settings: AppSettings,
		samplePageImage: UIImage? = nil
	) async -> ReaderMode {
		if let prefs = try? await prefsStore.find(mangaId: mangaId),
		   prefs.mode >= 0,
		   let explicit = ReaderMode(rawValue: prefs.mode) {
			return explicit
		}

		if settings.isReaderModeAutoDetectEnabled, let image = samplePageImage {
			let size = image.size
			if size.width > 0 && size.width * 1.8 < size.height {
				return .webtoon
			}
		}

		return ReaderMode(rawValue: settings.defaultReaderMode.rawValue) ?? .standard
	}
}

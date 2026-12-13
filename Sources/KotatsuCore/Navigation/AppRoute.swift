import Foundation

public enum AppRoute: Hashable, Sendable {
	case mangaDetails(mangaId: Int64)
	case reader(mangaId: Int64, chapterId: Int64?, page: Int?)
	case remoteList(sourceName: String)
	case search(query: String?)
	case downloads
	case bookmarks
	case categories
	case storageManagement
	case stats
	case settingsSection(SettingsSection)
	case browser(url: URL)
	case cloudFlare(url: URL, sourceName: String)
}

public enum SettingsSection: String, Hashable, Codable, Sendable, CaseIterable {
	case appearance
	case reader
	case sources
	case tracker
	case sync
	case backups
	case network
	case storage
	case security
	case about
}

public enum ModalSheetRoute: Identifiable, Hashable, Sendable {
	case browser(url: URL)
	case cloudFlare(url: URL, sourceName: String)
	case errorDetails(title: String, message: String)

	public var id: String {
		switch self {
		case .browser(let url): return "browser:\(url.absoluteString)"
		case .cloudFlare(let url, let source): return "cf:\(source):\(url.absoluteString)"
		case .errorDetails(let title, let message): return "error:\(title):\(message)"
		}
	}
}

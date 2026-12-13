import Foundation

/// Represents top-level navigation destinations, preserving Kotatsu-Redo's `NavItem`
/// concept while mapping to the primary iOS Phase 1 shell tabs.
public enum NavItem: String, Codable, Sendable, CaseIterable, Identifiable {
	case home = "HOME"
	case discover = "DISCOVER"
	case library = "LIBRARY"
	case history = "HISTORY"
	case settings = "SETTINGS"
	case local = "LOCAL"
	case sources = "SOURCES"
	case suggestions = "SUGGESTIONS"
	case feed = "FEED"
	case updated = "UPDATED"
	case bookmarks = "BOOKMARKS"
	case stats = "STATS"

	public var id: String { rawValue }

	public static let phase1Defaults: [NavItem] = [
		.home,
		.discover,
		.library,
		.history,
		.settings,
	]

	public var title: String {
		switch self {
		case .home: return "Home"
		case .discover: return "Discover"
		case .library: return "Library"
		case .history: return "History"
		case .settings: return "Settings"
		case .local: return "On Device"
		case .sources: return "Sources"
		case .suggestions: return "Suggestions"
		case .feed: return "Feed"
		case .updated: return "Updated"
		case .bookmarks: return "Bookmarks"
		case .stats: return "Statistics"
		}
	}

	public var systemImage: String {
		switch self {
		case .home: return "house"
		case .discover: return "safari"
		case .library: return "books.vertical"
		case .history: return "clock"
		case .settings: return "gearshape"
		case .local: return "internaldrive"
		case .sources: return "globe"
		case .suggestions: return "sparkles"
		case .feed: return "newspaper"
		case .updated: return "bell"
		case .bookmarks: return "bookmark"
		case .stats: return "chart.bar"
		}
	}
}

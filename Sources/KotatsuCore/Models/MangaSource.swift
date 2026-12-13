import Foundation

public enum ContentType: String, Codable, Sendable, CaseIterable {
	case manga = "MANGA"
	case hentai = "HENTAI"
	case comics = "COMICS"
	case other = "OTHER"
	case manhwa = "MANHWA"
	case manhua = "MANHUA"
	case novel = "NOVEL"
	case oneShot = "ONE_SHOT"
	case doujinshi = "DOUJINSHI"
	case imageSet = "IMAGE_SET"
	case artistCG = "ARTIST_CG"
	case gameCG = "GAME_CG"
	case book = "BOOK"
}

public protocol MangaSourceProtocol: Sendable {
	var name: String { get }
}

public struct AnyMangaSource: MangaSourceProtocol, Hashable, Codable, Sendable {
	public let name: String
	public let title: String
	public let localeIdentifier: String?
	public let contentType: ContentType
	public let isNsfw: Bool

	public init(
		name: String,
		title: String? = nil,
		localeIdentifier: String? = nil,
		contentType: ContentType = .manga,
		isNsfw: Bool? = nil
	) {
		self.name = name
		self.title = title ?? name
		self.localeIdentifier = localeIdentifier
		self.contentType = contentType
		self.isNsfw = isNsfw ?? (contentType == .hentai)
	}

	public static let local = AnyMangaSource(name: "LOCAL", title: "Local Storage", contentType: .other, isNsfw: false)
	public static let unknown = AnyMangaSource(name: "UNKNOWN", title: "Unknown", contentType: .other, isNsfw: false)
	public static let test = AnyMangaSource(name: "TEST", title: "Test Parser", contentType: .other, isNsfw: false)
}

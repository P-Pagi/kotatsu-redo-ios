import Foundation

public enum DeepLinkTarget: Equatable, Sendable {
	case manga(id: Int64)
	case about
	case syncSettings
	case resetPassword(token: String?)
	case scrobblerAuth(service: String, url: URL)
	case unsupported(URL)
}

public enum DeepLinkParser {
	public static func parse(_ url: URL) -> DeepLinkTarget {
		guard let scheme = url.scheme?.lowercased() else {
			return .unsupported(url)
		}

		let components = URLComponents(url: url, resolvingAgainstBaseURL: true)

		if scheme == "kotatsu" {
			let host = url.host?.lowercased() ?? ""
			switch host {
			case "manga", "kotatsu.app":
				if let idString = components?.queryItems?.first(where: { $0.name == "id" })?.value,
				   let id = Int64(idString) {
					return .manga(id: id)
				}
				if let last = Int64(url.lastPathComponent) {
					return .manga(id: last)
				}
			case "about":
				return .about
			case "sync-settings":
				return .syncSettings
			case "reset-password":
				let token = components?.queryItems?.first(where: { $0.name == "token" })?.value
				return .resetPassword(token: token)
			case "shikimori-auth", "anilist-auth", "mal-auth", "kitsu-auth", "mangabaka-auth", "hardcover-auth":
				return .scrobblerAuth(service: host.replacingOccurrences(of: "-auth", with: ""), url: url)
			default:
				break
			}
		}

		if scheme == "https" || scheme == "http" {
			let host = url.host?.lowercased() ?? ""
			if (host == "kotatsuredo.app" || host == "kotatsu.app"), url.path == "/manga" {
				if let idString = components?.queryItems?.first(where: { $0.name == "id" })?.value,
				   let id = Int64(idString) {
					return .manga(id: id)
				}
			}
		}

		if scheme == "app.kotatsuredo" {
			return .scrobblerAuth(service: "comick", url: url)
		}

		if scheme == "kotatsu+kitsu" {
			return .scrobblerAuth(service: "kitsu", url: url)
		}

		return .unsupported(url)
	}
}

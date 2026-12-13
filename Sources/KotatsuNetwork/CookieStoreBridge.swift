import Foundation
import WebKit

public protocol CookieManaging: Sendable {
	func cookies(for url: URL) -> [HTTPCookie]
	func setCookies(_ cookies: [HTTPCookie], for url: URL)
	func clearCookies(for host: String)
	func syncFromWebKit() async
}

public final class URLSessionCookieStore: CookieManaging, @unchecked Sendable {
	private let storage: HTTPCookieStorage

	public init(storage: HTTPCookieStorage = .shared) {
		self.storage = storage
		self.storage.cookieAcceptPolicy = .always
	}

	public func cookies(for url: URL) -> [HTTPCookie] {
		storage.cookies(for: url) ?? []
	}

	public func setCookies(_ cookies: [HTTPCookie], for url: URL) {
		storage.setCookies(cookies, for: url, mainDocumentURL: url)
	}

	public func clearCookies(for host: String) {
		guard let all = storage.cookies else { return }
		for cookie in all where cookie.domain.contains(host) {
			storage.deleteCookie(cookie)
		}
	}

	@MainActor
	public func syncFromWebKit() async {
		let wkCookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
		for cookie in wkCookies {
			storage.setCookie(cookie)
		}
	}
}

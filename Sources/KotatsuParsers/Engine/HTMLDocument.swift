import Foundation
import SwiftSoup
import KotatsuCore

public struct HTMLElement: Sendable {
	fileprivate let element: Element

	public func select(_ cssQuery: String) throws -> [HTMLElement] {
		do {
			return try element.select(cssQuery).array().map(HTMLElement.init(element:))
		} catch {
			throw AppError.parser(sourceName: "html", message: "Invalid CSS selector '\(cssQuery)': \(error.localizedDescription)")
		}
	}

	public func selectFirst(_ cssQuery: String) throws -> HTMLElement? {
		do {
			return try element.select(cssQuery).first().map(HTMLElement.init(element:))
		} catch {
			throw AppError.parser(sourceName: "html", message: "Invalid CSS selector '\(cssQuery)': \(error.localizedDescription)")
		}
	}

	public func text() -> String {
		(try? element.text()) ?? ""
	}

	public func ownText() -> String {
		element.ownText()
	}

	public func attr(_ key: String) -> String {
		(try? element.attr(key)) ?? ""
	}

	public func absUrl(_ key: String) -> String {
		(try? element.absUrl(key)) ?? ""
	}

	public func html() -> String {
		(try? element.html()) ?? ""
	}

	public func outerHtml() -> String {
		(try? element.outerHtml()) ?? ""
	}
}

public struct HTMLDocument: @unchecked Sendable {
	private let document: Document
	public let baseURL: String

	public static func parse(html: String, baseURL: String = "") throws -> HTMLDocument {
		do {
			let doc = try SwiftSoup.parse(html, baseURL)
			return HTMLDocument(document: doc, baseURL: baseURL)
		} catch {
			throw AppError.parser(sourceName: "html", message: "HTML parse failed: \(error.localizedDescription)")
		}
	}

	public func select(_ cssQuery: String) throws -> [HTMLElement] {
		do {
			return try document.select(cssQuery).array().map(HTMLElement.init(element:))
		} catch {
			throw AppError.parser(sourceName: "html", message: "Invalid CSS selector '\(cssQuery)': \(error.localizedDescription)")
		}
	}

	public func selectFirst(_ cssQuery: String) throws -> HTMLElement? {
		do {
			return try document.select(cssQuery).first().map(HTMLElement.init(element:))
		} catch {
			throw AppError.parser(sourceName: "html", message: "Invalid CSS selector '\(cssQuery)': \(error.localizedDescription)")
		}
	}

	public func title() -> String {
		(try? document.title()) ?? ""
	}
}

public enum URLResolver {
	public static func resolve(_ pathOrURL: String, against baseURL: String) -> String {
		let trimmed = pathOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return baseURL }
		if let absolute = URL(string: trimmed), absolute.scheme != nil {
			return absolute.absoluteString
		}
		guard let base = URL(string: baseURL),
		      let resolved = URL(string: trimmed, relativeTo: base)?.absoluteURL else {
			return trimmed
		}
		return resolved.absoluteString
	}
}

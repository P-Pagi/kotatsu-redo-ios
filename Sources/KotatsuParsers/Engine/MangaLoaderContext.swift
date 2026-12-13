import Foundation
import KotatsuCore
import KotatsuNetwork

public protocol MangaLoaderContextProtocol: Sendable {
	func httpGet(url: URL, headers: [String: String], sourceName: String?) async throws -> HTTPResponse
	func httpPost(url: URL, headers: [String: String], body: Data?, sourceName: String?) async throws -> HTTPResponse
	func httpHead(url: URL, headers: [String: String], sourceName: String?) async throws -> HTTPResponse
	func parseHTML(_ html: String, baseURL: String) throws -> HTMLDocument
	func resolveDomain(for source: AnyMangaSource, defaultDomains: [String]) -> String
}

public final class MangaLoaderContextImpl: MangaLoaderContextProtocol, Sendable {
	private let httpClient: any HTTPClientProtocol
	private let securityValidator: ParserURLSecurityValidator

	public init(
		httpClient: any HTTPClientProtocol,
		securityValidator: ParserURLSecurityValidator = ParserURLSecurityValidator()
	) {
		self.httpClient = httpClient
		self.securityValidator = securityValidator
	}

	public func httpGet(url: URL, headers: [String: String] = [:], sourceName: String? = nil) async throws -> HTTPResponse {
		try await securityValidator.validateURL(url)
		return try await httpClient.get(url, queryItems: [], headers: headers, sourceName: sourceName)
	}

	public func httpPost(url: URL, headers: [String: String] = [:], body: Data? = nil, sourceName: String? = nil) async throws -> HTTPResponse {
		try await securityValidator.validateURL(url)
		return try await httpClient.post(url, headers: headers, body: body, sourceName: sourceName)
	}

	public func httpHead(url: URL, headers: [String: String] = [:], sourceName: String? = nil) async throws -> HTTPResponse {
		try await securityValidator.validateURL(url)
		return try await httpClient.head(url, headers: headers, sourceName: sourceName)
	}

	public func parseHTML(_ html: String, baseURL: String) throws -> HTMLDocument {
		try HTMLDocument.parse(html: html, baseURL: baseURL)
	}

	public func resolveDomain(for source: AnyMangaSource, defaultDomains: [String]) -> String {
		let settings = SourceSettings(sourceName: source.name)
		if let custom = settings.domain, !custom.isEmpty {
			return custom
		}
		return defaultDomains.first ?? ""
	}
}

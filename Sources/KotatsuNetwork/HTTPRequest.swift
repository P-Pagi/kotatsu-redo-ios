import Foundation
import KotatsuCore

public enum HTTPMethod: String, Sendable {
	case get = "GET"
	case post = "POST"
	case head = "HEAD"
}

public struct HTTPRequestDescriptor: Sendable {
	public let url: URL
	public let method: HTTPMethod
	public let queryItems: [URLQueryItem]
	public let headers: [String: String]
	public let body: Data?
	public let timeoutInterval: TimeInterval
	public let sourceName: String?
	public let securityPolicy: RequestSecurityPolicy

	public init(
		url: URL,
		method: HTTPMethod = .get,
		queryItems: [URLQueryItem] = [],
		headers: [String: String] = [:],
		body: Data? = nil,
		timeoutInterval: TimeInterval = 20,
		sourceName: String? = nil,
		securityPolicy: RequestSecurityPolicy = .parserRestricted
	) {
		self.url = url
		self.method = method
		self.queryItems = queryItems
		self.headers = headers
		self.body = body
		self.timeoutInterval = timeoutInterval
		self.sourceName = sourceName
		self.securityPolicy = securityPolicy
	}

	public func buildURLRequest() throws -> URLRequest {
		var resolvedURL = url
		if !queryItems.isEmpty {
			guard var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else {
				throw AppError.network(underlying: "Invalid URL components for \(url.absoluteString)", statusCode: nil)
			}
			var merged = components.queryItems ?? []
			merged.append(contentsOf: queryItems)
			components.queryItems = merged
			guard let built = components.url else {
				throw AppError.network(underlying: "Failed to build URL with query items", statusCode: nil)
			}
			resolvedURL = built
		}

		var request = URLRequest(url: resolvedURL, timeoutInterval: timeoutInterval)
		request.httpMethod = method.rawValue
		request.httpBody = body
		for (key, value) in headers {
			request.setValue(value, forHTTPHeaderField: key)
		}
		return request
	}
}

public struct HTTPResponse: Sendable {
	public let statusCode: Int
	public let finalURL: URL
	public let headers: [String: String]
	public let data: Data

	public init(statusCode: Int, finalURL: URL, headers: [String: String], data: Data) {
		self.statusCode = statusCode
		self.finalURL = finalURL
		self.headers = headers
		self.data = data
	}

	public func asString(encoding: String.Encoding = .utf8) throws -> String {
		if let decoded = String(data: data, encoding: encoding) {
			return decoded
		}
		if let latin1 = String(data: data, encoding: .isoLatin1) {
			return latin1
		}
		throw AppError.network(underlying: "Unable to decode response body as text", statusCode: statusCode)
	}

	public func decodeJSON<T: Decodable>(_ type: T.Type, decoder: JSONDecoder = JSONDecoder()) throws -> T {
		do {
			return try decoder.decode(type, from: data)
		} catch {
			throw AppError.parser(
				sourceName: finalURL.host ?? "unknown",
				message: "JSON decode failed: \(error.localizedDescription)"
			)
		}
	}

	public func asJSONObject() throws -> Any {
		do {
			return try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
		} catch {
			throw AppError.parser(
				sourceName: finalURL.host ?? "unknown",
				message: "Invalid JSON payload: \(error.localizedDescription)"
			)
		}
	}
}

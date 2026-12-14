import Foundation
import Network
import KotatsuCore

public protocol HTTPClientProtocol: Sendable {
	func execute(_ descriptor: HTTPRequestDescriptor) async throws -> HTTPResponse
	func executeWithProgress(_ descriptor: HTTPRequestDescriptor, onProgress: @escaping @Sendable (Double) -> Void) async throws -> HTTPResponse
	func get(_ url: URL, queryItems: [URLQueryItem], headers: [String: String], sourceName: String?) async throws -> HTTPResponse
	func post(_ url: URL, headers: [String: String], body: Data?, sourceName: String?) async throws -> HTTPResponse
	func head(_ url: URL, headers: [String: String], sourceName: String?) async throws -> HTTPResponse
	func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public extension HTTPClientProtocol {
	func executeWithProgress(
		_ descriptor: HTTPRequestDescriptor,
		onProgress: @escaping @Sendable (Double) -> Void
	) async throws -> HTTPResponse {
		onProgress(0.05)
		let response = try await execute(descriptor)
		onProgress(1.0)
		return response
	}

	func get(
		_ url: URL,
		queryItems: [URLQueryItem] = [],
		headers: [String: String] = [:],
		sourceName: String? = nil
	) async throws -> HTTPResponse {
		try await execute(HTTPRequestDescriptor(url: url, method: .get, queryItems: queryItems, headers: headers, sourceName: sourceName))
	}

	func post(
		_ url: URL,
		headers: [String: String] = [:],
		body: Data? = nil,
		sourceName: String? = nil
	) async throws -> HTTPResponse {
		try await execute(HTTPRequestDescriptor(url: url, method: .post, headers: headers, body: body, sourceName: sourceName))
	}

	func head(
		_ url: URL,
		headers: [String: String] = [:],
		sourceName: String? = nil
	) async throws -> HTTPResponse {
		try await execute(HTTPRequestDescriptor(url: url, method: .head, headers: headers, sourceName: sourceName))
	}
}

public enum DoHConfigurator {
	public static func configurePrivacyContext(for provider: DoHProviderPreference) {
		switch provider {
		case .none:
			break
		case .google:
			if let url = URL(string: "https://dns.google/dns-query") {
				NWParameters.PrivacyContext.default.requireEncryptedNameResolution(
					true,
					fallbackResolver: .https(url, serverAddresses: [])
				)
			}
		case .cloudflare:
			if let url = URL(string: "https://cloudflare-dns.com/dns-query") {
				NWParameters.PrivacyContext.default.requireEncryptedNameResolution(
					true,
					fallbackResolver: .https(url, serverAddresses: [])
				)
			}
		case .adguard:
			if let url = URL(string: "https://dns.adguard-dns.com/dns-query") {
				NWParameters.PrivacyContext.default.requireEncryptedNameResolution(
					true,
					fallbackResolver: .https(url, serverAddresses: [])
				)
			}
		case .zeroMs:
			if let url = URL(string: "https://zero.ms/dns-query") {
				NWParameters.PrivacyContext.default.requireEncryptedNameResolution(
					true,
					fallbackResolver: .https(url, serverAddresses: [])
				)
			}
		}
	}
}

public final class URLSessionHTTPClient: HTTPClientProtocol, Sendable {
	private let session: URLSession
	private let cookieStore: any CookieManaging
	private let headersInterceptor = CommonHeadersInterceptor()
	private let retryPolicy: RetryPolicy
	private let securityValidator: ParserURLSecurityValidator
	private let logger = AppLogger(subsystem: .network, category: "HTTPClient")

	public init(
		configuration: URLSessionConfiguration = .default,
		cookieStore: any CookieManaging = URLSessionCookieStore(),
		retryPolicy: RetryPolicy = RetryPolicy(),
		securityValidator: ParserURLSecurityValidator = ParserURLSecurityValidator()
	) {
		configuration.timeoutIntervalForRequest = 20
		configuration.timeoutIntervalForResource = 60
		configuration.httpCookieAcceptPolicy = .always
		configuration.httpShouldSetCookies = true
		self.session = URLSession(configuration: configuration)
		self.cookieStore = cookieStore
		self.retryPolicy = retryPolicy
		self.securityValidator = securityValidator
	}

	public func execute(_ descriptor: HTTPRequestDescriptor) async throws -> HTTPResponse {
		if descriptor.securityPolicy == .parserRestricted {
			try await securityValidator.validateURL(descriptor.url)
		}
		var request = try descriptor.buildURLRequest()
		headersInterceptor.apply(to: &request, sourceName: descriptor.sourceName)

		var lastError: Error?
		for attempt in 1...retryPolicy.maxAttempts {
			do {
				let (data, httpResponse) = try await performDataTask(
					for: request,
					securityPolicy: descriptor.securityPolicy
				)
				let headers = normalizedHeaders(from: httpResponse)
				let finalURL = httpResponse.url ?? request.url ?? descriptor.url

				if CloudFlareResponseDetector.isCloudFlareChallenge(
					statusCode: httpResponse.statusCode,
					headers: headers,
					data: data
				) {
					throw AppError.cloudFlareProtected(
						url: finalURL.absoluteString,
						sourceName: descriptor.sourceName ?? finalURL.host ?? "unknown"
					)
				}

				if httpResponse.statusCode == 401 {
					throw AppError.authRequired(sourceName: descriptor.sourceName ?? finalURL.host ?? "unknown")
				}

				if httpResponse.statusCode == 404 {
					throw AppError.notFound(url: finalURL.absoluteString)
				}

				if httpResponse.statusCode == 429 {
					let retryAfter = RateLimitHandler.parseRetryAfterSeconds(from: headers)
					let suffix = retryAfter.map { " Retry after \(Int($0))s." } ?? ""
					throw AppError.network(underlying: "Rate limited by server.\(suffix)", statusCode: 429)
				}

				if retryPolicy.shouldRetry(statusCode: httpResponse.statusCode, method: descriptor.method),
				   attempt < retryPolicy.maxAttempts {
					let delay = retryPolicy.delayForAttempt(attempt)
					logger.warning("Retrying HTTP \(httpResponse.statusCode) in \(delay)s")
					try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
					continue
				}

				if !(200...399).contains(httpResponse.statusCode) {
					throw AppError.network(
						underlying: HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode),
						statusCode: httpResponse.statusCode
					)
				}

				return HTTPResponse(
					statusCode: httpResponse.statusCode,
					finalURL: finalURL,
					headers: headers,
					data: data
				)
			} catch let appError as AppError {
				throw appError
			} catch let securityError as URLSecurityError {
				throw securityError
			} catch {
				lastError = error
				if (error as? URLError)?.code == .timedOut || (error as? URLError)?.code == .networkConnectionLost,
				   descriptor.method == .get,
				   attempt < retryPolicy.maxAttempts {
					let delay = retryPolicy.delayForAttempt(attempt)
					try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
					continue
				}
				throw mapURLError(error)
			}
		}

		throw mapURLError(lastError ?? AppError.network(underlying: "Request failed", statusCode: nil))
	}

	public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
		if let url = request.url {
			try await securityValidator.validateURL(url)
		}
		return try await performDataTask(for: request, securityPolicy: .parserRestricted)
	}

	public func executeWithProgress(
		_ descriptor: HTTPRequestDescriptor,
		onProgress: @escaping @Sendable (Double) -> Void
	) async throws -> HTTPResponse {
		if descriptor.securityPolicy == .parserRestricted {
			try await securityValidator.validateURL(descriptor.url)
		}
		var request = try descriptor.buildURLRequest()
		headersInterceptor.apply(to: &request, sourceName: descriptor.sourceName)

		var lastError: Error?
		for attempt in 1...retryPolicy.maxAttempts {
			do {
				let (data, httpResponse) = try await performDataTaskWithProgress(
					for: request,
					securityPolicy: descriptor.securityPolicy,
					onProgress: onProgress
				)
				let headers = normalizedHeaders(from: httpResponse)
				let finalURL = httpResponse.url ?? request.url ?? descriptor.url

				if CloudFlareResponseDetector.isCloudFlareChallenge(
					statusCode: httpResponse.statusCode,
					headers: headers,
					body: data
				) {
					throw AppError.cloudFlareProtected(sourceName: descriptor.sourceName ?? finalURL.host ?? "unknown", url: finalURL)
				}

				if httpResponse.statusCode == 401 || httpResponse.statusCode == 403 {
					if let bodyStr = String(data: data.prefix(2048), encoding: .utf8),
					   bodyStr.localizedCaseInsensitiveContains("login") && bodyStr.localizedCaseInsensitiveContains("password") {
						throw AppError.authRequired(sourceName: descriptor.sourceName ?? finalURL.host ?? "unknown")
					}
				}

				if !(200..<300).contains(httpResponse.statusCode) {
					if retryPolicy.shouldRetry(statusCode: httpResponse.statusCode, attempt: attempt) {
						let delay = retryPolicy.delay(forAttempt: attempt)
						try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
						continue
					}
					throw AppError.network(underlying: "HTTP \(httpResponse.statusCode)", statusCode: httpResponse.statusCode)
				}

				onProgress(1.0)
				return HTTPResponse(
					statusCode: httpResponse.statusCode,
					headers: headers,
					data: data,
					finalURL: finalURL
				)
			} catch let appError as AppError {
				throw appError
			} catch let urlError as URLSecurityError {
				throw urlError.asAppError
			} catch is CancellationError {
				throw AppError.cancelled
			} catch {
				lastError = error
				if retryPolicy.shouldRetry(error: error, attempt: attempt) {
					let delay = retryPolicy.delay(forAttempt: attempt)
					try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
					continue
				}
				throw mapURLError(error)
			}
		}

		throw mapURLError(lastError ?? AppError.network(underlying: "Request failed", statusCode: nil))
	}

	private func performDataTaskWithProgress(
		for request: URLRequest,
		securityPolicy: RequestSecurityPolicy,
		onProgress: @escaping @Sendable (Double) -> Void
	) async throws -> (Data, HTTPURLResponse) {
		let delegate: TaskRedirectSecurityDelegate? = (securityPolicy == .parserRestricted)
			? TaskRedirectSecurityDelegate(initialURL: request.url, validator: securityValidator)
			: nil
		let box = ProgressTaskBox()

		return try await withTaskCancellationHandler {
			try await withCheckedThrowingContinuation { continuation in
				let task = session.dataTask(with: request) { data, response, error in
					box.invalidateObserver()
					if let rejected = delegate?.rejectionError {
						continuation.resume(throwing: rejected)
						return
					}
					if let error {
						continuation.resume(throwing: error)
						return
					}
					guard let data, let httpResponse = response as? HTTPURLResponse else {
						continuation.resume(throwing: AppError.network(underlying: "Invalid HTTP response", statusCode: nil))
						return
					}
					continuation.resume(returning: (data, httpResponse))
				}
				task.delegate = delegate
				let observation = task.progress.observe(\.fractionCompleted, options: [.new]) { progress, _ in
					let fraction = progress.fractionCompleted
					if fraction.isFinite && fraction > 0 {
						onProgress(min(max(0, fraction), 0.99))
					}
				}
				box.set(task: task, observation: observation)
				task.resume()
			}
		} onCancel: {
			box.cancel()
		}
	}

	private func performDataTask(
		for request: URLRequest,
		securityPolicy: RequestSecurityPolicy
	) async throws -> (Data, HTTPURLResponse) {
		let delegate: TaskRedirectSecurityDelegate? = (securityPolicy == .parserRestricted)
			? TaskRedirectSecurityDelegate(initialURL: request.url, validator: securityValidator)
			: nil
		do {
			let (data, response) = try await session.data(for: request, delegate: delegate)
			if let rejected = delegate?.rejectionError {
				throw rejected
			}
			guard let httpResponse = response as? HTTPURLResponse else {
				throw AppError.network(underlying: "Invalid HTTP response", statusCode: nil)
			}
			return (data, httpResponse)
		} catch {
			if let rejected = delegate?.rejectionError {
				throw rejected
			}
			throw error
		}
	}

	private func normalizedHeaders(from response: HTTPURLResponse) -> [String: String] {
		var result: [String: String] = [:]
		for (k, v) in response.allHeaderFields {
			if let key = k as? String, let val = v as? String {
				result[key] = val
			}
		}
		return result
	}

	private func mapURLError(_ error: Error) -> AppError {
		if let appError = error as? AppError { return appError }
		if let urlError = error as? URLError {
			switch urlError.code {
			case .cancelled:
				return .cancelled
			case .timedOut:
				return .network(underlying: "Request timed out", statusCode: nil)
			case .notConnectedToInternet, .networkConnectionLost:
				return .network(underlying: "No internet connection", statusCode: nil)
			case .serverCertificateHasBadDate, .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .secureConnectionFailed:
				return .network(underlying: "SSL/TLS verification failed: \(urlError.localizedDescription)", statusCode: nil)
			default:
				return .network(underlying: urlError.localizedDescription, statusCode: nil)
			}
		}
		return .network(underlying: error.localizedDescription, statusCode: nil)
	}
}

public final class TaskRedirectSecurityDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
	private let validator: ParserURLSecurityValidator
	private let maxRedirects: Int
	private let lock = NSLock()
	private var redirectCount = 0
	private var visitedURLs: Set<String> = []
	private var currentOriginURL: URL?
	public private(set) var rejectionError: URLSecurityError?

	public init(initialURL: URL?, validator: ParserURLSecurityValidator, maxRedirects: Int = 10) {
		self.validator = validator
		self.maxRedirects = maxRedirects
		self.currentOriginURL = initialURL
		if let initialURL {
			self.visitedURLs.insert(initialURL.absoluteString)
		}
	}

	public func urlSession(
		_ session: URLSession,
		task: URLSessionTask,
		willPerformHTTPRedirection response: HTTPURLResponse,
		newRequest request: URLRequest,
		completionHandler: @escaping (URLRequest?) -> Void
	) {
		guard let nextURL = request.url else {
			recordRejection(.redirectRejected)
			completionHandler(nil)
			return
		}

		let (prevURL, count, visited) = lock.withLock { () -> (URL?, Int, Set<String>) in
			redirectCount += 1
			return (currentOriginURL, redirectCount, visitedURLs)
		}

		guard let previous = prevURL ?? response.url else {
			recordRejection(.redirectRejected)
			completionHandler(nil)
			return
		}

		Task {
			do {
				try await validator.validateRedirect(
					from: previous,
					to: nextURL,
					redirectCount: count,
					maxRedirects: maxRedirects,
					visitedURLs: visited
				)
				let sanitizedRequest = Self.stripCrossOriginCredentials(from: request, previousURL: previous, nextURL: nextURL)
				lock.withLock {
					visitedURLs.insert(nextURL.absoluteString)
					currentOriginURL = nextURL
				}
				completionHandler(sanitizedRequest)
			} catch let securityErr as URLSecurityError {
				recordRejection(securityErr)
				completionHandler(nil)
			} catch {
				recordRejection(.redirectRejected)
				completionHandler(nil)
			}
		}
	}

	private func recordRejection(_ error: URLSecurityError) {
		lock.withLock {
			if rejectionError == nil {
				rejectionError = error
			}
		}
	}

	public static func stripCrossOriginCredentials(
		from request: URLRequest,
		previousURL: URL,
		nextURL: URL
	) -> URLRequest {
		let sameOrigin = previousURL.scheme?.lowercased() == nextURL.scheme?.lowercased()
			&& previousURL.host?.lowercased() == nextURL.host?.lowercased()
			&& previousURL.port == nextURL.port
		guard !sameOrigin else { return request }
		var sanitized = request
		sanitized.setValue(nil, forHTTPHeaderField: "Authorization")
		sanitized.setValue(nil, forHTTPHeaderField: "Cookie")
		return sanitized
	}
}

/// Deterministic mock HTTP client for parser and networking unit tests.
public actor StubHTTPClient: HTTPClientProtocol {
	public typealias Handler = @Sendable (HTTPRequestDescriptor) async throws -> HTTPResponse

	private var handlers: [Handler] = []
	private var fallbackHandler: Handler?
	public private(set) var recordedRequests: [HTTPRequestDescriptor] = []

	public init(handler: Handler? = nil) {
		self.fallbackHandler = handler
	}

	public func enqueue(_ handler: @escaping Handler) {
		handlers.append(handler)
	}

	public func setFallback(_ handler: @escaping Handler) {
		fallbackHandler = handler
	}

	public func execute(_ descriptor: HTTPRequestDescriptor) async throws -> HTTPResponse {
		recordedRequests.append(descriptor)
		if !handlers.isEmpty {
			let next = handlers.removeFirst()
			return try await next(descriptor)
		}
		if let fallbackHandler {
			return try await fallbackHandler(descriptor)
		}
		throw AppError.network(underlying: "No stubbed response for \(descriptor.url.absoluteString)", statusCode: nil)
	}

	public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
		guard let url = request.url else {
			throw AppError.network(underlying: "Missing URL", statusCode: nil)
		}
		let descriptor = HTTPRequestDescriptor(url: url, method: HTTPMethod(rawValue: request.httpMethod ?? "GET") ?? .get)
		let response = try await execute(descriptor)
		let http = HTTPURLResponse(
			url: response.finalURL,
			statusCode: response.statusCode,
			httpVersion: "HTTP/1.1",
			headerFields: response.headers
		)!
		return (response.data, http)
	}
}

private final class ProgressTaskBox: @unchecked Sendable {
	private let lock = NSLock()
	private var task: URLSessionDataTask?
	private var observation: NSKeyValueObservation?
	private var cancelled = false

	func set(task: URLSessionDataTask, observation: NSKeyValueObservation) {
		var shouldCancel = false
		lock.withLock {
			self.task = task
			self.observation = observation
			shouldCancel = cancelled
		}
		if shouldCancel {
			task.cancel()
		}
	}

	func invalidateObserver() {
		lock.withLock {
			observation?.invalidate()
			observation = nil
		}
	}

	func cancel() {
		let taskToCancel: URLSessionDataTask? = lock.withLock {
			cancelled = true
			observation?.invalidate()
			observation = nil
			return task
		}
		taskToCancel?.cancel()
	}
}

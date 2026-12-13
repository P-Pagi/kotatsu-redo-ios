import Foundation
import KotatsuCore

public struct CommonHeadersInterceptor: Sendable {
	public static let defaultUserAgent =
		"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

	public init() {}

	public func apply(to request: inout URLRequest, sourceName: String?) {
		if let sourceName {
			let settings = SourceSettings(sourceName: sourceName)
			if let cfUA = settings.cloudFlareUserAgent, !cfUA.isEmpty {
				request.setValue(cfUA, forHTTPHeaderField: "User-Agent")
			}
		}
		if request.value(forHTTPHeaderField: "User-Agent") == nil {
			request.setValue(Self.defaultUserAgent, forHTTPHeaderField: "User-Agent")
		}
		if request.value(forHTTPHeaderField: "Accept-Language") == nil {
			let lang = Locale.preferredLanguages.first ?? "en-US"
			request.setValue(lang, forHTTPHeaderField: "Accept-Language")
		}
		if request.value(forHTTPHeaderField: "Referer") == nil, let url = request.url, let host = url.host, let scheme = url.scheme {
			request.setValue("\(scheme)://\(host)/", forHTTPHeaderField: "Referer")
		}
	}
}

public enum RateLimitHandler {
	public static func parseRetryAfterSeconds(from headers: [String: String]) -> TimeInterval? {
		guard let raw = headers.first(where: { $0.key.caseInsensitiveCompare("Retry-After") == .orderedSame })?.value else {
			return nil
		}
		if let seconds = TimeInterval(raw.trimmingCharacters(in: .whitespacesAndNewlines)) {
			return max(0, seconds)
		}
		let formatter = DateFormatter()
		formatter.locale = Locale(identifier: "en_US_POSIX")
		formatter.timeZone = TimeZone(secondsFromGMT: 0)
		formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
		if let date = formatter.date(from: raw) {
			return max(0, date.timeIntervalSinceNow)
		}
		return nil
	}
}

public enum CloudFlareResponseDetector {
	private static let challengeMarkers = [
		"cf-browser-verification",
		"cf_chl_opt",
		"Just a moment...",
		"Checking your browser before accessing",
		"challenges.cloudflare.com/turnstile",
	]

	public static func isCloudFlareChallenge(statusCode: Int, headers: [String: String], data: Data) -> Bool {
		guard statusCode == 403 || statusCode == 503 else { return false }
		let server = headers.first(where: { $0.key.caseInsensitiveCompare("Server") == .orderedSame })?.value.lowercased() ?? ""
		let hasCfMitigated = headers.contains(where: {
			$0.key.caseInsensitiveCompare("cf-mitigated") == .orderedSame && $0.value.lowercased().contains("challenge")
		})
		if hasCfMitigated { return true }
		guard server.contains("cloudflare") else { return false }
		let body = String(data: data.prefix(16_384), encoding: .utf8) ?? ""
		return challengeMarkers.contains(where: { body.localizedCaseInsensitiveContains($0) })
	}
}

public struct RetryPolicy: Sendable {
	public let maxAttempts: Int
	public let baseDelaySeconds: TimeInterval

	public init(maxAttempts: Int = 3, baseDelaySeconds: TimeInterval = 0.5) {
		self.maxAttempts = max(1, maxAttempts)
		self.baseDelaySeconds = baseDelaySeconds
	}

	public func delayForAttempt(_ attempt: Int) -> TimeInterval {
		baseDelaySeconds * pow(2.0, Double(max(0, attempt - 1)))
	}

	public func shouldRetry(statusCode: Int, method: HTTPMethod) -> Bool {
		guard method == .get || method == .head else { return false }
		return statusCode == 408 || (500...599).contains(statusCode)
	}
}

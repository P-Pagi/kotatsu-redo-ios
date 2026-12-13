import XCTest
@testable import KotatsuCore
@testable import KotatsuNetwork

final class KotatsuNetworkTests: XCTestCase {
	func testRequestBuilderAppendsQueryItemsAndHeaders() throws {
		let url = URL(string: "https://example.com/search")!
		let descriptor = HTTPRequestDescriptor(
			url: url,
			method: .get,
			queryItems: [URLQueryItem(name: "q", value: "berserk"), URLQueryItem(name: "page", value: "1")],
			headers: ["X-Custom": "value"]
		)
		let request = try descriptor.buildURLRequest()
		XCTAssertEqual(request.httpMethod, "GET")
		XCTAssertEqual(request.value(forHTTPHeaderField: "X-Custom"), "value")
		XCTAssertTrue(request.url?.absoluteString.contains("q=berserk") == true)
		XCTAssertTrue(request.url?.absoluteString.contains("page=1") == true)
	}

	func testCommonHeadersInterceptorAppliesDefaultsAndReferer() {
		let interceptor = CommonHeadersInterceptor()
		var request = URLRequest(url: URL(string: "https://manga.example.org/chapter/1")!)
		interceptor.apply(to: &request, sourceName: nil)

		XCTAssertNotNil(request.value(forHTTPHeaderField: "User-Agent"))
		XCTAssertNotNil(request.value(forHTTPHeaderField: "Accept-Language"))
		XCTAssertEqual(request.value(forHTTPHeaderField: "Referer"), "https://manga.example.org/")
	}

	func testRateLimitHandlerParsesNumericRetryAfter() {
		let seconds = RateLimitHandler.parseRetryAfterSeconds(from: ["retry-after": "45"])
		XCTAssertEqual(seconds, 45)
	}

	func testCloudFlareDetectorIdentifiesChallenge() {
		let html = "<html><title>Just a moment...</title><body>cf-browser-verification</body></html>"
		let detected = CloudFlareResponseDetector.isCloudFlareChallenge(
			statusCode: 403,
			headers: ["Server": "cloudflare"],
			data: Data(html.utf8)
		)
		XCTAssertTrue(detected)

		let normal403 = CloudFlareResponseDetector.isCloudFlareChallenge(
			statusCode: 403,
			headers: ["Server": "nginx"],
			data: Data("Forbidden".utf8)
		)
		XCTAssertFalse(normal403)
	}

	func testRetryPolicyExponentialBackoff() {
		let policy = RetryPolicy(maxAttempts: 3, baseDelaySeconds: 0.5)
		XCTAssertEqual(policy.delayForAttempt(1), 0.5)
		XCTAssertEqual(policy.delayForAttempt(2), 1.0)
		XCTAssertTrue(policy.shouldRetry(statusCode: 503, method: .get))
		XCTAssertFalse(policy.shouldRetry(statusCode: 503, method: .post))
	}
}

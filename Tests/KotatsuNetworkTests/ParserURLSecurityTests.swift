import XCTest
@testable import KotatsuNetwork

private struct MockDNSResolver: DNSResolving {
	let records: [String: [ResolvedIPAddress]]

	func resolveAddresses(for hostname: String) async throws -> [ResolvedIPAddress] {
		guard let found = records[hostname.lowercased()], !found.isEmpty else {
			throw URLSecurityError.dnsResolutionFailed
		}
		return found
	}
}

final class ParserURLSecurityTests: XCTestCase {
	func testIPv4Classification() async throws {
		let validator = ParserURLSecurityValidator(dnsResolver: MockDNSResolver(records: [:]))

		// Public IPv4 allowed
		try await validator.validateURL(URL(string: "https://1.1.1.1/manga")!)
		try await validator.validateURL(URL(string: "https://93.184.216.34/page")!)

		// Blocked IPv4 ranges
		let blocked = [
			"http://127.0.0.1/admin",
			"http://10.0.0.1/internal",
			"http://172.16.0.1/api",
			"http://172.31.255.254/api",
			"http://192.168.1.1/router",
			"http://169.254.169.254/latest/meta-data",
			"http://0.0.0.0/",
			"http://255.255.255.255/",
			"http://224.0.0.1/",
			"http://100.64.0.1/",
			"http://2130706433/",
			"http://0x7f000001/",
			"http://0177.0.0.1/",
		]
		for raw in blocked {
			do {
				try await validator.validateURL(URL(string: raw)!)
				XCTFail("Expected rejection for \(raw)")
			} catch is URLSecurityError {
				// Expected
			}
		}
	}

	func testIPv6ClassificationIncludingMappedIPv4() async throws {
		let validator = ParserURLSecurityValidator(dnsResolver: MockDNSResolver(records: [:]))

		// Public IPv6 allowed
		try await validator.validateURL(URL(string: "https://[2606:4700:4700::1111]/")!)
		try await validator.validateURL(URL(string: "https://[::ffff:1.1.1.1]/")!)

		// Blocked IPv6 ranges
		let blocked = [
			"http://[::1]/",
			"http://[::]/",
			"http://[fe80::1]/",
			"http://[fc00::1]/",
			"http://[fd12:3456::1]/",
			"http://[ff02::1]/",
			"http://[::ffff:127.0.0.1]/",
			"http://[::ffff:192.168.1.10]/",
		]
		for raw in blocked {
			do {
				try await validator.validateURL(URL(string: raw)!)
				XCTFail("Expected rejection for \(raw)")
			} catch is URLSecurityError {
				// Expected
			}
		}
	}

	func testHostnamesDNSResolutionAndCredentials() async throws {
		let dns = MockDNSResolver(records: [
			"public.mangadex.org": [ResolvedIPAddress(parsing: "93.184.216.34")!],
			"rebind-v4.example": [ResolvedIPAddress(parsing: "10.0.0.5")!],
			"rebind-v6.example": [ResolvedIPAddress(parsing: "fc00::42")!],
			"mixed.example": [
				ResolvedIPAddress(parsing: "93.184.216.34")!,
				ResolvedIPAddress(parsing: "192.168.0.10")!,
			],
			"xn--bcher-kva.example": [ResolvedIPAddress(parsing: "93.184.216.34")!],
		])
		let validator = ParserURLSecurityValidator(dnsResolver: dns)

		// Public hostname & IDN allowed
		try await validator.validateURL(URL(string: "https://public.mangadex.org/title/1")!)
		try await validator.validateURL(URL(string: "https://xn--bcher-kva.example/book")!)

		// Blocked hostnames, schemes, credentials, and DNS-resolved private/mixed IPs
		let rejected = [
			"ftp://public.mangadex.org/file",
			"file:///etc/passwd",
			"https://user:pass@public.mangadex.org/",
			"http://localhost/admin",
			"http://localhost./admin",
			"http://printer.local/",
			"https://rebind-v4.example/",
			"https://rebind-v6.example/",
			"https://mixed.example/",
			"https://unresolved.example/",
		]
		for raw in rejected {
			do {
				try await validator.validateURL(URL(string: raw)!)
				XCTFail("Expected rejection for \(raw)")
			} catch is URLSecurityError {
				// Expected
			}
		}
	}

	func testRedirectValidationAndCrossOriginCredentialStripping() async throws {
		let dns = MockDNSResolver(records: [
			"origin.example": [ResolvedIPAddress(parsing: "93.184.216.34")!],
			"cdn.example": [ResolvedIPAddress(parsing: "93.184.216.35")!],
			"evil-internal.example": [ResolvedIPAddress(parsing: "169.254.169.254")!],
		])
		let validator = ParserURLSecurityValidator(dnsResolver: dns)

		let origin = URL(string: "https://origin.example/start")!
		let safeNext = URL(string: "https://cdn.example/next")!
		try await validator.validateRedirect(
			from: origin,
			to: safeNext,
			redirectCount: 1,
			visitedURLs: [origin.absoluteString]
		)

		// Cross-origin redirect must strip Authorization and Cookie
		var req = URLRequest(url: safeNext)
		req.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
		req.setValue("session=xyz", forHTTPHeaderField: "Cookie")
		let sanitized = TaskRedirectSecurityDelegate.stripCrossOriginCredentials(
			from: req,
			previousURL: origin,
			nextURL: safeNext
		)
		XCTAssertNil(sanitized.value(forHTTPHeaderField: "Authorization"))
		XCTAssertNil(sanitized.value(forHTTPHeaderField: "Cookie"))

		// Blocked redirects: localhost, private IP, link-local DNS, HTTPS->HTTP downgrade, loop, tooManyRedirects
		let badTargets = [
			URL(string: "https://localhost/admin")!,
			URL(string: "https://192.168.1.1/")!,
			URL(string: "https://evil-internal.example/meta")!,
			URL(string: "http://cdn.example/downgrade")!,
			origin, // loop
		]
		for target in badTargets {
			do {
				try await validator.validateRedirect(
					from: origin,
					to: target,
					redirectCount: 1,
					visitedURLs: [origin.absoluteString]
				)
				XCTFail("Expected redirect rejection for \(target.absoluteString)")
			} catch is URLSecurityError {
				// Expected
			}
		}

		do {
			try await validator.validateRedirect(
				from: origin,
				to: safeNext,
				redirectCount: 11,
				maxRedirects: 10,
				visitedURLs: [origin.absoluteString]
			)
			XCTFail("Expected tooManyRedirects")
		} catch let error as URLSecurityError {
			XCTAssertEqual(error, .tooManyRedirects)
		}
	}
}

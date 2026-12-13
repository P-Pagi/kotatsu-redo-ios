import CryptoKit
import XCTest
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuNetwork
@testable import KotatsuParsers

private struct MockPublicDNSResolver: DNSResolving {
	func resolveAddresses(for hostname: String) async throws -> [ResolvedIPAddress] {
		let data = Data([93, 184, 216, 34]) // 93.184.216.34 (example.com public IP)
		return [.ipv4(data)]
	}
}

final class KotatsuParsersTests: XCTestCase {
	private func makeTestSecurityValidator() -> ParserURLSecurityValidator {
		ParserURLSecurityValidator(dnsResolver: MockPublicDNSResolver())
	}
	private let sampleScript = """
	function getList(domain, offset, order, query) {
		return Kotatsu.request("https://" + domain + "/search?q=" + encodeURIComponent(query), "getListParse");
	}

	function getListParse(response, domain) {
		var doc = Html.parse(response.body, response.url);
		return doc.select(".manga-card").map(function(el) {
			var link = el.selectFirst("a");
			var img = el.selectFirst("img");
			return {
				title: link ? link.text() : "",
				url: link ? link.attr("href") : "",
				publicUrl: link ? link.absUrl("href") : "",
				coverUrl: img ? img.absUrl("src") : ""
			};
		});
	}

	function getDetails(domain, manga) {
		return Kotatsu.request("https://" + domain + manga.url, "getDetailsParse");
	}

	function getDetailsParse(response) {
		var data = JSON.parse(response.body);
		return {
			title: data.title,
			url: data.url,
			description: data.description,
			state: data.state,
			author: data.author,
			chapters: data.chapters
		};
	}

	function getPages(domain, chapter) {
		return Kotatsu.request("https://" + domain + chapter.url, "getPagesParse");
	}

	function getPagesParse(response) {
		var doc = Html.parse(response.body, response.url);
		return doc.select(".page-img").map(function(el) {
			return { url: el.absUrl("data-src") };
		});
	}

	function getPageUrl(domain, page) {
		return page.url;
	}
	"""

	func testHTMLDocumentCSSSelectorsAndURLResolution() throws {
		let html = """
		<html><body>
			<div class="manga-card">
				<a href="/manga/101">Sample Title</a>
				<img src="/covers/101.jpg" />
			</div>
		</body></html>
		"""
		let doc = try HTMLDocument.parse(html: html, baseURL: "https://reader.example.org")
		let cards = try doc.select(".manga-card")
		XCTAssertEqual(cards.count, 1)

		let link = try cards[0].selectFirst("a")
		XCTAssertEqual(link?.text(), "Sample Title")
		XCTAssertEqual(link?.attr("href"), "/manga/101")
		XCTAssertEqual(link?.absUrl("href"), "https://reader.example.org/manga/101")
		XCTAssertEqual(URLResolver.resolve("../img.png", against: "https://reader.example.org/ch/1/"), "https://reader.example.org/ch/img.png")
	}

	func testManifestECDSASignatureAndSHA256Verification() throws {
		let privateKey = P256.Signing.PrivateKey()
		let publicKeyBase64 = privateKey.publicKey.derRepresentation.base64EncodedString()

		let scriptData = Data(sampleScript.utf8)
		let digest = SHA256.hash(data: scriptData).map { String(format: "%02x", $0) }.joined()

		let entry = ParserManifestEntry(
			id: "example",
			name: "EXAMPLE",
			title: "Example Source",
			version: 1,
			domains: ["example.org"],
			scriptPath: "example.js",
			sha256: digest
		)
		let manifest = ParserManifest(bundleVersion: 1, parsers: [entry])
		let payloadData = try JSONEncoder().encode(manifest)
		let signature = try privateKey.signature(for: payloadData)

		let envelope = SignedParserEnvelope(
			payload: payloadData.base64EncodedString(),
			signature: signature.derRepresentation.base64EncodedString()
		)
		let envelopeData = try JSONEncoder().encode(envelope)

		let verified = try ParserManifestVerifier.verifyAndDecode(
			envelopeData: envelopeData,
			publicKeyDERBase64: publicKeyBase64
		)
		XCTAssertEqual(verified.bundleVersion, 1)
		XCTAssertEqual(verified.parsers.first?.name, "EXAMPLE")
		XCTAssertTrue(ParserManifestVerifier.verifyScriptSHA256(scriptData: scriptData, expectedHex: digest))
		XCTAssertFalse(ParserManifestVerifier.verifyScriptSHA256(scriptData: Data("tampered".utf8), expectedHex: digest))

		// Tampered envelope must fail signature verification
		let tamperedEnvelope = SignedParserEnvelope(
			payload: Data("{\"format\":1}".utf8).base64EncodedString(),
			signature: signature.derRepresentation.base64EncodedString()
		)
		let tamperedData = try JSONEncoder().encode(tamperedEnvelope)
		XCTAssertThrowsError(
			try ParserManifestVerifier.verifyAndDecode(envelopeData: tamperedData, publicKeyDERBase64: publicKeyBase64)
		)
	}

	func testJavaScriptParserSearchDetailsChaptersAndPagesWithStubHTTP() async throws {
		let stubHTTP = StubHTTPClient()
		let searchHTML = """
		<div class="manga-card">
			<a href="/series/alpha">Alpha Series</a>
			<img src="/img/alpha.jpg" />
		</div>
		"""
		let detailsJSON = """
		{
			"title": "Alpha Series",
			"url": "/series/alpha",
			"description": "Synopsis",
			"state": "ONGOING",
			"author": "Author Name",
			"chapters": [
				{ "title": "Ch 1", "number": 1, "url": "/series/alpha/1" }
			]
		}
		"""
		let pagesHTML = """
		<img class="page-img" data-src="/cdn/1.webp" />
		<img class="page-img" data-src="/cdn/2.webp" />
		"""

		await stubHTTP.enqueue { req in
			HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(searchHTML.utf8))
		}
		await stubHTTP.enqueue { req in
			HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(detailsJSON.utf8))
		}
		await stubHTTP.enqueue { req in
			HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data(pagesHTML.utf8))
		}

		let context = MangaLoaderContextImpl(httpClient: stubHTTP, securityValidator: makeTestSecurityValidator())
		let entry = ParserManifestEntry(
			id: "fixture",
			name: "FIXTURE",
			title: "Fixture Source",
			version: 1,
			domains: ["fixture.example"],
			scriptPath: "fixture.js",
			sha256: ""
		)
		let parser = try JavaScriptMangaParser(manifestEntry: entry, script: sampleScript, loaderContext: context)

		let registry = ParserRegistryActor()
		await registry.register(parser)

		let db = try MangaDatabase(storageMode: .inMemory(name: "test-repo-\(UUID().uuidString)"))
		let commDB = try CommunityDatabase(storageMode: .inMemory(name: "test-comm-\(UUID().uuidString)"))
		let statsStore = GRDBCommunityStatsStore(database: commDB)
		let sourcesStore = GRDBSourcesStore(database: db)

		let sourcesRepo = MangaSourcesRepository(
			sourcesStore: sourcesStore,
			communityStatsStore: statsStore,
			parserRegistry: registry,
			settings: AppSettings(userDefaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!)
		)
		try await sourcesRepo.syncRegisteredSources()
		try await sourcesRepo.setEnabled("FIXTURE", enabled: true)
		let enabled = try await sourcesRepo.getEnabledSources()
		XCTAssertEqual(enabled.map(\.source.name), ["FIXTURE"])

		let factory = MangaRepositoryFactory(
			parserRegistry: registry,
			httpClient: stubHTTP,
			probeRecorder: SourceProbeRecorder(store: statsStore)
		)
		let repo = try await factory.resolveRepository(for: parser.source)

		let list = try await repo.getList(offset: 0, order: .popularity, filter: MangaListFilter(query: "alpha"))
		XCTAssertEqual(list.count, 1)
		XCTAssertEqual(list.first?.title, "Alpha Series")

		let details = try await repo.getDetails(manga: list[0])
		XCTAssertEqual(details.chapters?.count, 1)
		XCTAssertEqual(details.authors, ["Author Name"])

		let pages = try await repo.getPages(chapter: details.chapters![0])
		XCTAssertEqual(pages.count, 2)
		XCTAssertEqual(pages[0].url, "https://fixture.example/cdn/1.webp")
	}

	func testBlockedSchemeInvalidResponseAndTimeout() async throws {
		let stubHTTP = StubHTTPClient { req in
			try await Task.sleep(nanoseconds: 2_000_000_000)
			return HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data())
		}
		let context = MangaLoaderContextImpl(httpClient: stubHTTP, securityValidator: makeTestSecurityValidator())

		// Non-HTTP(S) scheme must be blocked
		do {
			_ = try await context.httpGet(url: URL(string: "file:///etc/passwd")!, sourceName: "SEC")
			XCTFail("Expected file:// scheme to be blocked")
		} catch let error as URLSecurityError {
			XCTAssertEqual(error, .unsupportedScheme)
		} catch let error as AppError {
			if case .parser = error { } else { XCTFail("Unexpected error: \(error)") }
		}

		// Timeout test
		let slowScript = """
		function getList(domain) {
			return Kotatsu.request("https://" + domain + "/slow", "getListParse");
		}
		function getListParse() { return []; }
		"""
		let entry = ParserManifestEntry(
			id: "slow",
			name: "SLOW",
			title: "Slow",
			version: 1,
			domains: ["slow.example"],
			scriptPath: "slow.js",
			sha256: ""
		)
		let slowParser = try JavaScriptMangaParser(
			manifestEntry: entry,
			script: slowScript,
			loaderContext: context,
			executionTimeoutSeconds: 0.1
		)
		do {
			_ = try await slowParser.getList(offset: 0, order: nil, filter: nil)
			XCTFail("Expected timeout error")
		} catch let error as AppError {
			if case .parser(_, let msg) = error {
				XCTAssertTrue(msg.contains("timed out"))
			} else {
				XCTFail("Expected parser timeout error, got \(error)")
			}
		}

		// Invalid response shape test
		let badScript = """
		function getList() { return "not-an-array"; }
		"""
		let badParser = try JavaScriptMangaParser(manifestEntry: entry, script: badScript, loaderContext: context)
		do {
			_ = try await badParser.getList(offset: 0, order: nil, filter: nil)
			XCTFail("Expected invalid response error")
		} catch let error as AppError {
			if case .parser = error { } else { XCTFail("Unexpected error: \(error)") }
		}
	}

	func testMirrorSwitcherAndCircuitBreaker() async {
		let stubHTTP = StubHTTPClient { req in
			if req.url.host == "dead.example" {
				throw AppError.network(underlying: "Unreachable", statusCode: 503)
			}
			return HTTPResponse(statusCode: 200, finalURL: req.url, headers: [:], data: Data())
		}
		let switcher = MirrorSwitcher(securityValidator: makeTestSecurityValidator())
		let source = AnyMangaSource(name: "MIRROR_TEST")
		let switched = await switcher.trySwitchMirror(
			for: source,
			domains: ["dead.example", "alive.example"],
			httpClient: stubHTTP
		)
		XCTAssertEqual(switched, "alive.example")

		let stats = SourceStatsRecord(
			source: "MIRROR_TEST",
			okCount: 10,
			failCount: 5,
			lastFailAt: Int64(Date().timeIntervalSince1970 * 1000),
			consecutiveFailures: 5
		)
		XCTAssertTrue(SourceRank.isCircuitOpen(stats: stats))
	}
}

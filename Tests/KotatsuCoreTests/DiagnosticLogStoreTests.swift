import XCTest
@testable import KotatsuCore

final class DiagnosticLogStoreTests: XCTestCase {
	func testAppendReadClearAndSanitization() throws {
		let tempURL = FileManager.default.temporaryDirectory
			.appendingPathComponent("kotatsu-diag-test-\(UUID().uuidString).log")
		defer { try? FileManager.default.removeItem(at: tempURL) }

		let store = DiagnosticLogStore(logFileURL: tempURL, maxBytes: 8192)
		store.append(
			level: "INFO",
			subsystem: "network",
			category: "HTTPClient",
			message: "GET https://api.shinigami.io/v1/manga/list status=200 Authorization: Bearer secretToken123 Cookie: session=abc password=myPass123"
		)

		let logs = store.readAll()
		XCTAssertTrue(logs.contains("[INFO] [network/HTTPClient]"))
		XCTAssertTrue(logs.contains("status=200"))
		XCTAssertFalse(logs.contains("secretToken123"))
		XCTAssertFalse(logs.contains("session=abc"))
		XCTAssertFalse(logs.contains("myPass123"))
		XCTAssertTrue(logs.contains("[REDACTED]"))

		store.clear()
		XCTAssertEqual(store.readAll(), "")
	}

	func testLogRotationCapsFileSize() throws {
		let tempURL = FileManager.default.temporaryDirectory
			.appendingPathComponent("kotatsu-diag-rotate-\(UUID().uuidString).log")
		defer { try? FileManager.default.removeItem(at: tempURL) }

		let store = DiagnosticLogStore(logFileURL: tempURL, maxBytes: 4096)
		let payload = String(repeating: "A", count: 512)
		for idx in 0..<20 {
			store.append(level: "INFO", subsystem: "core", category: "Test", message: "entry-\(idx) \(payload)")
		}

		let data = try Data(contentsOf: store.exportFileURL())
		XCTAssertLessThanOrEqual(data.count, 4096)
		XCTAssertTrue(store.readAll().contains("entry-19"))
	}
}

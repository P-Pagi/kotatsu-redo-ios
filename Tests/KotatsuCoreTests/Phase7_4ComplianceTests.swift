import Foundation
import XCTest

final class Phase7_4ComplianceTests: XCTestCase {
    private var repoRootURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // KotatsuCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
    }

    func testKotatsuAppPrivacyManifestIsValidPlistWithExpectedKeys() throws {
        let url = repoRootURL.appendingPathComponent("KotatsuApp/PrivacyInfo.xcprivacy")
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let dict = plist as? [String: Any] else {
            XCTFail("KotatsuApp/PrivacyInfo.xcprivacy must be a dictionary plist")
            return
        }

        XCTAssertEqual(dict["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual((dict["NSPrivacyTrackingDomains"] as? [String])?.isEmpty, true)
        XCTAssertEqual((dict["NSPrivacyCollectedDataTypes"] as? [[String: Any]])?.isEmpty, true)

        let apiTypes = try XCTUnwrap(dict["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let categories = Set(apiTypes.compactMap { $0["NSPrivacyAccessedAPIType"] as? String })
        XCTAssertTrue(categories.contains("NSPrivacyAccessedAPICategoryUserDefaults"))
        XCTAssertTrue(categories.contains("NSPrivacyAccessedAPICategoryFileTimestamp"))

        let userDefaultsEntry = apiTypes.first {
            ($0["NSPrivacyAccessedAPIType"] as? String) == "NSPrivacyAccessedAPICategoryUserDefaults"
        }
        let reasons = Set(userDefaultsEntry?["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? [])
        XCTAssertTrue(reasons.contains("CA92.1"))
        XCTAssertTrue(reasons.contains("1C8F.1"))
    }

    func testKotatsuWidgetsPrivacyManifestIsValidPlistWithAppGroupUserDefaults() throws {
        let url = repoRootURL.appendingPathComponent("KotatsuWidgets/PrivacyInfo.xcprivacy")
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let dict = plist as? [String: Any] else {
            XCTFail("KotatsuWidgets/PrivacyInfo.xcprivacy must be a dictionary plist")
            return
        }

        XCTAssertEqual(dict["NSPrivacyTracking"] as? Bool, false)
        let apiTypes = try XCTUnwrap(dict["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let userDefaultsEntry = apiTypes.first {
            ($0["NSPrivacyAccessedAPIType"] as? String) == "NSPrivacyAccessedAPICategoryUserDefaults"
        }
        let reasons = userDefaultsEntry?["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? []
        XCTAssertEqual(reasons, ["1C8F.1"])
    }

    func testThirdPartyNoticesListsDeclaredSPMDependenciesAndUpstreamAttribution() throws {
        let url = repoRootURL.appendingPathComponent("THIRD_PARTY_NOTICES.md")
        let contents = try String(contentsOf: url, encoding: .utf8)

        XCTAssertTrue(contents.contains("GRDB.swift"))
        XCTAssertTrue(contents.contains("SwiftSoup"))
        XCTAssertTrue(contents.contains("ZIPFoundation"))
        XCTAssertTrue(contents.contains("Kotatsu-Redo"))
        XCTAssertTrue(contents.contains("GPL-3.0"))
    }
}

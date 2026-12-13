import Foundation
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork
import KotatsuStorage

public enum ScrobblerService: Int, Codable, Sendable, CaseIterable {
	case shikimori = 1
	case anilist = 2
	case mal = 3
	case kitsu = 4
	case comick = 5
	case mangabaka = 6
	case hardcover = 7
}

public protocol BackupServiceProtocol: Sendable {
	func supportedSectionCount() -> Int
}

public struct BackupServiceStub: BackupServiceProtocol {
	public init() {}

	public func supportedSectionCount() -> Int {
		17
	}
}

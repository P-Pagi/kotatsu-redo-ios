import Foundation
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork
import KotatsuStorage
import KotatsuParsers

public enum ReaderMode: Int, Codable, Sendable, CaseIterable {
	case standard = 0
	case reversed = 1
	case webtoon = 2
	case vertical = 3
}

public protocol ReaderEngineDescriptor: Sendable {
	var supportedModes: [ReaderMode] { get }
}

public struct DefaultReaderEngineDescriptor: ReaderEngineDescriptor {
	public let supportedModes: [ReaderMode] = ReaderMode.allCases

	public init() {}
}

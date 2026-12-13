import Foundation
import os

public enum LogSubsystem: String, Sendable {
	case core
	case database
	case network
	case storage
	case parsers
	case reader
	case integrations
	case ui
}

public struct AppLogger: Sendable {
	private static let bundleId = "io.github.kotatsuredo.kotatsu"
	private let logger: Logger

	public init(subsystem: LogSubsystem, category: String) {
		self.logger = Logger(subsystem: "\(Self.bundleId).\(subsystem.rawValue)", category: category)
	}

	public func debug(_ message: String) {
		logger.debug("\(message, privacy: .public)")
	}

	public func info(_ message: String) {
		logger.info("\(message, privacy: .public)")
	}

	public func warning(_ message: String) {
		logger.warning("\(message, privacy: .public)")
	}

	public func error(_ message: String, error: Error? = nil) {
		if let error {
			logger.error("\(message, privacy: .public): \(error.localizedDescription, privacy: .public)")
		} else {
			logger.error("\(message, privacy: .public)")
		}
	}
}

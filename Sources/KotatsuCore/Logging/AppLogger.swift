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
	private let subsystemName: String
	private let categoryName: String

	public init(subsystem: LogSubsystem, category: String) {
		self.subsystemName = subsystem.rawValue
		self.categoryName = category
		self.logger = Logger(subsystem: "\(Self.bundleId).\(subsystem.rawValue)", category: category)
	}

	public func debug(_ message: String) {
		logger.debug("\(message, privacy: .public)")
		DiagnosticLogStore.shared.append(level: "DEBUG", subsystem: subsystemName, category: categoryName, message: message)
	}

	public func info(_ message: String) {
		logger.info("\(message, privacy: .public)")
		DiagnosticLogStore.shared.append(level: "INFO", subsystem: subsystemName, category: categoryName, message: message)
	}

	public func warning(_ message: String) {
		logger.warning("\(message, privacy: .public)")
		DiagnosticLogStore.shared.append(level: "WARN", subsystem: subsystemName, category: categoryName, message: message)
	}

	public func error(_ message: String, error: Error? = nil) {
		if let error {
			let full = "\(message): \(error.localizedDescription)"
			logger.error("\(full, privacy: .public)")
			DiagnosticLogStore.shared.append(level: "ERROR", subsystem: subsystemName, category: categoryName, message: full)
		} else {
			logger.error("\(message, privacy: .public)")
			DiagnosticLogStore.shared.append(level: "ERROR", subsystem: subsystemName, category: categoryName, message: message)
		}
	}
}

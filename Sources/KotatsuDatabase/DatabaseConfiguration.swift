import Foundation
import GRDB
import KotatsuCore

public enum DatabaseStorageMode: Sendable {
	case file(URL)
	case inMemory(name: String)
}

public struct DatabaseConfigurationFactory: Sendable {
	public static func makeGRDBConfiguration(isReadOnly: Bool = false) -> Configuration {
		var config = Configuration()
		config.readonly = isReadOnly
		config.foreignKeysEnabled = true
		config.prepareDatabase { db in
			try db.execute(sql: "PRAGMA foreign_keys = ON")
			if !isReadOnly && !db.configuration.readonly {
				// WAL improves concurrent read/write performance for UI observation + background writes
				try? db.execute(sql: "PRAGMA journal_mode = WAL")
			}
		}
		return config
	}
}

public enum KotatsuDatabaseError: Error, LocalizedError, Sendable {
	case initializationFailed(database: String, underlying: String)
	case migrationFailed(database: String, underlying: String)
	case transactionFailed(operation: String, underlying: String)
	case recordNotFound(table: String, key: String)

	public var errorDescription: String? {
		switch self {
		case .initializationFailed(let db, let underlying):
			return "Failed to initialize \(db): \(underlying)"
		case .migrationFailed(let db, let underlying):
			return "Failed to migrate \(db): \(underlying)"
		case .transactionFailed(let op, let underlying):
			return "Database transaction '\(op)' failed: \(underlying)"
		case .recordNotFound(let table, let key):
			return "Record not found in \(table) for key \(key)"
		}
	}
}

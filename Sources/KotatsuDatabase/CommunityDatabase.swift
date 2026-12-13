import Foundation
import GRDB

public final class CommunityDatabase: Sendable {
	public static let schemaVersion = 3
	public let dbWriter: any DatabaseWriter

	public init(storageMode: DatabaseStorageMode) throws {
		let config = DatabaseConfigurationFactory.makeGRDBConfiguration()
		do {
			switch storageMode {
			case .file(let url):
				try FileManager.default.createDirectory(
					at: url.deletingLastPathComponent(),
					withIntermediateDirectories: true
				)
				self.dbWriter = try DatabasePool(path: url.path, configuration: config)
			case .inMemory(let name):
				self.dbWriter = try DatabaseQueue(named: name, configuration: config)
			}
			try Self.migrator.migrate(dbWriter)
		} catch {
			throw KotatsuDatabaseError.initializationFailed(
				database: "community.sqlite",
				underlying: error.localizedDescription
			)
		}
	}

	public func read<T>(_ block: (Database) throws -> T) throws -> T {
		do {
			return try dbWriter.read(block)
		} catch {
			throw KotatsuDatabaseError.transactionFailed(operation: "community_read", underlying: error.localizedDescription)
		}
	}

	public func write<T>(_ block: (Database) throws -> T) throws -> T {
		do {
			return try dbWriter.write(block)
		} catch {
			throw KotatsuDatabaseError.transactionFailed(operation: "community_write", underlying: error.localizedDescription)
		}
	}

	public static var migrator: DatabaseMigrator {
		var migrator = DatabaseMigrator()

		migrator.registerMigration("v1_community_v3_baseline") { db in
			try db.create(table: "source_stats") { t in
				t.column("source", .text).primaryKey()
				t.column("ok_count", .integer).notNull().defaults(to: 0)
				t.column("fail_count", .integer).notNull().defaults(to: 0)
				t.column("empty_count", .integer).notNull().defaults(to: 0)
				t.column("cf_count", .integer).notNull().defaults(to: 0)
				t.column("latency_ema_ms", .integer).notNull().defaults(to: 0)
				t.column("last_ok_at", .integer).notNull().defaults(to: 0)
				t.column("last_fail_at", .integer).notNull().defaults(to: 0)
				t.column("consecutive_failures", .integer).notNull().defaults(to: 0)
				t.column("uploaded_ok", .integer).notNull().defaults(to: 0)
				t.column("uploaded_fail", .integer).notNull().defaults(to: 0)
				t.column("uploaded_empty", .integer).notNull().defaults(to: 0)
				t.column("uploaded_cf", .integer).notNull().defaults(to: 0)
			}

			try db.create(table: "source_score") { t in
				t.column("source", .text).primaryKey()
				t.column("stability", .double).notNull()
				t.column("popularity", .double).notNull()
				t.column("composite", .double).notNull()
				t.column("samples", .integer).notNull()
				t.column("updated_at", .integer).notNull()
			}

			try db.create(table: "work_ref") { t in
				t.column("source", .text).notNull()
				t.column("source_key", .text).notNull()
				t.column("work_id", .text).notNull()
				t.column("resolved_at", .integer).notNull()
				t.primaryKey(["source", "source_key"])
			}

			try db.create(table: "user_rating") { t in
				t.column("work_id", .text).primaryKey()
				t.column("value", .integer).notNull()
				t.column("updated_at", .integer).notNull()
			}
		}

		return migrator
	}
}

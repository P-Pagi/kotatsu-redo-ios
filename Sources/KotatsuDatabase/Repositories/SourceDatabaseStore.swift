import Foundation
import GRDB
import KotatsuCore

public protocol SourcesStoreProtocol: Sendable {
	func fetchAll() async throws -> [MangaSourceRecord]
	func observeAll() -> AsyncThrowingStream<[MangaSourceRecord], Error>
	func upsert(_ records: [MangaSourceRecord]) async throws
	func setEnabled(source: String, enabled: Bool) async throws
	func setPinned(source: String, pinned: Bool) async throws
	func setSortKey(source: String, sortKey: Int) async throws
	func setCfState(source: String, cfState: Int) async throws
	func recordUsage(source: String, usedAt: Int64) async throws
}

public protocol CommunityStatsStoreProtocol: Sendable {
	func getStats(source: String) async throws -> SourceStatsRecord?
	func getAllStats() async throws -> [SourceStatsRecord]
	func getAllScores() async throws -> [SourceScoreRecord]
	func recordOutcome(source: String, outcome: ProbeOutcomeKind, latencyMs: Int, timestampMs: Int64) async throws
}

public enum ProbeOutcomeKind: Sendable {
	case ok
	case fail
	case empty
	case cloudFlare
}

public actor GRDBSourcesStore: SourcesStoreProtocol {
	private let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func fetchAll() throws -> [MangaSourceRecord] {
		try database.read { db in
			try MangaSourceRecord
				.order(Column("pinned").desc, Column("sort_key").asc)
				.fetchAll(db)
		}
	}

	public nonisolated func observeAll() -> AsyncThrowingStream<[MangaSourceRecord], Error> {
		let observation = ValueObservation.tracking { db in
			try MangaSourceRecord
				.order(Column("pinned").desc, Column("sort_key").asc)
				.fetchAll(db)
		}
		return AsyncThrowingStream { continuation in
			let cancellable = observation.start(
				in: database.dbWriter,
				onError: { continuation.finish(throwing: $0) },
				onChange: { continuation.yield($0) }
			)
			continuation.onTermination = { _ in cancellable.cancel() }
		}
	}

	public func upsert(_ records: [MangaSourceRecord]) throws {
		try database.write { db in
			for record in records {
				try record.save(db)
			}
		}
	}

	public func setEnabled(source: String, enabled: Bool) throws {
		try database.write { db in
			try db.execute(
				sql: "UPDATE sources SET enabled = ? WHERE source = ?",
				arguments: [enabled, source]
			)
		}
	}

	public func setPinned(source: String, pinned: Bool) throws {
		try database.write { db in
			try db.execute(
				sql: "UPDATE sources SET pinned = ? WHERE source = ?",
				arguments: [pinned, source]
			)
		}
	}

	public func setSortKey(source: String, sortKey: Int) throws {
		try database.write { db in
			try db.execute(
				sql: "UPDATE sources SET sort_key = ? WHERE source = ?",
				arguments: [sortKey, source]
			)
		}
	}

	public func setCfState(source: String, cfState: Int) throws {
		try database.write { db in
			try db.execute(
				sql: "UPDATE sources SET cf_state = ? WHERE source = ?",
				arguments: [cfState, source]
			)
		}
	}

	public func recordUsage(source: String, usedAt: Int64) throws {
		try database.write { db in
			try db.execute(
				sql: "UPDATE sources SET used_at = ? WHERE source = ?",
				arguments: [usedAt, source]
			)
		}
	}
}

public actor GRDBCommunityStatsStore: CommunityStatsStoreProtocol {
	private let database: CommunityDatabase

	public init(database: CommunityDatabase) {
		self.database = database
	}

	public func getStats(source: String) throws -> SourceStatsRecord? {
		try database.read { db in
			try SourceStatsRecord.fetchOne(db, key: source)
		}
	}

	public func getAllStats() throws -> [SourceStatsRecord] {
		try database.read { db in
			try SourceStatsRecord.fetchAll(db)
		}
	}

	public func getAllScores() throws -> [SourceScoreRecord] {
		try database.read { db in
			try SourceScoreRecord.fetchAll(db)
		}
	}

	public func recordOutcome(source: String, outcome: ProbeOutcomeKind, latencyMs: Int, timestampMs: Int64) throws {
		try database.write { db in
			var current = try SourceStatsRecord.fetchOne(db, key: source) ?? SourceStatsRecord(source: source)
			let clampedLatency = max(0, latencyMs)
			if current.latencyEmaMs == 0 {
				current.latencyEmaMs = clampedLatency
			} else {
				current.latencyEmaMs = Int(Double(current.latencyEmaMs) * 0.8 + Double(clampedLatency) * 0.2)
			}

			switch outcome {
			case .ok:
				current.okCount += 1
				current.lastOkAt = timestampMs
				current.consecutiveFailures = 0
			case .fail:
				current.failCount += 1
				current.lastFailAt = timestampMs
				current.consecutiveFailures += 1
			case .empty:
				current.emptyCount += 1
				current.lastOkAt = timestampMs
				current.consecutiveFailures = 0
			case .cloudFlare:
				current.cfCount += 1
				current.lastFailAt = timestampMs
				current.consecutiveFailures += 1
			}
			try current.save(db)
		}
	}
}

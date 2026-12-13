import Foundation
import GRDB

public struct SourceStatsRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "source_stats"

	public var source: String
	public var okCount: Int
	public var failCount: Int
	public var emptyCount: Int
	public var cfCount: Int
	public var latencyEmaMs: Int
	public var lastOkAt: Int64
	public var lastFailAt: Int64
	public var consecutiveFailures: Int
	public var uploadedOk: Int
	public var uploadedFail: Int
	public var uploadedEmpty: Int
	public var uploadedCf: Int

	enum CodingKeys: String, CodingKey {
		case source
		case okCount = "ok_count"
		case failCount = "fail_count"
		case emptyCount = "empty_count"
		case cfCount = "cf_count"
		case latencyEmaMs = "latency_ema_ms"
		case lastOkAt = "last_ok_at"
		case lastFailAt = "last_fail_at"
		case consecutiveFailures = "consecutive_failures"
		case uploadedOk = "uploaded_ok"
		case uploadedFail = "uploaded_fail"
		case uploadedEmpty = "uploaded_empty"
		case uploadedCf = "uploaded_cf"
	}

	public init(
		source: String,
		okCount: Int = 0,
		failCount: Int = 0,
		emptyCount: Int = 0,
		cfCount: Int = 0,
		latencyEmaMs: Int = 0,
		lastOkAt: Int64 = 0,
		lastFailAt: Int64 = 0,
		consecutiveFailures: Int = 0,
		uploadedOk: Int = 0,
		uploadedFail: Int = 0,
		uploadedEmpty: Int = 0,
		uploadedCf: Int = 0
	) {
		self.source = source
		self.okCount = okCount
		self.failCount = failCount
		self.emptyCount = emptyCount
		self.cfCount = cfCount
		self.latencyEmaMs = latencyEmaMs
		self.lastOkAt = lastOkAt
		self.lastFailAt = lastFailAt
		self.consecutiveFailures = consecutiveFailures
		self.uploadedOk = uploadedOk
		self.uploadedFail = uploadedFail
		self.uploadedEmpty = uploadedEmpty
		self.uploadedCf = uploadedCf
	}
}

public struct SourceScoreRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "source_score"

	public var source: String
	public var stability: Float
	public var popularity: Float
	public var composite: Float
	public var samples: Int
	public var updatedAt: Int64

	enum CodingKeys: String, CodingKey {
		case source
		case stability
		case popularity
		case composite
		case samples
		case updatedAt = "updated_at"
	}

	public init(
		source: String,
		stability: Float,
		popularity: Float,
		composite: Float,
		samples: Int,
		updatedAt: Int64
	) {
		self.source = source
		self.stability = stability
		self.popularity = popularity
		self.composite = composite
		self.samples = samples
		self.updatedAt = updatedAt
	}
}

public struct WorkRefRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "work_ref"

	public var source: String
	public var sourceKey: String
	public var workId: String
	public var resolvedAt: Int64

	enum CodingKeys: String, CodingKey {
		case source
		case sourceKey = "source_key"
		case workId = "work_id"
		case resolvedAt = "resolved_at"
	}

	public init(source: String, sourceKey: String, workId: String, resolvedAt: Int64) {
		self.source = source
		self.sourceKey = sourceKey
		self.workId = workId
		self.resolvedAt = resolvedAt
	}
}

public struct UserRatingRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "user_rating"

	public var workId: String
	public var value: Int
	public var updatedAt: Int64

	enum CodingKeys: String, CodingKey {
		case workId = "work_id"
		case value
		case updatedAt = "updated_at"
	}

	public init(workId: String, value: Int, updatedAt: Int64) {
		self.workId = workId
		self.value = value
		self.updatedAt = updatedAt
	}
}

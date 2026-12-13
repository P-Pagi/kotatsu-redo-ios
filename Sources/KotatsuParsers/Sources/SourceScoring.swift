import Foundation
import KotatsuCore
import KotatsuDatabase

public enum SourceRank {
	public static let circuitBreakerThreshold = 5
	private static let baseBackoffMs: Int64 = 120_000 // 2 minutes
	private static let maxBackoffMs: Int64 = 21_600_000 // 6 hours

	/// Wilson score lower bound (95% confidence) for local stability.
	public static func wilsonLowerBound(ok: Int, total: Int) -> Float {
		guard total > 0 else { return 0.5 }
		let z: Double = 1.96
		let n = Double(total)
		let p = Double(ok) / n
		let z2 = z * z
		let numerator = p + z2 / (2.0 * n) - z * sqrt((p * (1.0 - p) + z2 / (4.0 * n)) / n)
		let denominator = 1.0 + z2 / n
		return Float(max(0.0, min(1.0, numerator / denominator)))
	}

	public static func composite(
		crowdScore: SourceScoreRecord?,
		localStats: SourceStatsRecord?,
		userAffinity: Float = 0.5
	) -> Float {
		let crowdStability = crowdScore?.stability ?? 0.5
		let crowdPopularity = crowdScore?.popularity ?? 0.5
		let localTotal = (localStats?.okCount ?? 0) + (localStats?.failCount ?? 0)
		let localStability = localTotal > 0
			? wilsonLowerBound(ok: localStats?.okCount ?? 0, total: localTotal)
			: 0.5

		return 0.40 * crowdStability
			+ 0.20 * crowdPopularity
			+ 0.30 * localStability
			+ 0.10 * userAffinity
	}

	public static func breakerOpenUntilMs(stats: SourceStatsRecord?) -> Int64? {
		guard let stats, stats.consecutiveFailures >= circuitBreakerThreshold else {
			return nil
		}
		let overshoot = min(10, stats.consecutiveFailures - circuitBreakerThreshold)
		let backoff = min(maxBackoffMs, baseBackoffMs * Int64(1 << overshoot))
		return stats.lastFailAt + backoff
	}

	public static func isCircuitOpen(stats: SourceStatsRecord?, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> Bool {
		guard let openUntil = breakerOpenUntilMs(stats: stats) else { return false }
		return nowMs < openUntil
	}
}

public actor SourceProbeRecorder {
	private let store: any CommunityStatsStoreProtocol
	private let logger = AppLogger(subsystem: .parsers, category: "SourceProbeRecorder")

	public init(store: any CommunityStatsStoreProtocol) {
		self.store = store
	}

	public func measure<T: Sendable>(
		sourceName: String,
		operation: @Sendable () async throws -> T
	) async throws -> T {
		let start = Date()
		do {
			let result = try await operation()
			let latencyMs = Int(Date().timeIntervalSince(start) * 1000)
			if let array = result as? [Any], array.isEmpty {
				try? await store.recordOutcome(
					source: sourceName,
					outcome: .empty,
					latencyMs: latencyMs,
					timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
				)
			} else {
				try? await store.recordOutcome(
					source: sourceName,
					outcome: .ok,
					latencyMs: latencyMs,
					timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
				)
			}
			return result
		} catch let appError as AppError {
			let latencyMs = Int(Date().timeIntervalSince(start) * 1000)
			let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
			switch appError {
			case .cancelled:
				break
			case .cloudFlareProtected:
				try? await store.recordOutcome(source: sourceName, outcome: .cloudFlare, latencyMs: latencyMs, timestampMs: nowMs)
			default:
				try? await store.recordOutcome(source: sourceName, outcome: .fail, latencyMs: latencyMs, timestampMs: nowMs)
			}
			throw appError
		} catch {
			let latencyMs = Int(Date().timeIntervalSince(start) * 1000)
			logger.warning("Probe recorded failure for \(sourceName): \(error.localizedDescription)")
			try? await store.recordOutcome(
				source: sourceName,
				outcome: .fail,
				latencyMs: latencyMs,
				timestampMs: Int64(Date().timeIntervalSince1970 * 1000)
			)
			throw error
		}
	}
}

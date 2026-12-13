import Foundation
import KotatsuCore
import KotatsuDatabase

public actor MangaSourcesRepository {
	private let sourcesStore: any SourcesStoreProtocol
	private let communityStatsStore: any CommunityStatsStoreProtocol
	private let parserRegistry: ParserRegistryActor
	private let settings: AppSettings
	private let logger = AppLogger(subsystem: .parsers, category: "MangaSourcesRepository")

	public init(
		sourcesStore: any SourcesStoreProtocol,
		communityStatsStore: any CommunityStatsStoreProtocol,
		parserRegistry: ParserRegistryActor,
		settings: AppSettings
	) {
		self.sourcesStore = sourcesStore
		self.communityStatsStore = communityStatsStore
		self.parserRegistry = parserRegistry
		self.settings = settings
	}

	/// Synchronizes registered parsers into the `sources` database table.
	public func syncRegisteredSources() async throws {
		let registered = await parserRegistry.allSources()
		let existing = Dictionary(uniqueKeysWithValues: try await sourcesStore.fetchAll().map { ($0.source, $0) })
		var toUpsert: [MangaSourceRecord] = []
		var nextSort = (existing.values.map(\.sortKey).max() ?? 0) + 1

		for source in registered where existing[source.name] == nil {
			toUpsert.append(
				MangaSourceRecord(
					source: source.name,
					enabled: false,
					sortKey: nextSort,
					addedIn: 1,
					usedAt: 0,
					pinned: false,
					cfState: 0
				)
			)
			nextSort += 1
		}

		if !toUpsert.isEmpty {
			try await sourcesStore.upsert(toUpsert)
			logger.info("Assimilated \(toUpsert.count) new sources")
		}
	}

	public func getAllSourcesInfo() async throws -> [MangaSourceInfo] {
		let registered = Dictionary(uniqueKeysWithValues: await parserRegistry.allSources().map { ($0.name, $0) })
		let records = try await sourcesStore.fetchAll()
		let statsMap = Dictionary(uniqueKeysWithValues: try await communityStatsStore.getAllStats().map { ($0.source, $0) })
		let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
		let hideNsfw = settings.isNsfwContentDisabled

		return records.compactMap { record in
			guard let source = registered[record.source] else { return nil }
			if hideNsfw && source.isNsfw { return nil }

			let stats = statsMap[record.source]
			let availability: SourceAvailability
			if !record.enabled {
				availability = .disabled
			} else if SourceRank.isCircuitOpen(stats: stats, nowMs: nowMs) {
				availability = .circuitBreakerOpen
			} else if record.cfState != 0 {
				availability = .cloudFlareBlocked
			} else {
				availability = .available
			}

			return MangaSourceInfo(
				source: source,
				isEnabled: record.enabled,
				isPinned: record.pinned,
				sortKey: record.sortKey,
				addedIn: record.addedIn,
				usedAt: record.usedAt,
				cfState: record.cfState,
				isBroken: availability == .circuitBreakerOpen,
				availability: availability
			)
		}
	}

	public func getEnabledSources() async throws -> [MangaSourceInfo] {
		try await getAllSourcesInfo().filter(\.isEnabled)
	}

	public func setEnabled(_ sourceName: String, enabled: Bool) async throws {
		try await sourcesStore.setEnabled(source: sourceName, enabled: enabled)
	}

	public func setPinned(_ sourceName: String, pinned: Bool) async throws {
		try await sourcesStore.setPinned(source: sourceName, pinned: pinned)
	}

	public func setCustomDomain(_ sourceName: String, domain: String?) {
		let sourceSettings = SourceSettings(sourceName: sourceName)
		sourceSettings.domain = domain?.trimmingCharacters(in: .whitespacesAndNewlines)
	}

	public func getBaseURL(for sourceName: String) async -> String? {
		let sourceSettings = SourceSettings(sourceName: sourceName)
		if let custom = sourceSettings.domain, !custom.isEmpty {
			return custom.hasPrefix("http") ? custom : "https://\(custom)"
		}
		guard let parser = await parserRegistry.parser(for: sourceName),
		      let first = parser.domains.first else {
			return nil
		}
		return first.hasPrefix("http") ? first : "https://\(first)"
	}

	public func recordUsage(_ sourceName: String) async {
		let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
		try? await sourcesStore.recordUsage(source: sourceName, usedAt: nowMs)
	}
}

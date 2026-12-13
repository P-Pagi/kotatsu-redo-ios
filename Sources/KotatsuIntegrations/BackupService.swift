import CryptoKit
import Foundation
import ZIPFoundation
import KotatsuCore
import KotatsuDatabase
import KotatsuStorage

public struct HiddenImageBackupEntry: Codable, Equatable, Sendable {
	public let mangaId: Int64
	public let chapterId: Int64
	public let pageIndex: Int
	public let pageUrlHash: String
	public let strokeId: String
	public let strokeJson: String
	public let brushSize: Double
	public let colorMode: Int
	public let isPageHidden: Bool
	public let isVisible: Bool
	public let createdAt: Int64
	public let updatedAt: Int64

	public init(
		mangaId: Int64,
		chapterId: Int64,
		pageIndex: Int,
		pageUrlHash: String,
		strokeId: String,
		strokeJson: String,
		brushSize: Double,
		colorMode: Int,
		isPageHidden: Bool,
		isVisible: Bool,
		createdAt: Int64,
		updatedAt: Int64
	) {
		self.mangaId = mangaId
		self.chapterId = chapterId
		self.pageIndex = pageIndex
		self.pageUrlHash = pageUrlHash
		self.strokeId = strokeId
		self.strokeJson = strokeJson
		self.brushSize = brushSize
		self.colorMode = colorMode
		self.isPageHidden = isPageHidden
		self.isVisible = isVisible
		self.createdAt = createdAt
		self.updatedAt = updatedAt
	}

	public init(record: EraseMaskRecord) {
		self.mangaId = record.mangaId
		self.chapterId = record.chapterId
		self.pageIndex = record.pageIndex
		self.pageUrlHash = record.pageUrlHash
		self.strokeId = record.strokeId
		self.strokeJson = record.strokeJson
		self.brushSize = record.brushSize
		self.colorMode = record.colorMode
		self.isPageHidden = record.isPageHidden
		self.isVisible = record.isVisible
		self.createdAt = record.createdAt
		self.updatedAt = record.updatedAt
	}
}

public struct BackupArchivePayload: Codable, Equatable, Sendable {
	public static let currentVersion = 2

	public let version: Int
	public let createdAt: Int64
	public let sections: [String]
	public let hiddenImages: [HiddenImageBackupEntry]?

	public init(
		version: Int = BackupArchivePayload.currentVersion,
		createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000),
		sections: [String] = BackupSection.allCases.map(\.rawValue),
		hiddenImages: [HiddenImageBackupEntry]? = nil
	) {
		self.version = version
		self.createdAt = createdAt
		self.sections = sections
		self.hiddenImages = hiddenImages
	}
}

public struct BackupRestoreReport: Equatable, Sendable {
	public let restoredHiddenImages: Int
	public let skippedInvalidEntries: Int
	public let restoredMangaCount: Int
	public let restoredAssetsCount: Int
	public let restoredSections: [String]
	public let isLegacyBackup: Bool

	public init(
		restoredHiddenImages: Int,
		skippedInvalidEntries: Int,
		restoredMangaCount: Int = 0,
		restoredAssetsCount: Int = 0,
		restoredSections: [String] = [],
		isLegacyBackup: Bool = false
	) {
		self.restoredHiddenImages = restoredHiddenImages
		self.skippedInvalidEntries = skippedInvalidEntries
		self.restoredMangaCount = restoredMangaCount
		self.restoredAssetsCount = restoredAssetsCount
		self.restoredSections = restoredSections
		self.isLegacyBackup = isLegacyBackup
	}
}

public actor KotatsuBackupService: BackupServiceProtocol {
	private let eraseMaskStore: (any EraseMaskStoreProtocol)?
	private let databaseStore: GRDBBackupDatabaseStore?
	private let storageManager: (any LocalStorageManaging)?
	private let appSettings: AppSettings?
	private let limits: BackupSecurityLimits

	public init(
		eraseMaskStore: (any EraseMaskStoreProtocol)? = nil,
		databaseStore: GRDBBackupDatabaseStore? = nil,
		storageManager: (any LocalStorageManaging)? = nil,
		appSettings: AppSettings? = nil,
		limits: BackupSecurityLimits = .default
	) {
		self.eraseMaskStore = eraseMaskStore
		self.databaseStore = databaseStore
		self.storageManager = storageManager
		self.appSettings = appSettings
		self.limits = limits
	}

	public nonisolated func supportedSectionCount() -> Int {
		BackupSection.allCases.count
	}

	// MARK: - Export

	public func exportBackupData(
		progress: (@Sendable (Double) -> Void)? = nil
	) async throws -> Data {
		progress?(0.05)
		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys]

		var snapshot = BackupDatabaseSnapshot()
		if let databaseStore {
			snapshot = try await databaseStore.exportSnapshot()
		} else if let eraseMaskStore {
			snapshot.eraseMasks = try await eraseMaskStore.fetchAllMasks()
		}

		// Normalize LOCAL_EPUB paths to relative asset paths in exported manga records
		let normalizedManga = snapshot.manga.map { entry -> BackupMangaEntry in
			guard entry.record.source == "LOCAL_EPUB" else { return entry }
			var rec = entry.record
			rec.url = "epub/\(rec.mangaId).epub"
			if !rec.coverUrl.isEmpty {
				rec.coverUrl = "epub/covers/\(rec.mangaId).jpg"
				rec.largeCoverUrl = rec.coverUrl
			}
			return BackupMangaEntry(record: rec, contentType: entry.contentType)
		}

		let hiddenEntries = snapshot.eraseMasks.map { HiddenImageBackupEntry(record: $0) }
		let settingsSnapshot: AppSettingsBackupSnapshot?
		if let appSettings {
			settingsSnapshot = await MainActor.run { AppSettingsBackupSnapshot.capture(from: appSettings) }
		} else {
			settingsSnapshot = nil
		}

		let archive: Archive
		do {
			archive = try Archive(accessMode: .create)
		} catch {
			throw BackupError.writeFailed(error.localizedDescription)
		}

		var manifestSections: [BackupManifestSectionEntry] = []

		func encodeAndAdd<T: Encodable>(_ value: T, section: BackupSection, count: Int) throws {
			let data = try encoder.encode(value)
			try addEntry(named: section.archiveFileName, data: data, to: archive)
			manifestSections.append(
				BackupManifestSectionEntry(
					section: section.rawValue,
					fileName: section.archiveFileName,
					byteSize: Int64(data.count),
					sha256: Self.sha256Hex(of: data),
					recordCount: count
				)
			)
		}

		try encodeAndAdd(normalizedManga, section: .manga, count: normalizedManga.count)
		try encodeAndAdd(snapshot.tags, section: .tags, count: snapshot.tags.count)
		try encodeAndAdd(snapshot.mangaTags, section: .mangaTags, count: snapshot.mangaTags.count)
		try encodeAndAdd(snapshot.chapters, section: .chapters, count: snapshot.chapters.count)
		try encodeAndAdd(snapshot.categories, section: .categories, count: snapshot.categories.count)
		try encodeAndAdd(snapshot.favourites, section: .favourites, count: snapshot.favourites.count)
		try encodeAndAdd(snapshot.bookmarks, section: .bookmarks, count: snapshot.bookmarks.count)
		try encodeAndAdd(snapshot.history, section: .history, count: snapshot.history.count)
		try encodeAndAdd(snapshot.sources, section: .sources, count: snapshot.sources.count)
		try encodeAndAdd(snapshot.sourcePresets, section: .sourcePresets, count: snapshot.sourcePresets.count)
		try encodeAndAdd(snapshot.preferences, section: .preferences, count: snapshot.preferences.count)
		try encodeAndAdd(snapshot.readerPreferences, section: .readerPreferences, count: snapshot.readerPreferences.count)
		try encodeAndAdd(hiddenEntries, section: .hiddenImages, count: hiddenEntries.count)
		try encodeAndAdd(snapshot.textHighlights, section: .textHighlights, count: snapshot.textHighlights.count)
		try encodeAndAdd(snapshot.textBookSettings, section: .textBookSettings, count: snapshot.textBookSettings.count)
		try encodeAndAdd(snapshot.scrobblings, section: .scrobblings, count: snapshot.scrobblings.count)
		if !snapshot.scrobblingsOrphans.isEmpty {
			try encodeAndAdd(snapshot.scrobblingsOrphans, section: .scrobblingsOrphans, count: snapshot.scrobblingsOrphans.count)
		}
		try encodeAndAdd(snapshot.stats, section: .stats, count: snapshot.stats.count)
		try encodeAndAdd(snapshot.tracks, section: .tracks, count: snapshot.tracks.count)
		try encodeAndAdd(snapshot.trackLogs, section: .trackLogs, count: snapshot.trackLogs.count)
		if let settingsSnapshot {
			try encodeAndAdd(settingsSnapshot, section: .settings, count: 1)
		}

		progress?(0.55)

		// Physical EPUB & cover assets
		var assetEntries: [BackupAssetEntry] = []
		if let storageManager {
			let epubDir = storageManager.mangaDirectoryURL.appendingPathComponent("epub", isDirectory: true)
			let coversDir = epubDir.appendingPathComponent("covers", isDirectory: true)

			for entry in normalizedManga where entry.record.source == "LOCAL_EPUB" {
				let epubFile = epubDir.appendingPathComponent("\(entry.record.mangaId).epub")
				if FileManager.default.fileExists(atPath: epubFile.path) {
					let rel = "epub/\(entry.record.mangaId).epub"
					let archivePath = "assets/\(rel)"
					let data = try Data(contentsOf: epubFile, options: .mappedIfSafe)
					try addEntry(named: archivePath, data: data, to: archive)
					assetEntries.append(
						BackupAssetEntry(
							relativePath: rel,
							archivePath: archivePath,
							byteSize: Int64(data.count),
							sha256: Self.sha256Hex(of: data)
						)
					)
				}

				let coverFile = coversDir.appendingPathComponent("\(entry.record.mangaId).jpg")
				if FileManager.default.fileExists(atPath: coverFile.path) {
					let rel = "epub/covers/\(entry.record.mangaId).jpg"
					let archivePath = "assets/\(rel)"
					let data = try Data(contentsOf: coverFile, options: .mappedIfSafe)
					try addEntry(named: archivePath, data: data, to: archive)
					assetEntries.append(
						BackupAssetEntry(
							relativePath: rel,
							archivePath: archivePath,
							byteSize: Int64(data.count),
							sha256: Self.sha256Hex(of: data)
						)
					)
				}
			}
		}

		progress?(0.85)

		let manifest = BackupManifest(sections: manifestSections, assets: assetEntries)
		let manifestData = try encoder.encode(manifest)
		try addEntry(named: "manifest.json", data: manifestData, to: archive)

		let index = BackupIndex(sections: manifestSections.map(\.section))
		let indexData = try encoder.encode(index)
		try addEntry(named: "index.json", data: indexData, to: archive)

		guard let archiveData = archive.data else {
			throw BackupError.writeFailed("ZIPFoundation returned empty archive buffer.")
		}
		if Int64(archiveData.count) > limits.maxArchiveBytes {
			throw BackupError.sizeLimitExceeded
		}
		progress?(1.0)
		return archiveData
	}

	public func exportBackup(to url: URL, progress: (@Sendable (Double) -> Void)? = nil) async throws {
		let data = try await exportBackupData(progress: progress)
		try data.write(to: url, options: .atomic)
	}

	// MARK: - Restore

	public func restoreBackup(
		from url: URL,
		progress: (@Sendable (Double) -> Void)? = nil
	) async throws -> BackupRestoreReport {
		let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
		if let size = attrs[.size] as? NSNumber, size.int64Value > limits.maxArchiveBytes {
			throw BackupError.sizeLimitExceeded
		}
		let data = try Data(contentsOf: url, options: .mappedIfSafe)
		return try await restoreBackupData(data, progress: progress)
	}

	public func restoreBackupData(
		_ data: Data,
		progress: (@Sendable (Double) -> Void)? = nil
	) async throws -> BackupRestoreReport {
		if Int64(data.count) > limits.maxArchiveBytes {
			throw BackupError.sizeLimitExceeded
		}
		progress?(0.05)

		if !Self.looksLikeZipArchive(data) {
			return try await restoreLegacyJSONPayload(data, progress: progress)
		}

		let archive: Archive
		do {
			archive = try Archive(data: data, accessMode: .read)
		} catch {
			throw BackupError.unreadableArchive
		}

		// Stage 1: Structural & security validation of every ZIP entry
		try validateArchiveSecurity(archive)
		progress?(0.2)

		// Stage 2: Check index.json / manifest.json
		if let indexEntry = archive["index.json"] {
			let indexData = try readEntryData(indexEntry, from: archive, sectionName: "index.json", maxBytes: limits.maxJSONPayloadBytes)
			guard let index = try? JSONDecoder().decode(BackupIndex.self, from: indexData) else {
				throw BackupError.corruptSection("index.json")
			}
			guard index.version >= 1 && index.version <= BackupIndex.currentVersion else {
				throw BackupError.unsupportedVersion(index.version)
			}
		}

		let manifest: BackupManifest?
		if let manifestEntry = archive["manifest.json"] {
			let manifestData = try readEntryData(manifestEntry, from: archive, sectionName: "manifest.json", maxBytes: limits.maxJSONPayloadBytes)
			guard let decodedManifest = try? JSONDecoder().decode(BackupManifest.self, from: manifestData) else {
				throw BackupError.corruptSection("manifest.json")
			}
			guard decodedManifest.formatVersion >= 1 && decodedManifest.formatVersion <= BackupManifest.currentFormatVersion else {
				throw BackupError.unsupportedVersion(decodedManifest.formatVersion)
			}
			manifest = decodedManifest
		} else {
			manifest = nil
		}

		let isLegacyBackup = (manifest == nil)
		let decoder = JSONDecoder()

		// Stage 3: Pre-commit validation & checksum verification for all declared sections
		var manifestMap: [String: BackupManifestSectionEntry] = [:]
		if let manifest {
			for sec in manifest.sections {
				guard let entry = archive[sec.fileName] else {
					throw BackupError.missingManifestSection(sec.section)
				}
				let raw = try readEntryData(entry, from: archive, sectionName: sec.fileName, maxBytes: limits.maxJSONPayloadBytes)
				guard Int64(raw.count) == sec.byteSize, Self.sha256Hex(of: raw) == sec.sha256 else {
					throw BackupError.checksumMismatch(sec.fileName)
				}
				manifestMap[sec.fileName] = sec
			}
		}

		func decodeOptionalSection<T: Decodable>(_ type: T.Type, fileName: String) throws -> T? {
			guard let entry = archive[fileName] else { return nil }
			let raw = try readEntryData(entry, from: archive, sectionName: fileName, maxBytes: limits.maxJSONPayloadBytes)
			if let declared = manifestMap[fileName] {
				guard Int64(raw.count) == declared.byteSize, Self.sha256Hex(of: raw) == declared.sha256 else {
					throw BackupError.checksumMismatch(fileName)
				}
			}
			guard let decoded = try? decoder.decode(T.self, from: raw) else {
				throw BackupError.corruptSection(fileName)
			}
			return decoded
		}

		var mangaEntries = try decodeOptionalSection([BackupMangaEntry].self, fileName: BackupSection.manga.archiveFileName)
		let tags = try decodeOptionalSection([TagRecord].self, fileName: BackupSection.tags.archiveFileName)
		let mangaTags = try decodeOptionalSection([MangaTagsRecord].self, fileName: BackupSection.mangaTags.archiveFileName)
		let chapters = try decodeOptionalSection([ChapterRecord].self, fileName: BackupSection.chapters.archiveFileName)
		let categories = try decodeOptionalSection([FavouriteCategoryRecord].self, fileName: BackupSection.categories.archiveFileName)
		let favourites = try decodeOptionalSection([FavouriteRecord].self, fileName: BackupSection.favourites.archiveFileName)
		let bookmarks = try decodeOptionalSection([BookmarkRecord].self, fileName: BackupSection.bookmarks.archiveFileName)
		let history = try decodeOptionalSection([HistoryRecord].self, fileName: BackupSection.history.archiveFileName)
		let sources = try decodeOptionalSection([MangaSourceRecord].self, fileName: BackupSection.sources.archiveFileName)
		let sourcePresets = try decodeOptionalSection([SourcePresetRecord].self, fileName: BackupSection.sourcePresets.archiveFileName)
		let preferences = try decodeOptionalSection([MangaPrefsRecord].self, fileName: BackupSection.preferences.archiveFileName)
		let readerPreferences = try decodeOptionalSection([ReaderMangaPrefsRecord].self, fileName: BackupSection.readerPreferences.archiveFileName)
		let hiddenEntries = try decodeOptionalSection([HiddenImageBackupEntry].self, fileName: BackupSection.hiddenImages.archiveFileName)
		let textHighlights = try decodeOptionalSection([TextHighlightRecord].self, fileName: BackupSection.textHighlights.archiveFileName)
		let textBookSettings = try decodeOptionalSection([TextBookSettingsRecord].self, fileName: BackupSection.textBookSettings.archiveFileName)
		let scrobblings = try decodeOptionalSection([ScrobblingRecord].self, fileName: BackupSection.scrobblings.archiveFileName)
		let scrobblingsOrphans = try decodeOptionalSection([ScrobblingsOrphanRow].self, fileName: BackupSection.scrobblingsOrphans.archiveFileName)
		let stats = try decodeOptionalSection([StatsRecord].self, fileName: BackupSection.stats.archiveFileName)
		let tracks = try decodeOptionalSection([TrackRecord].self, fileName: BackupSection.tracks.archiveFileName)
		let trackLogs = try decodeOptionalSection([TrackLogRecord].self, fileName: BackupSection.trackLogs.archiveFileName)
		let settingsSnapshot = try decodeOptionalSection(AppSettingsBackupSnapshot.self, fileName: BackupSection.settings.archiveFileName)

		let (validMaskRecords, skippedMasks) = Self.validateAndDeduplicateHiddenImages(hiddenEntries ?? [])
		let eraseMasksToRestore: [EraseMaskRecord]? = (hiddenEntries != nil) ? validMaskRecords : nil

		progress?(0.45)

		// Stage 4: Stage physical file assets in a temporary staging directory & verify checksums
		let stagingRoot = FileManager.default.temporaryDirectory
			.appendingPathComponent("kotatsu-backup-stage-\(UUID().uuidString)", isDirectory: true)
		let rollbackRoot = FileManager.default.temporaryDirectory
			.appendingPathComponent("kotatsu-backup-rollback-\(UUID().uuidString)", isDirectory: true)
		defer {
			try? FileManager.default.removeItem(at: stagingRoot)
			try? FileManager.default.removeItem(at: rollbackRoot)
		}

		var stagedAssets: [(relativePath: String, stagedURL: URL)] = []
		if let manifest, !manifest.assets.isEmpty {
			try FileManager.default.createDirectory(at: stagingRoot, withIntermediateDirectories: true)
			for asset in manifest.assets {
				let safeRel = try Self.sanitizeArchivePath(asset.relativePath)
				let safeArch = try Self.sanitizeArchivePath(asset.archivePath)
				guard let entry = archive[safeArch] else {
					throw BackupError.missingManifestSection(safeArch)
				}
				let assetData = try readEntryData(entry, from: archive, sectionName: safeArch, maxBytes: limits.maxSingleEntryBytes)
				guard Int64(assetData.count) == asset.byteSize, Self.sha256Hex(of: assetData) == asset.sha256 else {
					throw BackupError.checksumMismatch(safeArch)
				}
				let stagedFile = stagingRoot.appendingPathComponent(safeRel)
				try FileManager.default.createDirectory(at: stagedFile.deletingLastPathComponent(), withIntermediateDirectories: true)
				try assetData.write(to: stagedFile, options: .atomic)
				stagedAssets.append((relativePath: safeRel, stagedURL: stagedFile))
			}
		}

		// Remap LOCAL_EPUB paths to target storageManager directory before DB commit
		if let storageManager, let entries = mangaEntries {
			mangaEntries = entries.map { entry in
				guard entry.record.source == "LOCAL_EPUB" else { return entry }
				var rec = entry.record
				let epubDest = storageManager.mangaDirectoryURL
					.appendingPathComponent("epub", isDirectory: true)
					.appendingPathComponent("\(rec.mangaId).epub")
				rec.url = epubDest.path
				rec.publicUrl = epubDest.absoluteString
				if !rec.coverUrl.isEmpty {
					let coverDest = storageManager.mangaDirectoryURL
						.appendingPathComponent("epub", isDirectory: true)
						.appendingPathComponent("covers", isDirectory: true)
						.appendingPathComponent("\(rec.mangaId).jpg")
					rec.coverUrl = coverDest.absoluteString
					rec.largeCoverUrl = coverDest.absoluteString
				}
				return BackupMangaEntry(record: rec, contentType: entry.contentType)
			}
		}

		progress?(0.7)

		// Stage 5: Commit database atomically
		if let databaseStore {
			try await databaseStore.restoreAtomically(
				manga: mangaEntries,
				tags: tags,
				mangaTags: mangaTags,
				chapters: chapters,
				categories: categories,
				favourites: favourites,
				bookmarks: bookmarks,
				history: history,
				sources: sources,
				sourcePresets: sourcePresets,
				preferences: preferences,
				readerPreferences: readerPreferences,
				eraseMasks: eraseMasksToRestore,
				textHighlights: textHighlights,
				textBookSettings: textBookSettings,
				scrobblings: scrobblings,
				scrobblingsOrphans: scrobblingsOrphans,
				stats: stats,
				tracks: tracks,
				trackLogs: trackLogs
			)
		} else if let eraseMaskStore, let eraseMasksToRestore, !eraseMasksToRestore.isEmpty {
			try await eraseMaskStore.restoreMasksAtomically(eraseMasksToRestore)
		}

		// Stage 6: Commit staged file assets with rollback protection
		if let storageManager, !stagedAssets.isEmpty {
			try commitStagedAssets(stagedAssets, toRoot: storageManager.mangaDirectoryURL, rollbackRoot: rollbackRoot)
		}

		// Stage 7: Apply AppSettings only after DB & filesystem commits succeed
		if let appSettings, let settingsSnapshot {
			await MainActor.run {
				settingsSnapshot.apply(to: appSettings)
			}
		}

		progress?(1.0)
		let restoredSections = manifest?.sections.map(\.section)
			?? (hiddenEntries != nil ? [BackupSection.hiddenImages.rawValue] : [])

		return BackupRestoreReport(
			restoredHiddenImages: validMaskRecords.count,
			skippedInvalidEntries: skippedMasks,
			restoredMangaCount: mangaEntries?.count ?? 0,
			restoredAssetsCount: stagedAssets.count,
			restoredSections: restoredSections,
			isLegacyBackup: isLegacyBackup
		)
	}

	// MARK: - Helpers & Security

	private func restoreLegacyJSONPayload(
		_ data: Data,
		progress: (@Sendable (Double) -> Void)?
	) async throws -> BackupRestoreReport {
		guard let payload = try? JSONDecoder().decode(BackupArchivePayload.self, from: data) else {
			throw BackupError.unreadableArchive
		}
		guard payload.version >= 1 && payload.version <= BackupArchivePayload.currentVersion else {
			throw BackupError.unsupportedVersion(payload.version)
		}
		guard let entries = payload.hiddenImages, !entries.isEmpty else {
			progress?(1.0)
			return BackupRestoreReport(restoredHiddenImages: 0, skippedInvalidEntries: 0, isLegacyBackup: true)
		}
		let (validRecords, skipped) = Self.validateAndDeduplicateHiddenImages(entries)
		if let eraseMaskStore, !validRecords.isEmpty {
			try await eraseMaskStore.restoreMasksAtomically(validRecords)
		}
		progress?(1.0)
		return BackupRestoreReport(
			restoredHiddenImages: validRecords.count,
			skippedInvalidEntries: skipped,
			restoredSections: [BackupSection.hiddenImages.rawValue],
			isLegacyBackup: true
		)
	}

	private func validateArchiveSecurity(_ archive: Archive) throws {
		var entryCount = 0
		var totalUncompressed: Int64 = 0
		var seenPaths = Set<String>()

		for entry in archive {
			entryCount += 1
			if entryCount > limits.maxEntryCount {
				throw BackupError.sizeLimitExceeded
			}
			if entry.type == .symlink {
				throw BackupError.securityViolation("Symlink entry: \(entry.path)")
			}
			let safePath = try Self.sanitizeArchivePath(entry.path)
			guard seenPaths.insert(safePath).inserted else {
				throw BackupError.duplicateEntry(safePath)
			}
			let size = Int64(entry.uncompressedSize)
			if size > limits.maxSingleEntryBytes {
				throw BackupError.sizeLimitExceeded
			}
			totalUncompressed += size
			if totalUncompressed > limits.maxTotalExtractedBytes {
				throw BackupError.sizeLimitExceeded
			}
		}
	}

	private func commitStagedAssets(
		_ assets: [(relativePath: String, stagedURL: URL)],
		toRoot destinationRoot: URL,
		rollbackRoot: URL
	) throws {
		var movedBackups: [(originalURL: URL, backupURL: URL?)] = []
		do {
			for asset in assets {
				let destURL = destinationRoot.appendingPathComponent(asset.relativePath)
				try FileManager.default.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)

				var backupURL: URL?
				if FileManager.default.fileExists(atPath: destURL.path) {
					let backup = rollbackRoot.appendingPathComponent(asset.relativePath)
					try FileManager.default.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
					try FileManager.default.moveItem(at: destURL, to: backup)
					backupURL = backup
				}
				movedBackups.append((originalURL: destURL, backupURL: backupURL))
				try FileManager.default.moveItem(at: asset.stagedURL, to: destURL)
			}
		} catch {
			// Roll back any moved files
			for item in movedBackups.reversed() {
				try? FileManager.default.removeItem(at: item.originalURL)
				if let backup = item.backupURL, FileManager.default.fileExists(atPath: backup.path) {
					try? FileManager.default.moveItem(at: backup, to: item.originalURL)
				}
			}
			throw BackupError.assetRestoreFailed(error.localizedDescription)
		}
	}

	private func addEntry(named name: String, data: Data, to archive: Archive) throws {
		do {
			try archive.addEntry(
				with: name,
				type: .file,
				uncompressedSize: Int64(data.count),
				compressionMethod: .deflate
			) { position, size in
				let start = Int(position)
				let end = min(data.count, start + size)
				return data.subdata(in: start..<end)
			}
		} catch {
			throw BackupError.writeFailed(error.localizedDescription)
		}
	}

	private func readEntryData(
		_ entry: Entry,
		from archive: Archive,
		sectionName: String,
		maxBytes: Int64
	) throws -> Data {
		if Int64(entry.uncompressedSize) > maxBytes {
			throw BackupError.sizeLimitExceeded
		}
		var buffer = Data()
		do {
			_ = try archive.extract(entry) { chunk in
				if Int64(buffer.count + chunk.count) > maxBytes {
					throw BackupError.sizeLimitExceeded
				}
				buffer.append(chunk)
			}
		} catch let err as BackupError {
			throw err
		} catch {
			throw BackupError.corruptSection(sectionName)
		}
		return buffer
	}

	public static func sanitizeArchivePath(_ rawPath: String) throws -> String {
		guard !rawPath.contains("\0") else {
			throw BackupError.securityViolation(rawPath)
		}
		let normalized = rawPath.replacingOccurrences(of: "\\", with: "/")
		if normalized.hasPrefix("/") || normalized.hasPrefix("~") {
			throw BackupError.securityViolation(rawPath)
		}
		if normalized.count >= 2,
		   normalized[normalized.index(normalized.startIndex, offsetBy: 1)] == ":" {
			throw BackupError.securityViolation(rawPath)
		}
		let components = normalized.split(separator: "/", omittingEmptySubsequences: true)
		var stack: [Substring] = []
		for comp in components {
			if comp == "." { continue }
			if comp == ".." {
				throw BackupError.securityViolation(rawPath)
			}
			stack.append(comp)
		}
		return stack.joined(separator: "/")
	}

	private static func looksLikeZipArchive(_ data: Data) -> Bool {
		guard data.count >= 4 else { return false }
		return data[0] == 0x50 && data[1] == 0x4B
	}

	public static func sha256Hex(of data: Data) -> String {
		SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
	}

	private static func validateAndDeduplicateHiddenImages(_ entries: [HiddenImageBackupEntry]) -> ([EraseMaskRecord], Int) {
		struct DedupeKey: Hashable {
			let mangaId: Int64
			let chapterId: Int64
			let pageIndex: Int
			let strokeId: String
		}

		var seen = Set<DedupeKey>()
		var validRecords: [EraseMaskRecord] = []
		var skipped = 0

		for entry in entries {
			guard isValidHiddenImageEntry(entry) else {
				skipped += 1
				continue
			}
			let key = DedupeKey(
				mangaId: entry.mangaId,
				chapterId: entry.chapterId,
				pageIndex: entry.pageIndex,
				strokeId: entry.strokeId
			)
			guard seen.insert(key).inserted else { continue }

			validRecords.append(
				EraseMaskRecord(
					mangaId: entry.mangaId,
					chapterId: entry.chapterId,
					pageIndex: entry.pageIndex,
					pageUrlHash: entry.pageUrlHash,
					strokeId: entry.strokeId,
					strokeJson: entry.strokeJson,
					brushSize: min(0.15, max(0.005, entry.brushSize)),
					colorMode: entry.colorMode,
					isPageHidden: entry.isPageHidden,
					isVisible: entry.isVisible,
					createdAt: entry.createdAt,
					updatedAt: entry.updatedAt
				)
			)
		}

		return (validRecords, skipped)
	}

	private static func isValidHiddenImageEntry(_ entry: HiddenImageBackupEntry) -> Bool {
		guard entry.mangaId > 0, entry.pageIndex >= 0, !entry.strokeId.isEmpty else {
			return false
		}
		if entry.strokeId == "__page_hidden__" {
			return entry.isPageHidden
		}
		guard entry.brushSize.isFinite,
		      let data = entry.strokeJson.data(using: .utf8),
		      let points = try? JSONDecoder().decode([[String: Double]].self, from: data),
		      !points.isEmpty else {
			return false
		}
		return points.allSatisfy { pt in
			guard let x = pt["x"], let y = pt["y"] else { return false }
			return x.isFinite && y.isFinite
		}
	}
}

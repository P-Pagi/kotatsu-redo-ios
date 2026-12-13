import CryptoKit
import Foundation
import UIKit
import KotatsuCore

public struct OfflinePageEntry: Codable, Equatable, Sendable {
	public let index: Int
	public let pageId: Int64
	public let filename: String
	public let byteSize: Int64
	public let sha256: String

	public init(index: Int, pageId: Int64, filename: String, byteSize: Int64, sha256: String) {
		self.index = index
		self.pageId = pageId
		self.filename = filename
		self.byteSize = byteSize
		self.sha256 = sha256
	}
}

public struct OfflineChapterManifest: Codable, Equatable, Sendable {
	public let mangaId: Int64
	public let chapterId: Int64
	public let sourceName: String
	public let pages: [OfflinePageEntry]
	public let completedAtMs: Int64

	public init(
		mangaId: Int64,
		chapterId: Int64,
		sourceName: String,
		pages: [OfflinePageEntry],
		completedAtMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
	) {
		self.mangaId = mangaId
		self.chapterId = chapterId
		self.sourceName = sourceName
		self.pages = pages
		self.completedAtMs = completedAtMs
	}
}

public struct StorageUsageSummary: Equatable, Sendable {
	public let totalDownloadBytes: Int64
	public let downloadedChaptersCount: Int
	public let downloadedMangaCount: Int
	public let imageCacheBytes: Int64

	public var totalCleanableBytes: Int64 {
		totalDownloadBytes + imageCacheBytes
	}

	public init(
		totalDownloadBytes: Int64,
		downloadedChaptersCount: Int,
		downloadedMangaCount: Int,
		imageCacheBytes: Int64
	) {
		self.totalDownloadBytes = totalDownloadBytes
		self.downloadedChaptersCount = downloadedChaptersCount
		self.downloadedMangaCount = downloadedMangaCount
		self.imageCacheBytes = imageCacheBytes
	}
}

public protocol OfflineChapterStoreProtocol: Sendable {
	func offlinePageURLs(mangaId: Int64, chapterId: Int64) async -> [URL]?
	func isChapterCompleteAndValid(mangaId: Int64, chapterId: Int64) async -> Bool
	func beginReading(chapterId: Int64) async
	func endReading(chapterId: Int64) async
}

public actor OfflineStorageManager: OfflineChapterStoreProtocol {
	public let offlineRootURL: URL
	public let tempRootURL: URL
	private var activeReaderChapterIds: Set<Int64> = []
	private let fileManager = FileManager.default

	public init(offlineRootURL: URL? = nil, tempRootURL: URL? = nil) {
		let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
			?? FileManager.default.temporaryDirectory
		let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
			?? FileManager.default.temporaryDirectory

		self.offlineRootURL = offlineRootURL ?? appSupport.appendingPathComponent("OfflineManga", isDirectory: true)
		self.tempRootURL = tempRootURL ?? caches.appendingPathComponent("DownloadTemp", isDirectory: true)
		try? FileManager.default.createDirectory(at: self.offlineRootURL, withIntermediateDirectories: true)
		try? FileManager.default.createDirectory(at: self.tempRootURL, withIntermediateDirectories: true)
	}

	public func permanentDirectory(mangaId: Int64, chapterId: Int64) -> URL {
		offlineRootURL
			.appendingPathComponent(String(mangaId), isDirectory: true)
			.appendingPathComponent(String(chapterId), isDirectory: true)
	}

	public func tempDirectory(mangaId: Int64, chapterId: Int64) -> URL {
		tempRootURL
			.appendingPathComponent(String(mangaId), isDirectory: true)
			.appendingPathComponent(String(chapterId), isDirectory: true)
	}

	public static func deterministicFilename(index: Int, extension ext: String = "img") -> String {
		String(format: "%04d.%@", index, ext)
	}

	public static func validateImageData(_ data: Data) -> Bool {
		guard !data.isEmpty else { return false }
		return UIImage(data: data) != nil
	}

	public static func validateImageContentType(_ headers: [String: String]) -> Bool {
		guard let contentType = headers.first(where: { $0.key.caseInsensitiveCompare("Content-Type") == .orderedSame })?.value.lowercased() else {
			return true
		}
		if contentType.contains("text/html") || contentType.contains("application/json") || contentType.contains("text/plain") {
			return false
		}
		return contentType.contains("image/") || contentType.contains("application/octet-stream")
	}

	public func hasPartialOrCorruptFiles(mangaId: Int64, chapterId: Int64) -> Bool {
		let permDir = permanentDirectory(mangaId: mangaId, chapterId: chapterId)
		let tempDir = tempDirectory(mangaId: mangaId, chapterId: chapterId)
		let permExists = fileManager.fileExists(atPath: permDir.path)
		let tempExists = fileManager.fileExists(atPath: tempDir.path)
		guard permExists || tempExists else { return false }
		return offlinePageURLs(mangaId: mangaId, chapterId: chapterId) == nil
	}

	public static func sha256Hex(_ data: Data) -> String {
		SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
	}

	public func beginReading(chapterId: Int64) {
		activeReaderChapterIds.insert(chapterId)
	}

	public func endReading(chapterId: Int64) {
		activeReaderChapterIds.remove(chapterId)
	}

	public func isChapterInUse(_ chapterId: Int64) -> Bool {
		activeReaderChapterIds.contains(chapterId)
	}

	public func loadManifest(mangaId: Int64, chapterId: Int64) -> OfflineChapterManifest? {
		let manifestURL = permanentDirectory(mangaId: mangaId, chapterId: chapterId)
			.appendingPathComponent("chapter_manifest.json", isDirectory: false)
		guard let data = try? Data(contentsOf: manifestURL) else { return nil }
		return try? JSONDecoder().decode(OfflineChapterManifest.self, from: data)
	}

	public func offlinePageURLs(mangaId: Int64, chapterId: Int64) -> [URL]? {
		guard let manifest = loadManifest(mangaId: mangaId, chapterId: chapterId), !manifest.pages.isEmpty else {
			return nil
		}
		let dir = permanentDirectory(mangaId: mangaId, chapterId: chapterId)
		var urls: [URL] = []
		urls.reserveCapacity(manifest.pages.count)

		for entry in manifest.pages.sorted(by: { $0.index < $1.index }) {
			let fileURL = dir.appendingPathComponent(entry.filename, isDirectory: false)
			guard let data = try? Data(contentsOf: fileURL),
			      Int64(data.count) == entry.byteSize,
			      Self.sha256Hex(data) == entry.sha256 else {
				return nil
			}
			urls.append(fileURL)
		}
		return urls
	}

	public func isChapterCompleteAndValid(mangaId: Int64, chapterId: Int64) -> Bool {
		offlinePageURLs(mangaId: mangaId, chapterId: chapterId) != nil
	}

	public func commitTempChapter(
		mangaId: Int64,
		chapterId: Int64,
		manifest: OfflineChapterManifest
	) throws -> (directoryPath: String, totalBytes: Int64) {
		let tempDir = tempDirectory(mangaId: mangaId, chapterId: chapterId)
		let permDir = permanentDirectory(mangaId: mangaId, chapterId: chapterId)

		let encoder = JSONEncoder()
		encoder.outputFormatting = [.sortedKeys]
		let manifestData = try encoder.encode(manifest)
		try manifestData.write(to: tempDir.appendingPathComponent("chapter_manifest.json"), options: [.atomic])

		if fileManager.fileExists(atPath: permDir.path) {
			try fileManager.removeItem(at: permDir)
		}
		try fileManager.createDirectory(at: permDir.deletingLastPathComponent(), withIntermediateDirectories: true)
		try fileManager.moveItem(at: tempDir, to: permDir)

		let totalBytes = manifest.pages.reduce(Int64(0)) { $0 + $1.byteSize }
		return (permDir.path, totalBytes)
	}

	public func cleanupTemp(mangaId: Int64, chapterId: Int64) {
		let tempDir = tempDirectory(mangaId: mangaId, chapterId: chapterId)
		try? fileManager.removeItem(at: tempDir)
	}

	public func deleteChapter(mangaId: Int64, chapterId: Int64) throws {
		guard !activeReaderChapterIds.contains(chapterId) else {
			throw AppError.storage(message: "Cannot delete chapter while it is open in the reader.")
		}
		cleanupTemp(mangaId: mangaId, chapterId: chapterId)
		let permDir = permanentDirectory(mangaId: mangaId, chapterId: chapterId)
		if fileManager.fileExists(atPath: permDir.path) {
			try fileManager.removeItem(at: permDir)
		}
	}

	public func deleteManga(mangaId: Int64) throws {
		let mangaDir = offlineRootURL.appendingPathComponent(String(mangaId), isDirectory: true)
		if let children = try? fileManager.contentsOfDirectory(at: mangaDir, includingPropertiesForKeys: nil) {
			for child in children {
				if let chId = Int64(child.lastPathComponent), activeReaderChapterIds.contains(chId) {
					throw AppError.storage(message: "Cannot delete downloads while a chapter is open in the reader.")
				}
			}
		}
		if fileManager.fileExists(atPath: mangaDir.path) {
			try fileManager.removeItem(at: mangaDir)
		}
		let tempMangaDir = tempRootURL.appendingPathComponent(String(mangaId), isDirectory: true)
		if fileManager.fileExists(atPath: tempMangaDir.path) {
			try fileManager.removeItem(at: tempMangaDir)
		}
	}

	public func deleteAll() throws {
		guard activeReaderChapterIds.isEmpty else {
			throw AppError.storage(message: "Close the reader before deleting all offline downloads.")
		}
		if fileManager.fileExists(atPath: offlineRootURL.path) {
			try fileManager.removeItem(at: offlineRootURL)
		}
		if fileManager.fileExists(atPath: tempRootURL.path) {
			try fileManager.removeItem(at: tempRootURL)
		}
		try fileManager.createDirectory(at: offlineRootURL, withIntermediateDirectories: true)
		try fileManager.createDirectory(at: tempRootURL, withIntermediateDirectories: true)
	}

	public func calculateDownloadDirectoryBytes() -> Int64 {
		guard let enumerator = fileManager.enumerator(
			at: offlineRootURL,
			includingPropertiesForKeys: [.fileSizeKey],
			options: [.skipsHiddenFiles]
		) else {
			return 0
		}
		var total: Int64 = 0
		for case let fileURL as URL in enumerator {
			let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
			total += Int64(size)
		}
		return total
	}

	/// Audits permanent and temporary directories, removing orphan/incomplete folders
	/// without ever deleting valid completed downloads or chapters open in the reader.
	public func auditAndRepairIntegrity(
		completedKeys: Set<String>,
		activeOrPausedKeys: Set<String>
	) {
		// 1. Remove permanent chapter directories lacking a valid manifest or completed DB state
		if let mangaDirs = try? fileManager.contentsOfDirectory(
			at: offlineRootURL,
			includingPropertiesForKeys: nil,
			options: [.skipsHiddenFiles]
		) {
			for mangaDir in mangaDirs {
				guard let mangaId = Int64(mangaDir.lastPathComponent) else { continue }
				let chapterDirs = (try? fileManager.contentsOfDirectory(
					at: mangaDir,
					includingPropertiesForKeys: nil,
					options: [.skipsHiddenFiles]
				)) ?? []
				for chapterDir in chapterDirs {
					guard let chapterId = Int64(chapterDir.lastPathComponent) else { continue }
					if activeReaderChapterIds.contains(chapterId) { continue }
					let key = "\(mangaId):\(chapterId)"
					if !completedKeys.contains(key) || !isChapterCompleteAndValid(mangaId: mangaId, chapterId: chapterId) {
						try? fileManager.removeItem(at: chapterDir)
					}
				}
			}
		}

		// 2. Remove stale temporary directories not belonging to active/paused/queued jobs
		if let tempMangaDirs = try? fileManager.contentsOfDirectory(
			at: tempRootURL,
			includingPropertiesForKeys: nil,
			options: [.skipsHiddenFiles]
		) {
			for mangaDir in tempMangaDirs {
				guard let mangaId = Int64(mangaDir.lastPathComponent) else { continue }
				let chapterDirs = (try? fileManager.contentsOfDirectory(
					at: mangaDir,
					includingPropertiesForKeys: nil,
					options: [.skipsHiddenFiles]
				)) ?? []
				for chapterDir in chapterDirs {
					guard let chapterId = Int64(chapterDir.lastPathComponent) else { continue }
					let key = "\(mangaId):\(chapterId)"
					if !activeOrPausedKeys.contains(key) {
						try? fileManager.removeItem(at: chapterDir)
					}
				}
			}
		}
	}
}

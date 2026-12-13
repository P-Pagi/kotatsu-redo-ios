import CryptoKit
import Foundation
import GRDB
import UIKit
import KotatsuCore
import KotatsuDatabase
import KotatsuStorage

public enum ReaderContentKind: Equatable, Sendable {
	case manga
	case novel
}

public enum ReaderContentRouter {
	/// Determines whether a manga/book should open in `ReaderView` or `NovelReaderView`
	/// using persisted `content_type`, source metadata, and validated EPUB archive inspection.
	public static func detectContentKind(
		sourceName: String,
		url: String,
		persistedContentType: String? = nil
	) -> ReaderContentKind {
		if let persistedContentType {
			let upper = persistedContentType.uppercased()
			if upper == MangaContentType.epub.rawValue || upper == MangaContentType.novel.rawValue {
				return .novel
			}
		}
		if sourceName == "LOCAL_EPUB" {
			return .novel
		}
		let fileURL = url.hasPrefix("file://") ? URL(string: url) : URL(fileURLWithPath: url)
		if let fileURL, FileManager.default.fileExists(atPath: fileURL.path) {
			if let _ = try? EPUBArchiveReader(url: fileURL) {
				return .novel
			}
		}
		return .manga
	}
}

public actor EPUBImportService {
	private let storageManager: any LocalStorageManaging
	private let mangaStore: any MangaStoreProtocol
	private let chaptersStore: any ChaptersStoreProtocol
	private let favouritesStore: any FavouritesStoreProtocol
	private let database: MangaDatabase

	public init(
		storageManager: any LocalStorageManaging,
		mangaStore: any MangaStoreProtocol,
		chaptersStore: any ChaptersStoreProtocol,
		favouritesStore: any FavouritesStoreProtocol,
		database: MangaDatabase
	) {
		self.storageManager = storageManager
		self.mangaStore = mangaStore
		self.chaptersStore = chaptersStore
		self.favouritesStore = favouritesStore
		self.database = database
	}

	/// Validates and imports a local `.epub` file into offline storage and the library database.
	public func importEPUB(from sourceURL: URL) async throws -> Manga {
		let accessed = sourceURL.startAccessingSecurityScopedResource()
		defer {
			if accessed {
				sourceURL.stopAccessingSecurityScopedResource()
			}
		}

		try EPUBValidationService.validateArchiveFile(at: sourceURL)
		let session = try await EPUBBookSession(url: sourceURL)
		let doc = await session.document

		let epubDir = storageManager.mangaDirectoryURL.appendingPathComponent("epub", isDirectory: true)
		let coversDir = epubDir.appendingPathComponent("covers", isDirectory: true)
		try FileManager.default.createDirectory(at: epubDir, withIntermediateDirectories: true)
		try FileManager.default.createDirectory(at: coversDir, withIntermediateDirectories: true)

		let fileData = try Data(contentsOf: sourceURL, options: .mappedIfSafe)
		let mangaId = Self.deterministicId(for: doc.metadata, fileData: fileData, fileName: sourceURL.lastPathComponent)
		let destURL = epubDir.appendingPathComponent("\(mangaId).epub")

		if FileManager.default.fileExists(atPath: destURL.path) {
			try FileManager.default.removeItem(at: destURL)
		}
		try FileManager.default.copyItem(at: sourceURL, to: destURL)

		var extractedCoverURLString = ""
		if let coverImage = try? await session.loadCoverImage(),
		   let jpegData = coverImage.jpegData(compressionQuality: 0.85) {
			let coverURL = coversDir.appendingPathComponent("\(mangaId).jpg")
			try? jpegData.write(to: coverURL, options: .atomic)
			extractedCoverURLString = coverURL.absoluteString
		}

		let spineItems = doc.spineManifestItems
		let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
		let chapters: [MangaChapter] = spineItems.enumerated().map { idx, item in
			MangaChapter(
				id: Int64(idx),
				title: "Section \(idx + 1)",
				number: Float(idx + 1),
				volume: 0,
				url: item.href,
				scanlator: nil,
				uploadDate: nowMs,
				branch: nil,
				sourceName: "LOCAL_EPUB"
			)
		}

		let authorsSet: Set<String> = doc.metadata.author.map { [$0] } ?? []
		let manga = Manga(
			id: mangaId,
			title: doc.metadata.title,
			altTitles: [],
			url: destURL.path,
			publicUrl: destURL.absoluteString,
			rating: 0.0,
			contentRating: .safe,
			coverUrl: extractedCoverURLString.isEmpty ? nil : extractedCoverURLString,
			largeCoverUrl: extractedCoverURLString.isEmpty ? nil : extractedCoverURLString,
			tags: [],
			state: .finished,
			authors: authorsSet,
			chapters: chapters,
			sourceName: "LOCAL_EPUB"
		)

		try await mangaStore.upsertMangaWithTags(manga)
		try await chaptersStore.replaceDomainChapters(mangaId: mangaId, chapters: chapters)
		try database.write { db in
			try db.execute(
				sql: "UPDATE manga SET content_type = ? WHERE manga_id = ?",
				arguments: [MangaContentType.epub.rawValue, mangaId]
			)
		}

		// Ensure the imported book appears in the user's Library immediately
		let categories = try await favouritesStore.getCategories(includeHidden: false)
		let targetCategoryId = categories.first?.categoryId ?? 1
		try await favouritesStore.setCategories(mangaId: mangaId, categoryIds: [targetCategoryId])

		return manga
	}

	/// Deletes an imported EPUB file, its extracted cover, and its database records.
	public func deleteImportedEPUB(mangaId: Int64) async throws {
		let epubDir = storageManager.mangaDirectoryURL.appendingPathComponent("epub", isDirectory: true)
		let epubURL = epubDir.appendingPathComponent("\(mangaId).epub")
		let coverURL = epubDir.appendingPathComponent("covers", isDirectory: true).appendingPathComponent("\(mangaId).jpg")

		if FileManager.default.fileExists(atPath: epubURL.path) {
			try? FileManager.default.removeItem(at: epubURL)
		}
		if FileManager.default.fileExists(atPath: coverURL.path) {
			try? FileManager.default.removeItem(at: coverURL)
		}

		try await favouritesStore.setCategories(mangaId: mangaId, categoryIds: [])
		try database.write { db in
			try db.execute(sql: "DELETE FROM manga WHERE manga_id = ?", arguments: [mangaId])
		}
	}

	private static func deterministicId(for metadata: EPUBMetadata, fileData: Data, fileName: String) -> Int64 {
		let digest = SHA256.hash(data: fileData)
		var value: UInt64 = 0
		for byte in digest.prefix(8) {
			value = (value << 8) | UInt64(byte)
		}
		let masked = Int64(value & 0x7FFF_FFFF_FFFF_FFFF)
		if masked > 0 { return masked }
		return Int64(abs("\(metadata.title):\(fileName)".utf8.reduce(0) { $0 &* 31 &+ Int($1) })) + 1
	}
}

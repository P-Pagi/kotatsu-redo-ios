import Foundation
import UIKit

public actor EPUBBookSession {
	public let document: EPUBDocument
	private let reader: EPUBArchiveReader
	private var chapterCache: [Int: EPUBChapterContent] = [:]
	private var cacheOrder: [Int] = []
	private let maxCachedChapters = 5

	public init(url: URL, limits: EPUBValidationLimits = .default) async throws {
		let reader = try EPUBArchiveReader(url: url, limits: limits)
		let doc = try await Self.loadDocument(from: reader)
		self.reader = reader
		self.document = doc
	}

	public init(data: Data, limits: EPUBValidationLimits = .default) async throws {
		let reader = try EPUBArchiveReader(data: data, limits: limits)
		let doc = try await Self.loadDocument(from: reader)
		self.reader = reader
		self.document = doc
	}

	private static func loadDocument(from reader: EPUBArchiveReader) async throws -> EPUBDocument {
		guard await reader.containsEntry(at: "META-INF/container.xml") else {
			throw EPUBError.missingContainer
		}
		let containerData = try await reader.extractData(at: "META-INF/container.xml")
		let opfPath = try EPUBContainerParser.parseOPFPath(from: containerData)
		guard await reader.containsEntry(at: opfPath) else {
			throw EPUBError.missingOPF
		}
		let opfData = try await reader.extractData(at: opfPath)
		let parsed = try EPUBPackageParser.parse(data: opfData)

		// Resolve manifest hrefs relative to OPF directory
		var resolvedManifest: [String: EPUBManifestItem] = [:]
		for (id, item) in parsed.manifestById {
			if let resolved = try? EPUBResourceResolver.resolve(item.href, relativeTo: opfPath) {
				resolvedManifest[id] = EPUBManifestItem(
					id: item.id,
					href: resolved.path,
					mediaType: item.mediaType,
					properties: item.properties
				)
			}
		}

		var coverPath: String?
		if let coverHref = parsed.metadata.coverHref,
		   let resolvedCover = try? EPUBResourceResolver.resolve(coverHref, relativeTo: opfPath) {
			coverPath = resolvedCover.path
		}

		var toc: [EPUBTOCEntry] = []
		if let navHref = parsed.navHref,
		   let resolvedNav = try? EPUBResourceResolver.resolve(navHref, relativeTo: opfPath),
		   await reader.containsEntry(at: resolvedNav.path) {
			let navData = try await reader.extractData(at: resolvedNav.path)
			toc = (try? EPUBNavigationParser.parseNavXHTML(data: navData, navFilePath: resolvedNav.path)) ?? []
		}
		if toc.isEmpty, let ncxId = parsed.ncxId, let ncxItem = resolvedManifest[ncxId],
		   await reader.containsEntry(at: ncxItem.href) {
			let ncxData = try await reader.extractData(at: ncxItem.href)
			toc = (try? EPUBNavigationParser.parseNCX(data: ncxData, ncxFilePath: ncxItem.href)) ?? []
		}

		return EPUBDocument(
			version: parsed.version,
			opfPath: opfPath,
			rootDirectoryPath: EPUBResourceResolver.directoryPath(of: opfPath),
			metadata: parsed.metadata,
			manifestById: resolvedManifest,
			spine: parsed.spine,
			toc: toc,
			coverPath: coverPath
		)
	}

	public func loadChapter(atSpineIndex index: Int) async throws -> EPUBChapterContent {
		if let cached = chapterCache[index] {
			touchCache(index)
			return cached
		}

		let items = document.spineManifestItems
		guard items.indices.contains(index) else {
			throw EPUBError.resourceNotFound("spine[\(index)]")
		}
		let item = items[index]
		let data = try await reader.extractData(at: item.href)
		let parsed = try EPUBContentParser.parseChapter(data: data, spineIndex: index, chapterPath: item.href)

		chapterCache[index] = parsed
		touchCache(index)
		evictIfNeeded()
		return parsed
	}

	public func loadImage(at resourcePath: String) async throws -> UIImage? {
		let safe = try EPUBValidationService.sanitizeArchivePath(resourcePath)
		let data = try await reader.extractData(at: safe)
		return UIImage(data: data)
	}

	public func loadCoverImage() async throws -> UIImage? {
		guard let coverPath = document.coverPath else { return nil }
		return try await loadImage(at: coverPath)
	}

	private func touchCache(_ index: Int) {
		cacheOrder.removeAll { $0 == index }
		cacheOrder.append(index)
	}

	private func evictIfNeeded() {
		while cacheOrder.count > maxCachedChapters {
			let oldest = cacheOrder.removeFirst()
			chapterCache.removeValue(forKey: oldest)
		}
	}
}

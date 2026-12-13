import Foundation
import KotatsuCore

public final class JavaScriptMangaParser: MangaParserProtocol, @unchecked Sendable {
	public let source: AnyMangaSource
	public let domains: [String]
	public let sortOrders: Set<KotatsuCore.SortOrder>
	public let filterCapabilities: MangaListFilterCapabilities

	private let session: JavaScriptParserSession
	private let loaderContext: any MangaLoaderContextProtocol

	public init(
		manifestEntry: ParserManifestEntry,
		script: String,
		loaderContext: any MangaLoaderContextProtocol,
		sortOrders: Set<KotatsuCore.SortOrder> = [.updated, .popularity, .newest],
		filterCapabilities: MangaListFilterCapabilities = MangaListFilterCapabilities(),
		executionTimeoutSeconds: TimeInterval = 15.0
	) throws {
		self.source = AnyMangaSource(
			name: manifestEntry.name,
			title: manifestEntry.title,
			localeIdentifier: manifestEntry.localeIdentifier,
			contentType: manifestEntry.contentType
		)
		self.domains = manifestEntry.domains
		self.sortOrders = sortOrders
		self.filterCapabilities = filterCapabilities
		self.loaderContext = loaderContext
		self.session = try JavaScriptParserSession(
			sourceName: manifestEntry.name,
			script: script,
			loaderContext: loaderContext,
			executionTimeoutSeconds: executionTimeoutSeconds
		)
	}

	public func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga] {
		let domain = loaderContext.resolveDomain(for: source, defaultDomains: domains)
		let args: [Any] = [
			domain,
			offset,
			(order ?? .popularity).rawValue,
			filter?.query ?? "",
		]
		let raw = try await session.callFunction("getList", arguments: args, domain: domain)
		guard let items = raw as? [[String: Any]] else {
			throw AppError.parser(sourceName: source.name, message: "getList must return an array of manga objects")
		}
		return try items.map { try normalizeManga(from: $0) }
	}

	public func getDetails(manga: Manga) async throws -> Manga {
		let domain = loaderContext.resolveDomain(for: source, defaultDomains: domains)
		let args: [Any] = [
			domain,
			[
				"url": manga.url,
				"publicUrl": manga.publicUrl,
				"title": manga.title,
			],
		]
		let raw = try await session.callFunction("getDetails", arguments: args, domain: domain)
		guard let dict = raw as? [String: Any] else {
			throw AppError.parser(sourceName: source.name, message: "getDetails must return a manga object")
		}
		return try normalizeManga(from: dict, fallback: manga)
	}

	public func getPages(chapter: MangaChapter) async throws -> [MangaPage] {
		let domain = loaderContext.resolveDomain(for: source, defaultDomains: domains)
		let args: [Any] = [
			domain,
			[
				"url": chapter.url,
				"name": chapter.title ?? "",
			],
		]
		let raw = try await session.callFunction("getPages", arguments: args, domain: domain)
		guard let items = raw as? [[String: Any]] else {
			throw AppError.parser(sourceName: source.name, message: "getPages must return an array of page objects")
		}
		return try items.enumerated().map { idx, item in
			guard let url = item["url"] as? String, !url.isEmpty else {
				throw AppError.parser(sourceName: source.name, message: "Page at index \(idx) is missing 'url'")
			}
			let id = StableIDGenerator.generate(sourceName: source.name, urlOrKey: "\(chapter.id):\(idx):\(url)")
			return MangaPage(
				id: id,
				url: url,
				preview: item["preview"] as? String,
				sourceName: source.name
			)
		}
	}

	public func getPageUrl(page: MangaPage) async throws -> String {
		let domain = loaderContext.resolveDomain(for: source, defaultDomains: domains)
		let raw = try await session.callFunction(
			"getPageUrl",
			arguments: [domain, ["url": page.url]],
			domain: domain
		)
		if let urlString = raw as? String, !urlString.isEmpty {
			return urlString
		}
		return page.url
	}

	private func normalizeManga(from dict: [String: Any], fallback: Manga? = nil) throws -> Manga {
		guard let title = (dict["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
		      let url = (dict["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty else {
			throw AppError.parser(sourceName: source.name, message: "Manga entry missing required 'title' or 'url'")
		}

		let publicUrl = (dict["publicUrl"] as? String) ?? fallback?.publicUrl ?? url
		let id = fallback?.id ?? StableIDGenerator.generate(sourceName: source.name, urlOrKey: url)

		let stateRaw = (dict["state"] as? String)?.uppercased()
		let state = stateRaw.flatMap(MangaState.init(rawValue:)) ?? fallback?.state

		let rating = (dict["rating"] as? NSNumber)?.floatValue ?? fallback?.rating ?? -1
		let author = (dict["author"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
		let authors: Set<String> = author.map { $0.isEmpty ? [] : [$0] } ?? fallback?.authors ?? []

		let tagList = (dict["tags"] as? [[String: Any]]) ?? []
		let tags = Set(tagList.compactMap { t -> MangaTag? in
			guard let tTitle = t["title"] as? String, !tTitle.isEmpty else { return nil }
			let key = (t["key"] as? String) ?? tTitle.lowercased()
			let tagId = StableIDGenerator.generate(sourceName: source.name, urlOrKey: "tag:\(key)")
			return MangaTag(id: tagId, title: tTitle, key: key, sourceName: source.name)
		})

		let rawChapters = dict["chapters"] as? [[String: Any]]
		let chapters: [MangaChapter]? = try rawChapters?.enumerated().map { idx, ch in
			guard let chUrl = ch["url"] as? String, !chUrl.isEmpty else {
				throw AppError.parser(sourceName: source.name, message: "Chapter at index \(idx) missing 'url'")
			}
			let chId = StableIDGenerator.generate(sourceName: source.name, urlOrKey: chUrl)
			let number = (ch["number"] as? NSNumber)?.floatValue ?? Float(idx + 1)
			let volume = (ch["volume"] as? NSNumber)?.intValue ?? 0
			let uploadDate = (ch["uploadDate"] as? NSNumber)?.int64Value ?? 0
			return MangaChapter(
				id: chId,
				title: ch["title"] as? String,
				number: number,
				volume: volume,
				url: chUrl,
				scanlator: ch["scanlator"] as? String,
				uploadDate: uploadDate,
				branch: ch["branch"] as? String,
				sourceName: source.name
			)
		}

		return Manga(
			id: id,
			title: title,
			altTitles: fallback?.altTitles ?? [],
			url: url,
			publicUrl: publicUrl,
			rating: rating,
			contentRating: fallback?.contentRating ?? (source.isNsfw ? .adult : .safe),
			coverUrl: (dict["coverUrl"] as? String) ?? fallback?.coverUrl,
			largeCoverUrl: (dict["largeCoverUrl"] as? String) ?? fallback?.largeCoverUrl,
			tags: tags.isEmpty ? (fallback?.tags ?? []) : tags,
			state: state,
			authors: authors,
			description: (dict["description"] as? String) ?? fallback?.description,
			chapters: chapters ?? fallback?.chapters,
			sourceName: source.name
		)
	}
}

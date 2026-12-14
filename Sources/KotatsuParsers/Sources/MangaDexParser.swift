import Foundation
import KotatsuCore
import KotatsuNetwork

/// Native Swift port of `org.koitharu.kotatsu.parsers.site.all.MangaDex`
/// using the official MangaDex v5 REST API (`https://api.mangadex.org`).
public final class MangaDexParser: MangaParserProtocol, Sendable {
	public let source = AnyMangaSource(
		name: "MANGADEX",
		title: "MangaDex (ID)",
		localeIdentifier: "id",
		contentType: .manga,
		isNsfw: false
	)
	public let domains = ["mangadex.org"]
	public let sortOrders: Set<KotatsuCore.SortOrder> = [
		.popularity,
		.newest,
		.rating,
		.updated,
		.relevance,
	]
	public let filterCapabilities = MangaListFilterCapabilities(
		isSearchSupported: true,
		isSearchWithFiltersSupported: true,
		isMultipleTagsSupported: true,
		isTagsExclusionSupported: true,
		isOriginalLocaleSupported: true
	)

	private let loaderContext: any MangaLoaderContextProtocol
	private let apiBase = "https://api.mangadex.org"
	private let uploadsBase = "https://uploads.mangadex.org"
	private let pageSize = 24

	public init(loaderContext: any MangaLoaderContextProtocol) {
		self.loaderContext = loaderContext
	}

	private func activeDomain() -> String {
		loaderContext.resolveDomain(for: source, defaultDomains: domains)
	}

	public func getFilterOptions() async throws -> MangaListFilterOptions {
		let tags = try await fetchTags()
		return MangaListFilterOptions(
			availableTags: tags,
			availableStates: [.ongoing, .finished, .paused, .abandoned],
			availableContentTypes: [.manga, .manhwa, .manhua]
		)
	}

	public func getList(
		offset: Int,
		order: KotatsuCore.SortOrder?,
		filter: MangaListFilter?
	) async throws -> [Manga] {
		let domain = activeDomain()
		var queryItems: [URLQueryItem] = [
			URLQueryItem(name: "limit", value: "\(pageSize)"),
			URLQueryItem(name: "offset", value: "\(max(0, offset))"),
			URLQueryItem(name: "includes[]", value: "cover_art"),
			URLQueryItem(name: "includes[]", value: "author"),
			URLQueryItem(name: "includes[]", value: "artist"),
			URLQueryItem(name: "contentRating[]", value: "safe"),
			URLQueryItem(name: "contentRating[]", value: "suggestive"),
			URLQueryItem(name: "availableTranslatedLanguage[]", value: "id"),
			URLQueryItem(name: "hasAvailableChapters", value: "true"),
		]

		if let query = filter?.query?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
			queryItems.append(URLQueryItem(name: "title", value: query))
		}

		let resolvedOrder = order ?? .popularity
		switch resolvedOrder {
		case .popularity:
			queryItems.append(URLQueryItem(name: "order[followedCount]", value: "desc"))
		case .newest:
			queryItems.append(URLQueryItem(name: "order[createdAt]", value: "desc"))
		case .updated:
			queryItems.append(URLQueryItem(name: "order[latestUploadedChapter]", value: "desc"))
		case .rating:
			queryItems.append(URLQueryItem(name: "order[rating]", value: "desc"))
		case .relevance:
			queryItems.append(URLQueryItem(name: "order[relevance]", value: "desc"))
		default:
			queryItems.append(URLQueryItem(name: "order[followedCount]", value: "desc"))
		}

		if let filter {
			for tag in filter.tags {
				queryItems.append(URLQueryItem(name: "includedTags[]", value: tag.key))
			}
			for tag in filter.tagsExclude {
				queryItems.append(URLQueryItem(name: "excludedTags[]", value: tag.key))
			}
			for state in filter.states {
				switch state {
				case .ongoing: queryItems.append(URLQueryItem(name: "status[]", value: "ongoing"))
				case .finished: queryItems.append(URLQueryItem(name: "status[]", value: "completed"))
				case .paused: queryItems.append(URLQueryItem(name: "status[]", value: "hiatus"))
				case .abandoned: queryItems.append(URLQueryItem(name: "status[]", value: "cancelled"))
				default: break
				}
			}
			for contentType in filter.types {
				switch contentType {
				case .manga: queryItems.append(URLQueryItem(name: "originalLanguage[]", value: "ja"))
				case .manhwa: queryItems.append(URLQueryItem(name: "originalLanguage[]", value: "ko"))
				case .manhua: queryItems.append(URLQueryItem(name: "originalLanguage[]", value: "zh"))
				default: break
				}
			}
		}

		guard var components = URLComponents(string: "\(apiBase)/manga") else {
			throw AppError.parser(sourceName: source.name, message: "Invalid MangaDex list URL")
		}
		components.queryItems = queryItems
		guard let url = components.url else {
			throw AppError.parser(sourceName: source.name, message: "Failed to construct MangaDex URL")
		}

		let response = try await loaderContext.httpGet(url: url, headers: ["Accept": "application/json"], sourceName: source.name)
		let root = try parseJSONDictionary(response.data)
		guard let dataArray = root["data"] as? [[String: Any]] else {
			throw AppError.parser(sourceName: source.name, message: "Missing 'data' in MangaDex response")
		}

		return try dataArray.map { try parseManga($0, domain: domain) }
	}

	public func getDetails(manga: Manga) async throws -> Manga {
		let domain = activeDomain()
		let mangaUUID = extractUUID(from: manga.url)
		guard !mangaUUID.isEmpty else {
			throw AppError.parser(sourceName: source.name, message: "Invalid MangaDex manga ID")
		}

		guard let detailURL = URL(string: "\(apiBase)/manga/\(mangaUUID)?includes[]=cover_art&includes[]=author&includes[]=artist") else {
			throw AppError.parser(sourceName: source.name, message: "Invalid MangaDex detail URL")
		}
		let response = try await loaderContext.httpGet(url: detailURL, headers: ["Accept": "application/json"], sourceName: source.name)
		let root = try parseJSONDictionary(response.data)
		guard let dataObj = root["data"] as? [String: Any] else {
			throw AppError.parser(sourceName: source.name, message: "Missing 'data' in MangaDex details")
		}

		let parsed = try parseManga(dataObj, domain: domain)
		let chapters = try await fetchChapters(mangaUUID: mangaUUID)

		return Manga(
			id: manga.id,
			title: parsed.title,
			altTitles: parsed.altTitles,
			url: manga.url,
			publicUrl: parsed.publicUrl,
			rating: parsed.rating,
			contentRating: parsed.contentRating,
			coverUrl: parsed.coverUrl ?? manga.coverUrl,
			largeCoverUrl: parsed.largeCoverUrl ?? manga.largeCoverUrl,
			tags: parsed.tags.isEmpty ? manga.tags : parsed.tags,
			state: parsed.state ?? manga.state,
			authors: parsed.authors.isEmpty ? manga.authors : parsed.authors,
			description: parsed.description ?? manga.description,
			chapters: chapters,
			sourceName: source.name
		)
	}

	public func getPages(chapter: MangaChapter) async throws -> [MangaPage] {
		let chapterUUID = extractUUID(from: chapter.url)
		guard !chapterUUID.isEmpty,
		      let url = URL(string: "\(apiBase)/at-home/server/\(chapterUUID)") else {
			throw AppError.parser(sourceName: source.name, message: "Invalid MangaDex chapter URL")
		}

		let response = try await loaderContext.httpGet(url: url, headers: ["Accept": "application/json"], sourceName: source.name)
		let root = try parseJSONDictionary(response.data)
		guard let baseUrl = root["baseUrl"] as? String,
		      let chapterObj = root["chapter"] as? [String: Any],
		      let hash = chapterObj["hash"] as? String,
		      !baseUrl.isEmpty, !hash.isEmpty else {
			throw AppError.parser(sourceName: source.name, message: "Missing MangaDex@Home server data")
		}

		let dataFiles = chapterObj["data"] as? [String] ?? []
		let saverFiles = chapterObj["dataSaver"] as? [String] ?? []
		let useSaver = dataFiles.isEmpty && !saverFiles.isEmpty
		let files = useSaver ? saverFiles : dataFiles
		let quality = useSaver ? "data-saver" : "data"

		let cleanBase = baseUrl.hasSuffix("/") ? String(baseUrl.dropLast()) : baseUrl
		return files.map { fileName in
			let imageUrl = "\(cleanBase)/\(quality)/\(hash)/\(fileName)"
			return MangaPage(
				id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: imageUrl),
				url: imageUrl,
				preview: nil,
				sourceName: source.name
			)
		}
	}

	// MARK: - Helpers

	private func fetchChapters(mangaUUID: String) async throws -> [MangaChapter] {
		var chapters: [MangaChapter] = []
		var seenIds = Set<String>()
		var offset = 0
		let limit = 500
		var total = Int.max
		var pageGuard = 0

		while offset < total && pageGuard < 20 {
			pageGuard += 1
			guard var components = URLComponents(string: "\(apiBase)/manga/\(mangaUUID)/feed") else {
				break
			}
			components.queryItems = [
				URLQueryItem(name: "limit", value: "\(limit)"),
				URLQueryItem(name: "offset", value: "\(offset)"),
				URLQueryItem(name: "translatedLanguage[]", value: "id"),
				URLQueryItem(name: "order[volume]", value: "asc"),
				URLQueryItem(name: "order[chapter]", value: "asc"),
				URLQueryItem(name: "includes[]", value: "scanlation_group"),
				URLQueryItem(name: "contentRating[]", value: "safe"),
				URLQueryItem(name: "contentRating[]", value: "suggestive"),
			]
			guard let url = components.url else { break }

			let response = try await loaderContext.httpGet(url: url, headers: ["Accept": "application/json"], sourceName: source.name)
			let root = try parseJSONDictionary(response.data)
			guard let dataArray = root["data"] as? [[String: Any]] else { break }
			total = (root["total"] as? NSNumber)?.intValue ?? dataArray.count

			for item in dataArray {
				guard let chapterId = item["id"] as? String,
				      !chapterId.isEmpty,
				      seenIds.insert(chapterId).inserted,
				      let attrs = item["attributes"] as? [String: Any] else { continue }

				// Skip external-only chapters with 0 hosted pages
				if let externalUrl = attrs["externalUrl"] as? String, !externalUrl.isEmpty,
				   ((attrs["pages"] as? NSNumber)?.intValue ?? 0) == 0 {
					continue
				}

				let numStr = attrs["chapter"] as? String
				let number = numStr.flatMap { Float($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
				let volStr = attrs["volume"] as? String
				let volume = volStr.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
				let rawTitle = (attrs["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
				let title = (rawTitle?.isEmpty == false) ? rawTitle : nil
				let lang = (attrs["translatedLanguage"] as? String)?.uppercased()
				let scanlator = extractScanlator(from: item["relationships"] as? [[String: Any]])
				let branch = [lang, scanlator].compactMap { $0 }.joined(separator: " • ")
				let publishMs = parseISODateMs(attrs["publishAt"] as? String)

				chapters.append(
					MangaChapter(
						id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: chapterId),
						title: title,
						number: number,
						volume: volume,
						url: "/chapter/\(chapterId)",
						scanlator: scanlator,
						uploadDate: publishMs,
						branch: branch.isEmpty ? nil : branch,
						sourceName: source.name
					)
				)
			}

			if dataArray.isEmpty { break }
			offset += dataArray.count
		}

		return chapters
	}

	private func fetchTags() async throws -> Set<MangaTag> {
		guard let url = URL(string: "\(apiBase)/manga/tag") else { return [] }
		let response = try await loaderContext.httpGet(url: url, headers: ["Accept": "application/json"], sourceName: source.name)
		let root = try parseJSONDictionary(response.data)
		guard let dataArray = root["data"] as? [[String: Any]] else { return [] }

		var tags: Set<MangaTag> = []
		for item in dataArray {
			guard let id = item["id"] as? String,
			      let attrs = item["attributes"] as? [String: Any],
			      let nameDict = attrs["name"] as? [String: Any],
			      let name = localizedString(from: nameDict), !name.isEmpty else { continue }
			tags.insert(
				MangaTag(
					id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: id),
					title: name,
					key: id,
					sourceName: source.name
				)
			)
		}
		return tags
	}

	private func parseManga(_ item: [String: Any], domain: String) throws -> Manga {
		guard let id = item["id"] as? String, !id.isEmpty,
		      let attrs = item["attributes"] as? [String: Any] else {
			throw AppError.parser(sourceName: source.name, message: "Malformed MangaDex manga object")
		}

		let titleDict = attrs["title"] as? [String: Any] ?? [:]
		let title = localizedString(from: titleDict) ?? "Untitled"

		var altTitles: Set<String> = []
		if let alts = attrs["altTitles"] as? [[String: Any]] {
			for alt in alts {
				if let str = localizedString(from: alt), !str.isEmpty, str != title {
					altTitles.insert(str)
				}
			}
		}

		let descDict = attrs["description"] as? [String: Any] ?? [:]
		let description = localizedString(from: descDict)

		let statusStr = attrs["status"] as? String
		let state: MangaState?
		switch statusStr {
		case "ongoing": state = .ongoing
		case "completed": state = .finished
		case "hiatus": state = .paused
		case "cancelled": state = .abandoned
		default: state = nil
		}

		var tags: Set<MangaTag> = []
		if let tagItems = attrs["tags"] as? [[String: Any]] {
			for tagObj in tagItems {
				if let tid = tagObj["id"] as? String,
				   let tAttrs = tagObj["attributes"] as? [String: Any],
				   let tNameDict = tAttrs["name"] as? [String: Any],
				   let tName = localizedString(from: tNameDict) {
					tags.insert(
						MangaTag(
							id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: tid),
							title: tName,
							key: tid,
							sourceName: source.name
						)
					)
				}
			}
		}

		let relationships = item["relationships"] as? [[String: Any]] ?? []
		var coverFile: String?
		var authors: Set<String> = []
		for rel in relationships {
			let type = rel["type"] as? String
			let rAttrs = rel["attributes"] as? [String: Any]
			if type == "cover_art", let fileName = rAttrs?["fileName"] as? String, !fileName.isEmpty {
				coverFile = fileName
			} else if (type == "author" || type == "artist"), let name = rAttrs?["name"] as? String, !name.isEmpty {
				authors.insert(name)
			}
		}

		let coverUrl = coverFile.map { "\(uploadsBase)/covers/\(id)/\($0).512.jpg" }
		let largeCoverUrl = coverFile.map { "\(uploadsBase)/covers/\(id)/\($0)" }

		return Manga(
			id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: id),
			title: title,
			altTitles: altTitles,
			url: "/manga/\(id)",
			publicUrl: "https://\(domain)/title/\(id)",
			rating: -1,
			contentRating: nil,
			coverUrl: coverUrl,
			largeCoverUrl: largeCoverUrl,
			tags: tags,
			state: state,
			authors: authors,
			description: description,
			chapters: nil,
			sourceName: source.name
		)
	}

	private func localizedString(from dict: [String: Any]) -> String? {
		for key in ["en", "id", "ja-ro", "ko-ro", "zh-ro"] {
			if let val = dict[key] as? String, !val.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
				return val.trimmingCharacters(in: .whitespacesAndNewlines)
			}
		}
		return dict.values.compactMap { $0 as? String }.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
	}

	private func extractScanlator(from relationships: [[String: Any]]?) -> String? {
		guard let relationships else { return nil }
		for rel in relationships where rel["type"] as? String == "scanlation_group" {
			if let name = (rel["attributes"] as? [String: Any])?["name"] as? String, !name.isEmpty {
				return name
			}
		}
		return nil
	}

	private func extractUUID(from urlOrPath: String) -> String {
		urlOrPath.split(separator: "/").last.map(String.init) ?? urlOrPath
	}

	private func parseJSONDictionary(_ data: Data) throws -> [String: Any] {
		do {
			guard let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
				throw AppError.parser(sourceName: source.name, message: "Expected JSON object")
			}
			return dict
		} catch let appError as AppError {
			throw appError
		} catch {
			throw AppError.parser(sourceName: source.name, message: "JSON decode failed: \(error.localizedDescription)")
		}
	}

	private func parseISODateMs(_ value: String?) -> Int64 {
		guard let value, !value.isEmpty else { return 0 }
		let formatter = ISO8601DateFormatter()
		formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		if let date = formatter.date(from: value) {
			return Int64(date.timeIntervalSince1970 * 1000)
		}
		formatter.formatOptions = [.withInternetDateTime]
		if let date = formatter.date(from: value) {
			return Int64(date.timeIntervalSince1970 * 1000)
		}
		return 0
	}
}

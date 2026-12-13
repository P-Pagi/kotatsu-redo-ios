import Foundation
import KotatsuCore
import KotatsuNetwork

/// Native Swift port of `org.koitharu.kotatsu.parsers.site.id.Shinigami`
/// from `Kotatsu-Redo/kotatsu-parsers-redo` (`Shinigami.kt`).
public final class ShinigamiParser: MangaParserProtocol, Sendable {
	public let source = AnyMangaSource(
		name: "SHINIGAMI",
		title: "Shinigami",
		localeIdentifier: "id",
		contentType: .manga,
		isNsfw: false
	)
	public let domains = ["s1.shinigami.mx"]
	public let sortOrders: Set<KotatsuCore.SortOrder> = [
		.popularity,
		.popularityAsc,
		.newest,
		.newestAsc,
		.rating,
	]
	public let filterCapabilities = MangaListFilterCapabilities(
		isSearchSupported: true,
		isSearchWithFiltersSupported: true,
		isMultipleTagsSupported: true,
		isTagsExclusionSupported: true,
		isAuthorSearchSupported: true
	)

	private let loaderContext: any MangaLoaderContextProtocol
	private let apiBase = "https://api.shinigami.io/v1"
	private let cdnFallback = "https://cdn.shinigami.gg"
	private let pageSize = 24

	public init(loaderContext: any MangaLoaderContextProtocol) {
		self.loaderContext = loaderContext
	}

	private func activeDomain() -> String {
		loaderContext.resolveDomain(for: source, defaultDomains: domains)
	}

	private func requestHeaders(domain: String) -> [String: String] {
		[
			"Referer": "https://\(domain)/",
			"Sec-Fetch-Dest": "empty",
		]
	}

	public func getFilterOptions() async throws -> MangaListFilterOptions {
		let tags = try await fetchTags()
		return MangaListFilterOptions(
			availableTags: tags,
			availableStates: [.ongoing, .finished, .paused],
			availableContentTypes: [.manga, .manhwa, .manhua]
		)
	}

	public func getList(
		offset: Int,
		order: KotatsuCore.SortOrder?,
		filter: MangaListFilter?
	) async throws -> [Manga] {
		let domain = activeDomain()
		let resolvedOrder = order ?? .popularity

		let sortParam: String
		switch resolvedOrder {
		case .popularity, .popularityAsc:
			sortParam = "popularity"
		case .rating:
			sortParam = "rating"
		default:
			sortParam = "latest"
		}

		let sortOrderParam: String
		switch resolvedOrder {
		case .popularityAsc, .newestAsc:
			sortOrderParam = "asc"
		default:
			sortOrderParam = "desc"
		}

		var queryItems: [URLQueryItem] = [
			URLQueryItem(name: "offset", value: "\(max(0, offset))"),
			URLQueryItem(name: "limit", value: "\(pageSize)"),
			URLQueryItem(name: "sort", value: sortParam),
			URLQueryItem(name: "sort_order", value: sortOrderParam),
		]

		if let filter {
			if filter.states.count == 1, let state = filter.states.first {
				let mappedState: String
				switch state {
				case .finished: mappedState = "completed"
				case .ongoing: mappedState = "ongoing"
				case .paused: mappedState = "hiatus"
				default: mappedState = ""
				}
				if !mappedState.isEmpty {
					queryItems.append(URLQueryItem(name: "status", value: mappedState))
				}
			}

			for contentType in filter.types {
				let mappedFormat: String
				switch contentType {
				case .manga: mappedFormat = "manga"
				case .manhua: mappedFormat = "manhua"
				case .manhwa: mappedFormat = "manhwa"
				default: mappedFormat = ""
				}
				if !mappedFormat.isEmpty {
					queryItems.append(URLQueryItem(name: "format", value: mappedFormat))
				}
			}

			if !filter.tags.isEmpty {
				let keys = filter.tags.map(\.key).sorted().joined(separator: ",")
				queryItems.append(URLQueryItem(name: "genre", value: keys))
			}

			if !filter.tagsExclude.isEmpty {
				let keys = filter.tagsExclude.map(\.key).sorted().joined(separator: ",")
				queryItems.append(URLQueryItem(name: "genre_exclude", value: keys))
			}

			if let author = filter.author, !author.isEmpty {
				queryItems.append(URLQueryItem(name: "author", value: author))
			}

			if let query = filter.query, !query.isEmpty {
				queryItems.append(URLQueryItem(name: "q", value: query))
			}
		}

		guard var components = URLComponents(string: "\(apiBase)/manga/list") else {
			throw AppError.parser(sourceName: source.name, message: "Invalid list URL")
		}
		components.queryItems = queryItems
		guard let url = components.url else {
			throw AppError.parser(sourceName: source.name, message: "Failed to build list URL")
		}

		let response = try await loaderContext.httpGet(url: url, headers: requestHeaders(domain: domain), sourceName: source.name)
		let root = try parseJSONDictionary(response.data)
		guard let dataArray = root["data"] as? [[String: Any]] else {
			throw AppError.parser(sourceName: source.name, message: "Missing 'data' array in Shinigami list response")
		}

		return try dataArray.map { jo in
			try parseMangaSummary(jo, domain: domain)
		}
	}

	public func getDetails(manga: Manga) async throws -> Manga {
		let domain = activeDomain()
		let path = manga.url.hasPrefix("/") ? manga.url : "/\(manga.url)"
		guard let url = URL(string: "\(apiBase)\(path)") else {
			throw AppError.parser(sourceName: source.name, message: "Invalid details URL")
		}

		let response = try await loaderContext.httpGet(url: url, headers: requestHeaders(domain: domain), sourceName: source.name)
		let root = try parseJSONDictionary(response.data)
		guard let jo = root["data"] as? [String: Any],
		      let id = jo["manga_id"] as? String, !id.isEmpty else {
			throw AppError.parser(sourceName: source.name, message: "Missing 'data.manga_id' in Shinigami details response")
		}

		let parsed = try parseMangaSummary(jo, domain: domain)
		let chapters = try await getChapters(mangaId: id, domain: domain)

		return Manga(
			id: manga.id,
			title: parsed.title,
			altTitles: parsed.altTitles,
			url: parsed.url,
			publicUrl: parsed.publicUrl,
			rating: parsed.rating,
			contentRating: parsed.contentRating,
			coverUrl: parsed.coverUrl,
			largeCoverUrl: parsed.largeCoverUrl,
			tags: parsed.tags.isEmpty ? manga.tags : parsed.tags,
			state: parsed.state,
			authors: parsed.authors.isEmpty ? manga.authors : parsed.authors,
			description: parsed.description,
			chapters: chapters,
			sourceName: source.name
		)
	}

	public func getPages(chapter: MangaChapter) async throws -> [MangaPage] {
		let domain = activeDomain()
		let path = chapter.url.hasPrefix("/") ? String(chapter.url.dropFirst()) : chapter.url
		guard let url = URL(string: "\(apiBase)/\(path)") else {
			throw AppError.parser(sourceName: source.name, message: "Invalid pages URL")
		}

		let response = try await loaderContext.httpGet(url: url, headers: requestHeaders(domain: domain), sourceName: source.name)
		let root = try parseJSONDictionary(response.data)
		guard let data = root["data"] as? [String: Any],
		      let chapterData = data["chapter"] as? [String: Any],
		      let basePath = chapterData["path"] as? String,
		      let images = chapterData["data"] as? [String] else {
			throw AppError.parser(sourceName: source.name, message: "Malformed chapter page payload")
		}

		let rawBase = (data["base_url_low"] as? String).flatMap { $0.isEmpty ? nil : $0 }
			?? (data["base_url"] as? String).flatMap { $0.isEmpty ? nil : $0 }
			?? cdnFallback
		let baseUrl = rawBase.hasSuffix("/") ? String(rawBase.dropLast()) : rawBase

		return try images.enumerated().map { idx, imgExt in
			let imageUrl = "\(baseUrl)\(basePath)\(imgExt)"
			guard let validated = URL(string: imageUrl),
			      let scheme = validated.scheme?.lowercased(),
			      scheme == "http" || scheme == "https" else {
				throw AppError.parser(sourceName: source.name, message: "Invalid page image URL at index \(idx)")
			}
			let id = StableIDGenerator.generate(sourceName: source.name, urlOrKey: imageUrl)
			return MangaPage(
				id: id,
				url: imageUrl,
				preview: nil,
				sourceName: source.name
			)
		}
	}

	// MARK: - Private Helpers

	private func getChapters(mangaId: String, domain: String) async throws -> [MangaChapter] {
		var chapters: [MangaChapter] = []
		var seenChapterIds = Set<String>()
		var cursor: String?
		var hasNext = false
		var pageCount = 0
		let maxPages = 100

		repeat {
			pageCount += 1
			var queryItems: [URLQueryItem] = [
				URLQueryItem(name: "limit", value: "100"),
				URLQueryItem(name: "sort", value: "chapter_number"),
				URLQueryItem(name: "sort_order", value: "asc"),
			]
			if let cursor, !cursor.isEmpty {
				queryItems.append(URLQueryItem(name: "cursor", value: cursor))
			}

			guard var components = URLComponents(string: "\(apiBase)/chapter/\(mangaId)/list") else {
				throw AppError.parser(sourceName: source.name, message: "Invalid chapter list URL")
			}
			components.queryItems = queryItems
			guard let url = components.url else {
				throw AppError.parser(sourceName: source.name, message: "Failed to build chapter list URL")
			}

			let response = try await loaderContext.httpGet(url: url, headers: requestHeaders(domain: domain), sourceName: source.name)
			let root = try parseJSONDictionary(response.data)
			guard let dataArray = root["data"] as? [[String: Any]] else {
				throw AppError.parser(sourceName: source.name, message: "Missing 'data' array in Shinigami chapters response")
			}

			for jo in dataArray {
				guard let chapterId = jo["chapter_id"] as? String,
				      !chapterId.isEmpty,
				      seenChapterIds.insert(chapterId).inserted else { continue }
				let rawTitle = (jo["chapter_title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
				let title = (rawTitle?.isEmpty == false) ? rawTitle : nil
				let number: Float = (jo["chapter_number"] as? NSNumber)?.floatValue
					?? (jo["chapter_number"] as? String).flatMap { Float($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
					?? 0
				let releaseDateMs = parseISODateMs(jo["release_date"] as? String)

				chapters.append(
					MangaChapter(
						id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: chapterId),
						title: title,
						number: number,
						volume: 0,
						url: "chapter/detail/\(chapterId)",
						scanlator: nil,
						uploadDate: releaseDateMs,
						branch: nil,
						sourceName: source.name
					)
				)
			}

			let meta = root["meta"] as? [String: Any]
			let nextCursor = meta?["next_cursor"] as? String
			let metaHasNext = (meta?["has_next"] as? Bool) ?? false
			cursor = nextCursor
			hasNext = metaHasNext && !(nextCursor?.isEmpty ?? true) && !dataArray.isEmpty && pageCount < maxPages
		} while hasNext

		return chapters
	}

	private func fetchTags() async throws -> Set<MangaTag> {
		let domain = activeDomain()
		guard let url = URL(string: "\(apiBase)/taxonomy/list?type=genre&limit=100") else {
			throw AppError.parser(sourceName: source.name, message: "Invalid taxonomy URL")
		}
		let response = try await loaderContext.httpGet(url: url, headers: requestHeaders(domain: domain), sourceName: source.name)
		let root = try parseJSONDictionary(response.data)
		guard let dataArray = root["data"] as? [[String: Any]] else {
			return []
		}

		var tags: Set<MangaTag> = []
		for item in dataArray {
			guard let slug = item["slug"] as? String, !slug.isEmpty,
			      let name = item["name"] as? String, !name.isEmpty else {
				continue
			}
			let id = StableIDGenerator.generate(sourceName: source.name, urlOrKey: slug)
			tags.insert(MangaTag(id: id, title: name.capitalized, key: slug, sourceName: source.name))
		}
		return tags
	}

	private func parseMangaSummary(_ jo: [String: Any], domain: String) throws -> Manga {
		guard let id = jo["manga_id"] as? String, !id.isEmpty,
		      let title = jo["title"] as? String, !title.isEmpty else {
			throw AppError.parser(sourceName: source.name, message: "Manga entry missing required 'manga_id' or 'title'")
		}

		let altTitles: Set<String>
		if let rawAlt = jo["alternative_title"] as? String {
			altTitles = Set(
				rawAlt.split(separator: "|")
					.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
					.filter { !$0.isEmpty }
			)
		} else {
			altTitles = []
		}

		let taxonomy = jo["taxonomy"] as? [String: Any]
		let authorArray = taxonomy?["Author"] as? [[String: Any]] ?? []
		let authors = Set(authorArray.compactMap { $0["name"] as? String })

		let genreArray = taxonomy?["Genre"] as? [[String: Any]] ?? []
		let formatArray = taxonomy?["Format"] as? [[String: Any]] ?? []
		let tags = Set((genreArray + formatArray).compactMap { item -> MangaTag? in
			guard let slug = item["slug"] as? String, !slug.isEmpty,
			      let name = item["name"] as? String, !name.isEmpty else {
				return nil
			}
			return MangaTag(
				id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: slug),
				title: name.capitalized,
				key: slug,
				sourceName: source.name
			)
		})

		let statusInt = (jo["status"] as? NSNumber)?.intValue ?? 0
		let state: MangaState?
		switch statusInt {
		case 1: state = .ongoing
		case 2: state = .finished
		case 3: state = .paused
		default: state = nil
		}

		let coverUrl = (jo["cover_image_url"] as? String).flatMap { $0.isEmpty ? nil : $0 }
		let largeCoverUrl = (jo["cover_portrait_url"] as? String).flatMap { $0.isEmpty ? nil : $0 }
		let description = (jo["description"] as? String).flatMap { $0.isEmpty ? nil : $0 }

		return Manga(
			id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: id),
			title: title,
			altTitles: altTitles,
			url: "/manga/detail/\(id)",
			publicUrl: "https://\(domain)/series/\(id)",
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

	private func parseJSONDictionary(_ data: Data) throws -> [String: Any] {
		do {
			let raw = try JSONSerialization.jsonObject(with: data, options: [])
			guard let dict = raw as? [String: Any] else {
				throw AppError.parser(sourceName: source.name, message: "Expected top-level JSON object")
			}
			return dict
		} catch let appError as AppError {
			throw appError
		} catch {
			throw AppError.parser(sourceName: source.name, message: "Invalid JSON: \(error.localizedDescription)")
		}
	}

	private func parseISODateMs(_ value: String?) -> Int64 {
		guard let value, !value.isEmpty else { return 0 }
		let formatter = ISO8601DateFormatter()
		formatter.formatOptions = [.withInternetDateTime]
		if let date = formatter.date(from: value) {
			return Int64(date.timeIntervalSince1970 * 1000)
		}
		return 0
	}
}

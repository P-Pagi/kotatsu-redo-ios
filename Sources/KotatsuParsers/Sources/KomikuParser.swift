import Foundation
import KotatsuCore
import KotatsuNetwork

/// Native Swift port of `org.koitharu.kotatsu.parsers.site.id.Komiku`
/// using `HTMLDocument` (`SwiftSoup`).
public final class KomikuParser: MangaParserProtocol, Sendable {
	public let source = AnyMangaSource(
		name: "KOMIKU",
		title: "Komiku",
		localeIdentifier: "id",
		contentType: .manga,
		isNsfw: false
	)
	public let domains = ["komiku.org", "komiku.id"]
	public let sortOrders: Set<KotatsuCore.SortOrder> = [
		.popularity,
		.updated,
		.newest,
	]
	public let filterCapabilities = MangaListFilterCapabilities(
		isSearchSupported: true,
		isSearchWithFiltersSupported: true
	)

	private let loaderContext: any MangaLoaderContextProtocol

	public init(loaderContext: any MangaLoaderContextProtocol) {
		self.loaderContext = loaderContext
	}

	private func activeDomain() -> String {
		loaderContext.resolveDomain(for: source, defaultDomains: domains)
	}

	private func baseURL(domain: String) -> String {
		"https://\(domain)"
	}

	private func apiBaseURL(domain: String) -> String {
		domain.hasPrefix("api.") ? "https://\(domain)" : "https://api.\(domain)"
	}

	private func headers(domain: String) -> [String: String] {
		["Referer": "https://\(domain)/"]
	}

	public func getList(
		offset: Int,
		order: KotatsuCore.SortOrder?,
		filter: MangaListFilter?
	) async throws -> [Manga] {
		let domain = activeDomain()
		let base = baseURL(domain: domain)
		let apiBase = apiBaseURL(domain: domain)
		let page = max(1, (offset / 20) + 1)

		var queryItems: [URLQueryItem] = []
		if let query = filter?.query?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
			queryItems.append(URLQueryItem(name: "post_type", value: "manga"))
			queryItems.append(URLQueryItem(name: "s", value: query))
		} else {
			switch order ?? .popularity {
			case .popularity:
				queryItems.append(URLQueryItem(name: "orderby", value: "meta_value_num"))
			case .newest:
				queryItems.append(URLQueryItem(name: "orderby", value: "date"))
			default:
				queryItems.append(URLQueryItem(name: "orderby", value: "modified"))
			}
			if let contentType = filter?.types.first {
				switch contentType {
				case .manga: queryItems.append(URLQueryItem(name: "tipe", value: "manga"))
				case .manhwa: queryItems.append(URLQueryItem(name: "tipe", value: "manhwa"))
				case .manhua: queryItems.append(URLQueryItem(name: "tipe", value: "manhua"))
				default: break
				}
			}
		}

		let path = page > 1 ? "/manga/page/\(page)/" : "/manga/"
		guard var components = URLComponents(string: "\(apiBase)\(path)") else {
			throw AppError.parser(sourceName: source.name, message: "Invalid Komiku list URL")
		}
		if !queryItems.isEmpty {
			components.queryItems = queryItems
		}
		guard let url = components.url else {
			throw AppError.parser(sourceName: source.name, message: "Failed to build Komiku URL")
		}

		let response = try await loaderContext.httpGet(url: url, headers: headers(domain: domain), sourceName: source.name)
		let html = String(data: response.data, encoding: .utf8) ?? ""
		let doc = try HTMLDocument.parse(html: html, baseURL: base)

		let cards = try doc.select("div.bge")
		var results: [Manga] = []
		var seen = Set<String>()

		for card in cards {
			guard let link = try card.selectFirst("div.kan a") ?? card.selectFirst("a") else { continue }
			let rawHref = link.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
			guard !rawHref.isEmpty else { continue }
			let fullUrl = URLResolver.resolve(rawHref, against: base)
			guard seen.insert(fullUrl).inserted else { continue }

			let titleEl = try card.selectFirst("div.kan h3") ?? link
			let title = titleEl.text().trimmingCharacters(in: .whitespacesAndNewlines)
			guard !title.isEmpty else { continue }

			let imgEl = try card.selectFirst("div.bgei img") ?? card.selectFirst("img")
			let rawCover = imgEl?.attr("data-src").isEmpty == false ? imgEl?.attr("data-src") : imgEl?.attr("src")
			let coverUrl = rawCover.map { URLResolver.resolve($0, against: base) }

			results.append(
				Manga(
					id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: fullUrl),
					title: title,
					altTitles: [],
					url: fullUrl,
					publicUrl: fullUrl,
					rating: -1,
					contentRating: nil,
					coverUrl: coverUrl,
					largeCoverUrl: coverUrl,
					tags: [],
					state: nil,
					authors: [],
					description: nil,
					chapters: nil,
					sourceName: source.name
				)
			)
		}

		return results
	}

	public func getDetails(manga: Manga) async throws -> Manga {
		let domain = activeDomain()
		let base = baseURL(domain: domain)
		let fullUrl = URLResolver.resolve(manga.url, against: base)
		guard let url = URL(string: fullUrl) else {
			throw AppError.parser(sourceName: source.name, message: "Invalid Komiku detail URL")
		}

		let response = try await loaderContext.httpGet(url: url, headers: headers(domain: domain), sourceName: source.name)
		let html = String(data: response.data, encoding: .utf8) ?? ""
		let doc = try HTMLDocument.parse(html: html, baseURL: base)

		let title = (try doc.selectFirst("#Judul h1")?.text().trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
			$0.isEmpty ? nil : $0
		} ?? manga.title
		let description = (try doc.selectFirst("p.desc")?.text().trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
			$0.isEmpty ? nil : $0
		} ?? manga.description
		let imgEl = try doc.selectFirst("div.ims img")
		let rawCover = imgEl?.attr("data-src").isEmpty == false ? imgEl?.attr("data-src") : imgEl?.attr("src")
		let coverUrl = rawCover.map { URLResolver.resolve($0, against: base) } ?? manga.coverUrl

		var tags: Set<MangaTag> = []
		for el in try doc.select("ul.genre li a") {
			let name = el.text().trimmingCharacters(in: .whitespacesAndNewlines)
			guard !name.isEmpty else { continue }
			tags.insert(
				MangaTag(
					id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: name.lowercased()),
					title: name,
					key: name.lowercased(),
					sourceName: source.name
				)
			)
		}

		let chapterLinks = try doc.select("table#Daftar_Chapter td.judulseries a")
		let orderedLinks = chapterLinks.reversed()
		var chapters: [MangaChapter] = []
		var seenUrls = Set<String>()

		for (idx, el) in orderedLinks.enumerated() {
			let href = el.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
			guard !href.isEmpty else { continue }
			let chUrl = URLResolver.resolve(href, against: base)
			guard seenUrls.insert(chUrl).inserted else { continue }
			let label = el.text().trimmingCharacters(in: .whitespacesAndNewlines)
			let number = parseChapterNumber(from: label) ?? Float(idx + 1)

			chapters.append(
				MangaChapter(
					id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: chUrl),
					title: label.isEmpty ? nil : label,
					number: number,
					volume: 0,
					url: chUrl,
					scanlator: nil,
					uploadDate: 0,
					branch: nil,
					sourceName: source.name
				)
			)
		}

		return Manga(
			id: manga.id,
			title: title,
			altTitles: manga.altTitles,
			url: manga.url,
			publicUrl: fullUrl,
			rating: manga.rating,
			contentRating: manga.contentRating,
			coverUrl: coverUrl,
			largeCoverUrl: coverUrl,
			tags: tags.isEmpty ? manga.tags : tags,
			state: manga.state,
			authors: manga.authors,
			description: description,
			chapters: chapters,
			sourceName: source.name
		)
	}

	public func getPages(chapter: MangaChapter) async throws -> [MangaPage] {
		let domain = activeDomain()
		let base = baseURL(domain: domain)
		let fullUrl = URLResolver.resolve(chapter.url, against: base)
		guard let url = URL(string: fullUrl) else {
			throw AppError.parser(sourceName: source.name, message: "Invalid Komiku chapter URL")
		}

		let response = try await loaderContext.httpGet(url: url, headers: headers(domain: domain), sourceName: source.name)
		let html = String(data: response.data, encoding: .utf8) ?? ""
		let doc = try HTMLDocument.parse(html: html, baseURL: base)

		let images = try doc.select("#Baca_Komik img")
		return images.compactMap { img in
			let raw = img.attr("data-src").isEmpty ? img.attr("src") : img.attr("data-src")
			let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
			guard !trimmed.isEmpty else { return nil }
			let resolved = URLResolver.resolve(trimmed, against: base)
			return MangaPage(
				id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: resolved),
				url: resolved,
				preview: nil,
				sourceName: source.name
			)
		}
	}

	private func parseChapterNumber(from text: String) -> Float? {
		let pattern = #"(\d+(?:\.\d+)?)"#
		guard let regex = try? NSRegularExpression(pattern: pattern),
		      let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
		      let range = Range(match.range(at: 1), in: text) else {
			return nil
		}
		return Float(text[range])
	}
}

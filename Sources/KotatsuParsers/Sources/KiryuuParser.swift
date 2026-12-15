import Foundation
import KotatsuCore
import KotatsuNetwork

/// Native Swift port of `org.koitharu.kotatsu.parsers.site.id.Kiryuu`
/// (MangaStream WP layout) using `HTMLDocument` (`SwiftSoup`).
public final class KiryuuParser: MangaParserProtocol, Sendable {
	public let source = AnyMangaSource(
		name: "KIRYUU",
		title: "Kiryuu",
		localeIdentifier: "id",
		contentType: .manga,
		isNsfw: false
	)
	public let domains = ["v8.kiryuu.to", "kiryuu.to", "kiryuu01.com"]
	public let sortOrders: Set<KotatsuCore.SortOrder> = [
		.popularity,
		.updated,
		.newest,
		.alphabetical,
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
		let page = max(1, (offset / 20) + 1)

		let urlString: String
		if let query = filter?.query?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty {
			let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
			urlString = "\(base)/page/\(page)/?s=\(encoded)"
		} else {
			let orderParam: String
			switch order ?? .popularity {
			case .popularity: orderParam = "popular"
			case .updated: orderParam = "update"
			case .newest: orderParam = "latest"
			case .alphabetical: orderParam = "title"
			default: orderParam = "popular"
			}
			urlString = "\(base)/manga/?page=\(page)&order=\(orderParam)"
		}

		guard let url = URL(string: urlString) else {
			throw AppError.parser(sourceName: source.name, message: "Invalid Kiryuu URL")
		}

		let response = try await loaderContext.httpGet(url: url, headers: headers(domain: domain), sourceName: source.name)
		let html = String(data: response.data, encoding: .utf8) ?? ""
		let doc = try HTMLDocument.parse(html: html, baseURL: base)

		let cards = try doc.select("div.listupd div.bs div.bsx")
		var results: [Manga] = []
		var seen = Set<String>()

		for card in cards {
			guard let link = try card.selectFirst("a") else { continue }
			let rawHref = link.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
			guard !rawHref.isEmpty else { continue }
			let fullUrl = URLResolver.resolve(rawHref, against: base)
			guard seen.insert(fullUrl).inserted else { continue }

			let titleAttr = link.attr("title").trimmingCharacters(in: .whitespacesAndNewlines)
			let titleEl = try card.selectFirst("div.tt")
			let title = !titleAttr.isEmpty
				? titleAttr
				: (titleEl?.text().trimmingCharacters(in: .whitespacesAndNewlines) ?? "")
			guard !title.isEmpty else { continue }

			let imgEl = try card.selectFirst("img")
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
			throw AppError.parser(sourceName: source.name, message: "Invalid Kiryuu detail URL")
		}

		let response = try await loaderContext.httpGet(url: url, headers: headers(domain: domain), sourceName: source.name)
		let html = String(data: response.data, encoding: .utf8) ?? ""
		let doc = try HTMLDocument.parse(html: html, baseURL: base)

		let title = (try doc.selectFirst("h1.entry-title")?.text().trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
			$0.isEmpty ? nil : $0
		} ?? manga.title
		let description = (try doc.selectFirst("div.entry-content[itemprop=\"description\"]")?.text().trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
			$0.isEmpty ? nil : $0
		} ?? manga.description
		let imgEl = try doc.selectFirst("div.thumb img")
		let rawCover = imgEl?.attr("data-src").isEmpty == false ? imgEl?.attr("data-src") : imgEl?.attr("src")
		let coverUrl = rawCover.map { URLResolver.resolve($0, against: base) } ?? manga.coverUrl

		var tags: Set<MangaTag> = []
		for el in try doc.select("span.mgen a") {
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

		let chapterRows = try doc.select("#chapterlist li, .episodelist ul li")
		let orderedRows = chapterRows.reversed()
		var chapters: [MangaChapter] = []
		var seenUrls = Set<String>()

		for (idx, row) in orderedRows.enumerated() {
			guard let link = try row.selectFirst("div.eph-num a") ?? row.selectFirst("a") else { continue }
			let href = link.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
			guard !href.isEmpty else { continue }
			let chUrl = URLResolver.resolve(href, against: base)
			guard seenUrls.insert(chUrl).inserted else { continue }
			let numText = (try row.selectFirst("span.chapternum")?.text() ?? link.text()).trimmingCharacters(in: .whitespacesAndNewlines)
			let number = parseChapterNumber(from: numText) ?? Float(idx + 1)

			chapters.append(
				MangaChapter(
					id: StableIDGenerator.generate(sourceName: source.name, urlOrKey: chUrl),
					title: numText.isEmpty ? nil : numText,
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
			throw AppError.parser(sourceName: source.name, message: "Invalid Kiryuu chapter URL")
		}

		let response = try await loaderContext.httpGet(url: url, headers: headers(domain: domain), sourceName: source.name)
		let html = String(data: response.data, encoding: .utf8) ?? ""
		let doc = try HTMLDocument.parse(html: html, baseURL: base)

		let images = try doc.select("#readerarea img, .reading-content img")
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

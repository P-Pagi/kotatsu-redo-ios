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
		var results = try parseCards(cards, base: base)

		if results.isEmpty {
			let altCards = try doc.select("div.grid > div:has(a[href*=\"/manga/\"]), article:has(a[href*=\"/manga/\"])")
			results = try parseCards(altCards, base: base)
		}

		if results.isEmpty {
			let imageLinks = try doc.select("a[href*=\"/manga/\"]:has(img)")
			results = try parseImageLinkCards(imageLinks, base: base)
		}

		if results.isEmpty {
			results = try await fetchWordPressRESTList(
				base: base,
				domain: domain,
				page: page,
				query: filter?.query
			)
		}

		return results
	}

	private func parseCards(_ cards: [HTMLElement], base: String) throws -> [Manga] {
		var results: [Manga] = []
		var seen = Set<String>()

		for card in cards {
			guard let link = try card.selectFirst("a[href*=\"/manga/\"]") ?? card.selectFirst("a") else { continue }
			let rawHref = link.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
			guard !rawHref.isEmpty,
			      !rawHref.hasSuffix("/manga/"),
			      !rawHref.contains("/chapter") else { continue }
			let fullUrl = URLResolver.resolve(rawHref, against: base)
			guard seen.insert(fullUrl).inserted else { continue }

			let imgEl = try card.selectFirst("img")
			let titleAttr = link.attr("title").trimmingCharacters(in: .whitespacesAndNewlines)
			let headingEl = try card.selectFirst("div.tt, h1, h2, h3, h4")
			let headingText = headingEl?.text().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
			let imgAlt = imgEl?.attr("alt").trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
			let title = firstValidMangaTitle(titleAttr, headingText, imgAlt) ?? ""
			guard !title.isEmpty else { continue }

			let rawCover = firstNonEmpty(
				imgEl?.attr("data-src"),
				imgEl?.attr("data-lazy-src"),
				imgEl?.attr("src")
			)
			let coverUrl = rawCover.map { URLResolver.resolve($0, against: base) }

			results.append(makeManga(fullUrl: fullUrl, title: title, coverUrl: coverUrl))
		}
		return results
	}

	private func parseImageLinkCards(_ links: [HTMLElement], base: String) throws -> [Manga] {
		var results: [Manga] = []
		var seen = Set<String>()

		for link in links {
			let rawHref = link.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
			guard !rawHref.isEmpty,
			      !rawHref.hasSuffix("/manga/"),
			      !rawHref.contains("/chapter") else { continue }
			let fullUrl = URLResolver.resolve(rawHref, against: base)
			guard seen.insert(fullUrl).inserted else { continue }

			let imgEl = try link.selectFirst("img")
			let titleAttr = link.attr("title").trimmingCharacters(in: .whitespacesAndNewlines)
			let imgAlt = imgEl?.attr("alt").trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
			let linkText = link.text().trimmingCharacters(in: .whitespacesAndNewlines)
			let title = !titleAttr.isEmpty ? titleAttr : (!imgAlt.isEmpty ? imgAlt : linkText)
			guard !title.isEmpty else { continue }

			let rawCover = firstNonEmpty(
				imgEl?.attr("data-src"),
				imgEl?.attr("data-lazy-src"),
				imgEl?.attr("src")
			)
			let coverUrl = rawCover.map { URLResolver.resolve($0, against: base) }
			results.append(makeManga(fullUrl: fullUrl, title: title, coverUrl: coverUrl))
		}
		return results
	}

	private func fetchWordPressRESTList(
		base: String,
		domain: String,
		page: Int,
		query: String?
	) async throws -> [Manga] {
		var items: [URLQueryItem] = [
			URLQueryItem(name: "per_page", value: "24"),
			URLQueryItem(name: "page", value: "\(page)"),
			URLQueryItem(name: "_embed", value: "1"),
		]
		if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
			items.append(URLQueryItem(name: "search", value: q))
		}
		guard var comps = URLComponents(string: "\(base)/wp-json/wp/v2/manga") else { return [] }
		comps.queryItems = items
		guard let url = comps.url else { return [] }

		let response = try await loaderContext.httpGet(url: url, headers: headers(domain: domain), sourceName: source.name)
		guard let array = try? JSONSerialization.jsonObject(with: response.data) as? [[String: Any]] else {
			return []
		}

		return array.compactMap { obj -> Manga? in
			guard let link = obj["link"] as? String, !link.isEmpty,
			      let titleDict = obj["title"] as? [String: Any],
			      let rawTitle = titleDict["rendered"] as? String else { return nil }
			let title = rawTitle
				.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
				.trimmingCharacters(in: .whitespacesAndNewlines)
			guard !title.isEmpty else { return nil }

			var coverUrl: String?
			if let embedded = obj["_embedded"] as? [String: Any],
			   let media = embedded["wp:featuredmedia"] as? [[String: Any]],
			   let firstMedia = media.first,
			   let sourceUrl = firstMedia["source_url"] as? String,
			   !sourceUrl.isEmpty {
				coverUrl = sourceUrl
			}
			return makeManga(fullUrl: link, title: title, coverUrl: coverUrl)
		}
	}

	private func firstValidMangaTitle(_ values: String?...) -> String? {
		for val in values {
			guard let trimmed = val?.trimmingCharacters(in: .whitespacesAndNewlines),
			      !trimmed.isEmpty else { continue }
			let lower = trimmed.lowercased()
			if lower.hasPrefix("chapter ") || lower.hasPrefix("ch.") || lower.hasPrefix("ch ") {
				continue
			}
			return trimmed
		}
		return nil
	}

	private func firstNonEmpty(_ values: String?...) -> String? {
		for val in values {
			if let trimmed = val?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
				return trimmed
			}
		}
		return nil
	}

	private func makeManga(fullUrl: String, title: String, coverUrl: String?) -> Manga {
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

		var chapters: [MangaChapter] = []
		var seenUrls = Set<String>()

		let chapterRows = try doc.select("#chapterlist li, .episodelist ul li")
		for (idx, row) in chapterRows.reversed().enumerated() {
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

		if chapters.isEmpty {
			let fallbackLinks = try doc.select("a[href*=\"-chapter-\"], a[href*=\"/chapter-\"], div[data-chapter-id] a")
			for (idx, link) in fallbackLinks.reversed().enumerated() {
				let href = link.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
				guard !href.isEmpty else { continue }
				let chUrl = URLResolver.resolve(href, against: base)
				guard seenUrls.insert(chUrl).inserted else { continue }
				let numText = link.text().trimmingCharacters(in: .whitespacesAndNewlines)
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

		var images = try doc.select("#readerarea img, .reading-content img")
		if images.isEmpty {
			images = try doc.select("main img, article img, section img")
		}
		var seen = Set<String>()
		return images.compactMap { img in
			let raw = firstNonEmpty(
				img.attr("data-src"),
				img.attr("data-lazy-src"),
				img.attr("src")
			)
			guard let trimmed = raw, !trimmed.isEmpty else { return nil }
			let lower = trimmed.lowercased()
			if lower.contains("logo") || lower.contains("avatar") || lower.contains("icon") || lower.hasSuffix(".svg") {
				return nil
			}
			let resolved = URLResolver.resolve(trimmed, against: base)
			guard seen.insert(resolved).inserted else { return nil }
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

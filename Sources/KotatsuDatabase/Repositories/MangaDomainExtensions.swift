import Foundation
import GRDB
import KotatsuCore

public extension MangaStoreProtocol {
	func upsertDomain(_ manga: Manga) async throws {
		let record = MangaRecord(
			mangaId: manga.id,
			title: manga.title,
			altTitle: manga.altTitles.first,
			url: manga.url,
			publicUrl: manga.publicUrl,
			rating: manga.rating,
			nsfw: manga.isNsfw,
			contentRating: manga.contentRating?.rawValue,
			coverUrl: manga.coverUrl ?? "",
			largeCoverUrl: manga.largeCoverUrl,
			state: manga.state?.rawValue,
			author: manga.authors.joined(separator: ", "),
			source: manga.sourceName
		)
		try await upsert(record)
	}
}

public extension GRDBMangaStore {
	func upsertMangaWithTags(_ manga: Manga) throws {
		try database.write { db in
			let record = MangaRecord(
				mangaId: manga.id,
				title: manga.title,
				altTitle: manga.altTitles.first,
				url: manga.url,
				publicUrl: manga.publicUrl,
				rating: manga.rating,
				nsfw: manga.isNsfw,
				contentRating: manga.contentRating?.rawValue,
				coverUrl: manga.coverUrl ?? "",
				largeCoverUrl: manga.largeCoverUrl,
				state: manga.state?.rawValue,
				author: manga.authors.isEmpty ? nil : manga.authors.joined(separator: ", "),
				source: manga.sourceName
			)
			try record.save(db)

			try MangaTagsRecord
				.filter(Column("manga_id") == manga.id)
				.deleteAll(db)

			for tag in manga.tags {
				let tagRecord = TagRecord(
					tagId: tag.id,
					title: tag.title,
					key: tag.key,
					source: tag.sourceName,
					pinned: tag.isPinned
				)
				try tagRecord.save(db)
				let join = MangaTagsRecord(mangaId: manga.id, tagId: tag.id)
				try join.save(db)
			}
		}
	}

	func findDomain(mangaId: Int64) throws -> Manga? {
		try database.read { db in
			guard let record = try MangaRecord.fetchOne(db, key: mangaId) else { return nil }
			let tagRecords = try TagRecord.fetchAll(
				db,
				sql: """
				SELECT tags.* FROM tags
				INNER JOIN manga_tags ON manga_tags.tag_id = tags.tag_id
				WHERE manga_tags.manga_id = ?
				""",
				arguments: [mangaId]
			)
			let tags = Set(tagRecords.map {
				MangaTag(id: $0.tagId, title: $0.title, key: $0.key, sourceName: $0.source, isPinned: $0.pinned)
			})
			let authors: Set<String> = record.author
				.map { Set($0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }) }
				?? []
			let altTitles: Set<String> = record.altTitle.map { [$0] } ?? []
			let chapterRecords = try ChapterRecord
				.filter(Column("manga_id") == mangaId)
				.order(Column("index").asc)
				.fetchAll(db)
			let chapters = chapterRecords.map {
				MangaChapter(
					id: $0.chapterId,
					title: $0.name,
					number: $0.number,
					volume: $0.volume,
					url: $0.url,
					scanlator: $0.scanlator,
					uploadDate: $0.uploadDate,
					branch: $0.branch,
					sourceName: $0.source
				)
			}

			return Manga(
				id: record.mangaId,
				title: record.title,
				altTitles: altTitles,
				url: record.url,
				publicUrl: record.publicUrl,
				rating: record.rating,
				contentRating: record.contentRating.flatMap(ContentRating.init(rawValue:)),
				coverUrl: record.coverUrl.isEmpty ? nil : record.coverUrl,
				largeCoverUrl: record.largeCoverUrl,
				tags: tags,
				state: record.state.flatMap(MangaState.init(rawValue:)),
				authors: authors,
				description: nil,
				chapters: chapters.isEmpty ? nil : chapters,
				sourceName: record.source
			)
		}
	}
}

public extension GRDBFavouritesStore {
	func getCategoryIds(mangaId: Int64) throws -> Set<Int64> {
		try database.read { db in
			let ids = try Int64.fetchAll(
				db,
				sql: "SELECT category_id FROM favourites WHERE manga_id = ? AND deleted_at = 0",
				arguments: [mangaId]
			)
			return Set(ids)
		}
	}

	func setCategories(mangaId: Int64, categoryIds: Set<Int64>) throws {
		try database.write { db in
			let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
			try db.execute(
				sql: "UPDATE favourites SET deleted_at = ? WHERE manga_id = ? AND deleted_at = 0",
				arguments: [nowMs, mangaId]
			)
			for catId in categoryIds {
				let record = FavouriteRecord(
					mangaId: mangaId,
					categoryId: catId,
					sortKey: 0,
					pinned: false,
					createdAt: nowMs,
					deletedAt: 0
				)
				try record.save(db)
			}
		}
	}
}

public extension GRDBChaptersStore {
	func replaceDomainChapters(mangaId: Int64, chapters: [MangaChapter]) throws {
		let records = chapters.enumerated().map { idx, ch in
			ChapterRecord(
				chapterId: ch.id,
				mangaId: mangaId,
				name: ch.title ?? "Chapter \(ch.number)",
				number: ch.number,
				volume: ch.volume,
				url: ch.url,
				scanlator: ch.scanlator,
				uploadDate: ch.uploadDate,
				branch: ch.branch,
				source: ch.sourceName,
				index: idx
			)
		}
		try replaceAll(mangaId: mangaId, chapters: records)
	}
}

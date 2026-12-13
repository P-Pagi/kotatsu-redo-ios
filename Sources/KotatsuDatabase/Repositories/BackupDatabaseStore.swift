import Foundation
import GRDB
import KotatsuCore

public struct BackupMangaEntry: Codable, Equatable, Sendable {
	public let record: MangaRecord
	public let contentType: String

	public init(record: MangaRecord, contentType: String = MangaContentType.manga.rawValue) {
		self.record = record
		self.contentType = contentType
	}
}

public struct BackupDatabaseSnapshot: Sendable {
	public var manga: [BackupMangaEntry] = []
	public var tags: [TagRecord] = []
	public var mangaTags: [MangaTagsRecord] = []
	public var chapters: [ChapterRecord] = []
	public var categories: [FavouriteCategoryRecord] = []
	public var favourites: [FavouriteRecord] = []
	public var bookmarks: [BookmarkRecord] = []
	public var history: [HistoryRecord] = []
	public var sources: [MangaSourceRecord] = []
	public var sourcePresets: [SourcePresetRecord] = []
	public var preferences: [MangaPrefsRecord] = []
	public var readerPreferences: [ReaderMangaPrefsRecord] = []
	public var eraseMasks: [EraseMaskRecord] = []
	public var textHighlights: [TextHighlightRecord] = []
	public var textBookSettings: [TextBookSettingsRecord] = []
	public var scrobblings: [ScrobblingRecord] = []
	public var stats: [StatsRecord] = []
	public var tracks: [TrackRecord] = []
	public var trackLogs: [TrackLogRecord] = []
	public var scrobblingsOrphans: [ScrobblingsOrphanRow] = []

	public init() {}
}

public struct ScrobblingsOrphanRow: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "scrobblings_orphans"

	public var scrobbler: Int
	public var id: Int64
	public var mangaId: Int64
	public var targetId: Int64
	public var status: String?
	public var chapter: Int
	public var comment: String?
	public var rating: Double
	public var archivedAt: Int64

	enum CodingKeys: String, CodingKey {
		case scrobbler
		case id
		case mangaId = "manga_id"
		case targetId = "target_id"
		case status
		case chapter
		case comment
		case rating
		case archivedAt = "archived_at"
	}
}

public actor GRDBBackupDatabaseStore {
	private let database: MangaDatabase

	public init(database: MangaDatabase) {
		self.database = database
	}

	public func exportSnapshot() throws -> BackupDatabaseSnapshot {
		try database.read { db in
			var snapshot = BackupDatabaseSnapshot()

			let mangaRows = try Row.fetchAll(db, sql: "SELECT *, content_type FROM manga ORDER BY manga_id ASC")
			snapshot.manga = try mangaRows.map { row in
				let record = try MangaRecord(row: row)
				let contentType: String = row["content_type"] ?? MangaContentType.manga.rawValue
				return BackupMangaEntry(record: record, contentType: contentType)
			}

			snapshot.tags = try TagRecord.order(Column("tag_id").asc).fetchAll(db)
			snapshot.mangaTags = try MangaTagsRecord.order(Column("manga_id").asc, Column("tag_id").asc).fetchAll(db)
			snapshot.chapters = try ChapterRecord.order(Column("manga_id").asc, Column("chapter_id").asc).fetchAll(db)
			snapshot.categories = try FavouriteCategoryRecord.order(Column("category_id").asc).fetchAll(db)
			snapshot.favourites = try FavouriteRecord.order(Column("manga_id").asc, Column("category_id").asc).fetchAll(db)
			snapshot.bookmarks = try BookmarkRecord.order(Column("manga_id").asc, Column("page_id").asc).fetchAll(db)
			snapshot.history = try HistoryRecord.order(Column("manga_id").asc).fetchAll(db)
			snapshot.sources = try MangaSourceRecord.order(Column("source").asc).fetchAll(db)
			snapshot.sourcePresets = try SourcePresetRecord.order(Column("preset_id").asc).fetchAll(db)
			snapshot.preferences = try MangaPrefsRecord.order(Column("manga_id").asc).fetchAll(db)
			snapshot.readerPreferences = try ReaderMangaPrefsRecord.order(Column("manga_id").asc).fetchAll(db)
			snapshot.eraseMasks = try EraseMaskRecord.order(Column("manga_id").asc, Column("chapter_id").asc, Column("page_index").asc, Column("id").asc).fetchAll(db)
			snapshot.textHighlights = try TextHighlightRecord.order(Column("manga_id").asc, Column("chapter_id").asc, Column("id").asc).fetchAll(db)
			snapshot.textBookSettings = try TextBookSettingsRecord.order(Column("manga_id").asc).fetchAll(db)
			snapshot.scrobblings = try ScrobblingRecord.order(Column("manga_id").asc, Column("scrobbler").asc, Column("id").asc).fetchAll(db)
			snapshot.stats = try StatsRecord.order(Column("manga_id").asc, Column("started_at").asc).fetchAll(db)
			snapshot.tracks = try TrackRecord.order(Column("manga_id").asc).fetchAll(db)
			snapshot.trackLogs = try TrackLogRecord.order(Column("manga_id").asc, Column("id").asc).fetchAll(db)

			if try db.tableExists("scrobblings_orphans") {
				snapshot.scrobblingsOrphans = try ScrobblingsOrphanRow.fetchAll(db)
			}

			return snapshot
		}
	}

	/// Atomically restores all present sections inside a single GRDB `database.write` transaction.
	/// If any constraint or write fails, SQLite rolls back the entire transaction.
	public func restoreAtomically(
		manga: [BackupMangaEntry]?,
		tags: [TagRecord]?,
		mangaTags: [MangaTagsRecord]?,
		chapters: [ChapterRecord]?,
		categories: [FavouriteCategoryRecord]?,
		favourites: [FavouriteRecord]?,
		bookmarks: [BookmarkRecord]?,
		history: [HistoryRecord]?,
		sources: [MangaSourceRecord]?,
		sourcePresets: [SourcePresetRecord]?,
		preferences: [MangaPrefsRecord]?,
		readerPreferences: [ReaderMangaPrefsRecord]?,
		eraseMasks: [EraseMaskRecord]?,
		textHighlights: [TextHighlightRecord]?,
		textBookSettings: [TextBookSettingsRecord]?,
		scrobblings: [ScrobblingRecord]?,
		scrobblingsOrphans: [ScrobblingsOrphanRow]?,
		stats: [StatsRecord]?,
		tracks: [TrackRecord]?,
		trackLogs: [TrackLogRecord]?
	) throws {
		try database.write { db in
			if let manga {
				for entry in manga {
					try entry.record.save(db)
					try db.execute(
						sql: "UPDATE manga SET content_type = ? WHERE manga_id = ?",
						arguments: [entry.contentType, entry.record.mangaId]
					)
				}
			}
			if let tags {
				for tag in tags {
					try tag.save(db)
				}
			}
			if let mangaTags {
				for mt in mangaTags {
					try mt.save(db)
				}
			}
			if let chapters {
				for ch in chapters {
					try ch.save(db)
				}
			}
			if let categories {
				for var cat in categories {
					try cat.save(db)
				}
			}
			if let favourites {
				for fav in favourites {
					try fav.save(db)
				}
			}
			if let bookmarks {
				for bm in bookmarks {
					try bm.save(db)
				}
			}
			if let history {
				for h in history {
					try h.save(db)
				}
			}
			if let sources {
				for s in sources {
					try s.save(db)
				}
			}
			if let sourcePresets {
				for var p in sourcePresets {
					try p.save(db)
				}
			}
			if let preferences {
				for pref in preferences {
					try pref.save(db)
				}
			}
			if let readerPreferences {
				for rp in readerPreferences {
					try rp.save(db)
				}
			}
			if let eraseMasks {
				for var mask in eraseMasks {
					mask.id = nil
					try mask.insert(db, onConflict: .replace)
				}
			}
			if let textHighlights {
				for var hl in textHighlights {
					try hl.save(db)
				}
			}
			if let textBookSettings {
				for tbs in textBookSettings {
					try tbs.save(db)
				}
			}
			if let scrobblings {
				for sc in scrobblings {
					try sc.save(db)
				}
			}
			if let scrobblingsOrphans, !scrobblingsOrphans.isEmpty {
				if !(try db.tableExists("scrobblings_orphans")) {
					try db.create(table: "scrobblings_orphans", options: .ifNotExists) { t in
						t.column("scrobbler", .integer).notNull()
						t.column("id", .integer).notNull()
						t.column("manga_id", .integer).notNull()
						t.column("target_id", .integer).notNull()
						t.column("status", .text)
						t.column("chapter", .integer).notNull()
						t.column("comment", .text)
						t.column("rating", .double).notNull()
						t.column("archived_at", .integer).notNull()
						t.primaryKey(["scrobbler", "id", "manga_id"])
					}
				}
				for orph in scrobblingsOrphans {
					try orph.save(db)
				}
			}
			if let stats {
				for st in stats {
					try st.save(db)
				}
			}
			if let tracks {
				for tr in tracks {
					try tr.save(db)
				}
			}
			if let trackLogs {
				for var tl in trackLogs {
					try tl.save(db)
				}
			}
		}
	}
}

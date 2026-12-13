import Foundation
import GRDB
import KotatsuCore

public final class MangaDatabase: Sendable {
	public static let schemaVersion = 30
	public let dbWriter: any DatabaseWriter

	public init(storageMode: DatabaseStorageMode, isReadOnly: Bool = false) throws {
		let config = DatabaseConfigurationFactory.makeGRDBConfiguration(isReadOnly: isReadOnly)
		do {
			switch storageMode {
			case .file(let url):
				if !isReadOnly {
					try FileManager.default.createDirectory(
						at: url.deletingLastPathComponent(),
						withIntermediateDirectories: true
					)
				}
				self.dbWriter = try DatabasePool(path: url.path, configuration: config)
			case .inMemory(let name):
				self.dbWriter = try DatabaseQueue(named: name, configuration: config)
			}
			if !isReadOnly {
				try Self.migrator.migrate(dbWriter)
			}
		} catch {
			throw KotatsuDatabaseError.initializationFailed(
				database: "kotatsu.sqlite",
				underlying: error.localizedDescription
			)
		}
	}

	public func read<T>(_ block: (Database) throws -> T) throws -> T {
		do {
			return try dbWriter.read(block)
		} catch {
			throw KotatsuDatabaseError.transactionFailed(operation: "read", underlying: error.localizedDescription)
		}
	}

	public func write<T>(_ block: (Database) throws -> T) throws -> T {
		do {
			return try dbWriter.write(block)
		} catch {
			throw KotatsuDatabaseError.transactionFailed(operation: "write", underlying: error.localizedDescription)
		}
	}

	public static var migrator: DatabaseMigrator {
		var migrator = DatabaseMigrator()

		migrator.registerMigration("v1_kotatsu_v30_baseline") { db in
			try createCoreTables(db)
			try createLibraryTables(db)
			try createTrackerAndReaderTables(db)
			try seedDefaultCategory(db)
		}

		migrator.registerMigration("v2_offline_downloads") { db in
			try db.create(table: "download_chapters") { t in
				t.column("manga_id", .integer).notNull().references("manga", column: "manga_id", onDelete: .cascade)
				t.column("chapter_id", .integer).notNull()
				t.column("chapter_name", .text).notNull()
				t.column("source_name", .text).notNull()
				t.column("status", .integer).notNull().defaults(to: 0)
				t.column("total_pages", .integer).notNull().defaults(to: 0)
				t.column("downloaded_pages", .integer).notNull().defaults(to: 0)
				t.column("byte_size", .integer).notNull().defaults(to: 0)
				t.column("directory_path", .text).notNull().defaults(to: "")
				t.column("error_message", .text)
				t.column("updated_at", .integer).notNull()
				t.primaryKey(["manga_id", "chapter_id"])
			}
			try db.create(index: "index_download_chapters_status", on: "download_chapters", columns: ["status"])
		}

		migrator.registerMigration("v3_background_download_tasks") { db in
			try db.create(table: "background_download_tasks") { t in
				t.column("task_identifier", .integer).primaryKey()
				t.column("manga_id", .integer).notNull().references("manga", column: "manga_id", onDelete: .cascade)
				t.column("chapter_id", .integer).notNull()
				t.column("page_index", .integer).notNull()
				t.column("page_id", .integer).notNull()
				t.column("source_name", .text).notNull()
				t.column("remote_url", .text).notNull()
				t.column("attempt", .integer).notNull().defaults(to: 1)
				t.column("created_at", .integer).notNull()
			}
			try db.create(
				index: "index_bg_tasks_manga_chapter",
				on: "background_download_tasks",
				columns: ["manga_id", "chapter_id"]
			)
		}

		migrator.registerMigration("v4_erase_masks") { db in
			try db.create(table: "erase_masks") { t in
				t.autoIncrementedPrimaryKey("id")
				t.column("manga_id", .integer).notNull().references("manga", column: "manga_id", onDelete: .cascade)
				t.column("chapter_id", .integer).notNull()
				t.column("page_index", .integer).notNull()
				t.column("page_url_hash", .text).notNull().defaults(to: "")
				t.column("stroke_id", .text).notNull()
				t.column("stroke_json", .text).notNull()
				t.column("brush_size", .double).notNull().defaults(to: 0.035)
				t.column("color_mode", .integer).notNull().defaults(to: 0)
				t.column("is_page_hidden", .boolean).notNull().defaults(to: false)
				t.column("is_visible", .boolean).notNull().defaults(to: true)
				t.column("created_at", .integer).notNull()
				t.column("updated_at", .integer).notNull()
			}
			try db.create(
				index: "index_erase_masks_lookup",
				on: "erase_masks",
				columns: ["manga_id", "chapter_id", "page_index"]
			)
			try db.create(
				index: "index_erase_masks_unique_stroke",
				on: "erase_masks",
				columns: ["manga_id", "chapter_id", "page_index", "stroke_id"],
				unique: true
			)
		}

		migrator.registerMigration("v5_reader_customization_overrides") { db in
			try db.create(table: "reader_manga_preferences") { t in
				t.column("manga_id", .integer).primaryKey().references("manga", column: "manga_id", onDelete: .cascade)
				t.column("reader_mode", .integer)
				t.column("zoom_mode", .text)
				t.column("background", .text)
				t.column("double_page_on_landscape", .boolean)
				t.column("page_gap", .double)
				t.column("preload_count", .integer)
				t.column("show_page_numbers", .boolean)
				t.column("keep_screen_awake", .boolean)
				t.column("is_fullscreen", .boolean)
				t.column("max_zoom_scale", .double)
				t.column("double_tap_zoom_scale", .double)
				t.column("reset_zoom_on_page_change", .boolean)
				t.column("is_tap_zones_enabled", .boolean)
				t.column("tap_zone_edge_width", .double)
				t.column("tap_zone_center_action", .text)
				t.column("is_filter_enabled", .boolean)
				t.column("cf_brightness", .double)
				t.column("cf_contrast", .double)
				t.column("cf_saturation", .double)
				t.column("cf_grayscale", .boolean)
				t.column("cf_sepia", .boolean)
				t.column("cf_invert", .boolean)
				t.column("scribble_brush_size", .double)
				t.column("scribble_color_mode", .integer)
				t.column("created_at", .integer).notNull()
				t.column("updated_at", .integer).notNull()
			}
			try db.create(
				index: "index_reader_manga_preferences_updated",
				on: "reader_manga_preferences",
				columns: ["updated_at"]
			)
		}

		migrator.registerMigration("v6_novel_reader_preferences") { db in
			try db.alter(table: "manga") { t in
				t.add(column: "content_type", .text).notNull().defaults(to: "MANGA")
			}
			try db.alter(table: "reader_manga_preferences") { t in
				t.add(column: "novel_font_family", .integer)
				t.add(column: "novel_font_size", .double)
				t.add(column: "novel_line_spacing", .double)
				t.add(column: "novel_paragraph_spacing", .double)
				t.add(column: "novel_text_alignment", .integer)
				t.add(column: "novel_horizontal_margin", .double)
				t.add(column: "novel_theme", .integer)
			}
		}

		migrator.registerMigration("v7_tts_preferences") { db in
			try db.alter(table: "reader_manga_preferences") { t in
				t.add(column: "tts_voice_identifier", .text)
				t.add(column: "tts_language_code", .text)
				t.add(column: "tts_speaking_rate", .double)
				t.add(column: "tts_pitch_multiplier", .double)
				t.add(column: "tts_auto_next_chapter", .boolean)
				t.add(column: "tts_auto_scroll", .boolean)
				t.add(column: "tts_sentence_highlighting", .boolean)
			}
		}

		migrator.registerMigration("v8_scrobblings_fk_cascade") { db in
			// Preserve any pre-existing orphan scrobblings rows safely before rebuilding with FK CASCADE
			let orphanCount = try Int.fetchOne(
				db,
				sql: "SELECT COUNT(*) FROM scrobblings WHERE manga_id NOT IN (SELECT manga_id FROM manga)"
			) ?? 0

			if orphanCount > 0 {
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
				let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
				try db.execute(
					sql: """
					INSERT OR IGNORE INTO scrobblings_orphans
					(scrobbler, id, manga_id, target_id, status, chapter, comment, rating, archived_at)
					SELECT scrobbler, id, manga_id, target_id, status, chapter, comment, rating, ?
					FROM scrobblings
					WHERE manga_id NOT IN (SELECT manga_id FROM manga)
					""",
					arguments: [nowMs]
				)
			}

			try db.create(table: "scrobblings_new") { t in
				t.column("scrobbler", .integer).notNull()
				t.column("id", .integer).notNull()
				t.column("manga_id", .integer).notNull().references("manga", column: "manga_id", onDelete: .cascade)
				t.column("target_id", .integer).notNull()
				t.column("status", .text)
				t.column("chapter", .integer).notNull()
				t.column("comment", .text)
				t.column("rating", .double).notNull()
				t.primaryKey(["scrobbler", "id", "manga_id"])
			}

			try db.execute(
				sql: """
				INSERT INTO scrobblings_new (scrobbler, id, manga_id, target_id, status, chapter, comment, rating)
				SELECT scrobbler, id, manga_id, target_id, status, chapter, comment, rating
				FROM scrobblings
				WHERE manga_id IN (SELECT manga_id FROM manga)
				"""
			)

			try db.drop(table: "scrobblings")
			try db.rename(table: "scrobblings_new", to: "scrobblings")
			try db.create(index: "index_scrobblings_manga_id", on: "scrobblings", columns: ["manga_id"])
		}

		return migrator
	}

	private static func createCoreTables(_ db: Database) throws {
		try db.create(table: "manga") { t in
			t.column("manga_id", .integer).primaryKey()
			t.column("title", .text).notNull()
			t.column("alt_title", .text)
			t.column("url", .text).notNull()
			t.column("public_url", .text).notNull()
			t.column("rating", .double).notNull()
			t.column("nsfw", .boolean).notNull()
			t.column("content_rating", .text)
			t.column("cover_url", .text).notNull()
			t.column("large_cover_url", .text)
			t.column("state", .text)
			t.column("author", .text)
			t.column("source", .text).notNull()
		}

		try db.create(table: "tags") { t in
			t.column("tag_id", .integer).primaryKey()
			t.column("title", .text).notNull()
			t.column("key", .text).notNull()
			t.column("source", .text).notNull()
			t.column("pinned", .boolean).notNull().defaults(to: false)
		}

		try db.create(table: "manga_tags") { t in
			t.column("manga_id", .integer).notNull().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("tag_id", .integer).notNull().references("tags", column: "tag_id", onDelete: .cascade)
			t.primaryKey(["manga_id", "tag_id"])
		}
		try db.create(index: "index_manga_tags_manga_id", on: "manga_tags", columns: ["manga_id"])
		try db.create(index: "index_manga_tags_tag_id", on: "manga_tags", columns: ["tag_id"])

		try db.create(table: "chapters") { t in
			t.column("chapter_id", .integer).notNull()
			t.column("manga_id", .integer).notNull().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("name", .text).notNull()
			t.column("number", .double).notNull()
			t.column("volume", .integer).notNull()
			t.column("url", .text).notNull()
			t.column("scanlator", .text)
			t.column("upload_date", .integer).notNull()
			t.column("branch", .text)
			t.column("source", .text).notNull()
			t.column("index", .integer).notNull()
			t.primaryKey(["manga_id", "chapter_id"])
		}

		try db.create(table: "preferences") { t in
			t.column("manga_id", .integer).primaryKey().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("mode", .integer).notNull()
			t.column("cf_brightness", .double).notNull()
			t.column("cf_contrast", .double).notNull()
			t.column("cf_invert", .boolean).notNull()
			t.column("cf_grayscale", .boolean).notNull()
			t.column("cf_book", .boolean).notNull().defaults(to: false)
			t.column("title_override", .text)
			t.column("cover_override", .text)
			t.column("content_rating_override", .text)
		}

		try db.create(table: "sources") { t in
			t.column("source", .text).primaryKey()
			t.column("enabled", .boolean).notNull()
			t.column("sort_key", .integer).notNull()
			t.column("added_in", .integer).notNull()
			t.column("used_at", .integer).notNull()
			t.column("pinned", .boolean).notNull()
			t.column("cf_state", .integer).notNull().defaults(to: 0)
		}
		try db.create(index: "index_sources_sort_key", on: "sources", columns: ["sort_key"])

		try db.create(table: "source_presets") { t in
			t.autoIncrementedPrimaryKey("preset_id")
			t.column("title", .text).notNull()
			t.column("languages", .text).notNull()
			t.column("sources", .text).notNull()
			t.column("created_at", .integer).notNull()
			t.column("sort_key", .integer).notNull()
			t.column("deleted_at", .integer).notNull()
		}
	}

	private static func createLibraryTables(_ db: Database) throws {
		try db.create(table: "favourite_categories") { t in
			t.autoIncrementedPrimaryKey("category_id")
			t.column("created_at", .integer).notNull()
			t.column("sort_key", .integer).notNull()
			t.column("title", .text).notNull()
			t.column("order", .text).notNull()
			t.column("track", .boolean).notNull()
			t.column("show_in_lib", .boolean).notNull()
			t.column("deleted_at", .integer).notNull()
		}

		try db.create(table: "favourites") { t in
			t.column("manga_id", .integer).notNull().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("category_id", .integer).notNull().references("favourite_categories", column: "category_id", onDelete: .cascade)
			t.column("sort_key", .integer).notNull()
			t.column("pinned", .boolean).notNull().defaults(to: false)
			t.column("created_at", .integer).notNull()
			t.column("deleted_at", .integer).notNull()
			t.primaryKey(["manga_id", "category_id"])
		}
		try db.create(index: "index_favourites_manga_id", on: "favourites", columns: ["manga_id"])
		try db.create(index: "index_favourites_category_id", on: "favourites", columns: ["category_id"])

		try db.create(table: "bookmarks") { t in
			t.column("manga_id", .integer).notNull().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("page_id", .integer).notNull()
			t.column("chapter_id", .integer).notNull()
			t.column("page", .integer).notNull()
			t.column("scroll", .integer).notNull()
			t.column("image", .text).notNull()
			t.column("created_at", .integer).notNull()
			t.column("percent", .double).notNull()
			t.primaryKey(["manga_id", "page_id"])
		}
		try db.create(index: "index_bookmarks_manga_id", on: "bookmarks", columns: ["manga_id"])
		try db.create(index: "index_bookmarks_page_id", on: "bookmarks", columns: ["page_id"])

		try db.create(table: "history") { t in
			t.column("manga_id", .integer).primaryKey().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("created_at", .integer).notNull()
			t.column("updated_at", .integer).notNull()
			t.column("chapter_id", .integer).notNull()
			t.column("page", .integer).notNull()
			t.column("scroll", .double).notNull()
			t.column("percent", .double).notNull()
			t.column("deleted_at", .integer).notNull()
			t.column("chapters", .integer).notNull()
		}

		try db.create(table: "local_index") { t in
			t.column("manga_id", .integer).primaryKey().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("path", .text).notNull()
		}
	}

	private static func createTrackerAndReaderTables(_ db: Database) throws {
		try db.create(table: "tracks") { t in
			t.column("manga_id", .integer).primaryKey().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("last_chapter_id", .integer).notNull()
			t.column("chapters_new", .integer).notNull()
			t.column("last_check_time", .integer).notNull()
			t.column("last_chapter_date", .integer).notNull()
			t.column("last_result", .integer).notNull()
			t.column("last_error", .text)
		}

		try db.create(table: "track_logs") { t in
			t.autoIncrementedPrimaryKey("id")
			t.column("manga_id", .integer).notNull().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("chapters", .text).notNull()
			t.column("created_at", .integer).notNull()
			t.column("unread", .boolean).notNull()
		}
		try db.create(index: "index_track_logs_manga_id", on: "track_logs", columns: ["manga_id"])

		try db.create(table: "stats") { t in
			t.column("manga_id", .integer).notNull().references("history", column: "manga_id", onDelete: .cascade)
			t.column("started_at", .integer).notNull()
			t.column("duration", .integer).notNull()
			t.column("pages", .integer).notNull()
			t.primaryKey(["manga_id", "started_at"])
		}

		try db.create(table: "suggestions") { t in
			t.column("manga_id", .integer).primaryKey().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("relevance", .double).notNull()
			t.column("created_at", .integer).notNull()
		}
		try db.create(index: "index_suggestions_manga_id", on: "suggestions", columns: ["manga_id"])

		try db.create(table: "scrobblings") { t in
			t.column("scrobbler", .integer).notNull()
			t.column("id", .integer).notNull()
			t.column("manga_id", .integer).notNull()
			t.column("target_id", .integer).notNull()
			t.column("status", .text)
			t.column("chapter", .integer).notNull()
			t.column("comment", .text)
			t.column("rating", .double).notNull()
			t.primaryKey(["scrobbler", "id", "manga_id"])
		}

		try db.create(table: "text_highlights") { t in
			t.autoIncrementedPrimaryKey("id")
			t.column("manga_id", .integer).notNull().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("chapter_id", .integer).notNull()
			t.column("start_block", .integer).notNull()
			t.column("start_offset", .integer).notNull()
			t.column("end_block", .integer).notNull()
			t.column("end_offset", .integer).notNull()
			t.column("color", .integer).notNull()
			t.column("note", .text)
			t.column("quote", .text).notNull()
			t.column("created_at", .integer).notNull()
		}
		try db.create(index: "index_text_highlights_manga_chapter", on: "text_highlights", columns: ["manga_id", "chapter_id"])

		try db.create(table: "text_book_settings") { t in
			t.column("manga_id", .integer).primaryKey().references("manga", column: "manga_id", onDelete: .cascade)
			t.column("settings", .text).notNull()
			t.column("version", .integer).notNull()
			t.column("updated_at", .integer).notNull()
		}
	}

	private static func seedDefaultCategory(_ db: Database) throws {
		let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
		var category = FavouriteCategoryRecord(
			createdAt: nowMs,
			sortKey: 1,
			title: "Read later",
			order: ListSortOrder.newest.rawValue,
			track: true,
			showInLib: true,
			deletedAt: 0
		)
		try category.insert(db)
	}
}

import Foundation
import GRDB
import KotatsuCore

public struct MangaQueryBuilder: Sendable {
	private var tableName: String
	private var whereClauses: [String] = []
	private var arguments: [DatabaseValueConvertible] = []
	private var orderByClause: String?
	private var limitCount: Int?
	private var offsetCount: Int?

	public init(tableName: String) {
		self.tableName = tableName
	}

	public mutating func whereRaw(_ sql: String, arguments: [DatabaseValueConvertible] = []) {
		whereClauses.append("(\(sql))")
		self.arguments.append(contentsOf: arguments)
	}

	public mutating func applyFilters(_ options: [ListFilterOption]) {
		let grouped = Dictionary(grouping: options, by: \.groupKey)
		for (_, group) in grouped.sorted(by: { $0.key < $1.key }) {
			var orParts: [String] = []
			for option in group {
				let (sql, args) = condition(for: option)
				orParts.append("(\(sql))")
				arguments.append(contentsOf: args)
			}
			if !orParts.isEmpty {
				whereClauses.append("(\(orParts.joined(separator: " OR ")))")
			}
		}
	}

	public mutating func orderByFavourites(_ order: ListSortOrder) {
		let base: String
		switch order {
		case .added, .newest:
			base = "favourites.created_at DESC"
		case .oldest:
			base = "favourites.created_at ASC"
		case .alphabetic:
			base = "manga.title COLLATE NOCASE ASC"
		case .alphabeticReverse:
			base = "manga.title COLLATE NOCASE DESC"
		case .rating:
			base = "manga.rating DESC"
		case .newChapters:
			base = "COALESCE((SELECT chapters_new FROM tracks WHERE tracks.manga_id = manga.manga_id), 0) DESC"
		case .progress:
			base = "COALESCE((SELECT percent FROM history WHERE history.manga_id = manga.manga_id), 0) DESC"
		case .unread:
			base = "COALESCE((SELECT percent FROM history WHERE history.manga_id = manga.manga_id), 0) ASC"
		case .lastRead:
			base = "COALESCE((SELECT updated_at FROM history WHERE history.manga_id = manga.manga_id), 0) DESC"
		case .longAgoRead:
			base = "COALESCE((SELECT updated_at FROM history WHERE history.manga_id = manga.manga_id), 0) ASC"
		case .updated:
			base = "COALESCE((SELECT last_chapter_date FROM tracks WHERE tracks.manga_id = manga.manga_id), 0) DESC"
		}
		// Kotatsu-Redo invariant: pinned favourites always sort first
		orderByClause = "favourites.pinned DESC, \(base)"
	}

	public mutating func limit(_ limit: Int, offset: Int = 0) {
		self.limitCount = limit
		self.offsetCount = offset
	}

	public func buildSelect(columns: String = "*") -> (sql: String, arguments: StatementArguments) {
		var sql = "SELECT \(columns) FROM \(tableName)"
		if !whereClauses.isEmpty {
			sql += " WHERE " + whereClauses.joined(separator: " AND ")
		}
		if let orderByClause {
			sql += " ORDER BY \(orderByClause)"
		}
		if let limitCount {
			sql += " LIMIT \(limitCount)"
			if let offsetCount, offsetCount > 0 {
				sql += " OFFSET \(offsetCount)"
			}
		}
		return (sql, StatementArguments(arguments))
	}

	private func condition(for option: ListFilterOption) -> (String, [DatabaseValueConvertible]) {
		switch option {
		case .downloaded:
			return ("EXISTS(SELECT 1 FROM local_index WHERE local_index.manga_id = manga.manga_id)", [])
		case .newChapters:
			return ("EXISTS(SELECT 1 FROM tracks WHERE tracks.manga_id = manga.manga_id AND tracks.chapters_new > 0)", [])
		case .completed:
			return ("manga.state = ?", [MangaState.finished.rawValue])
		case .tag(let tag):
			return ("EXISTS(SELECT 1 FROM manga_tags WHERE manga_tags.manga_id = manga.manga_id AND manga_tags.tag_id = ?)", [tag.id])
		case .source(let source):
			return ("manga.source = ?", [source])
		case .contentType:
			return ("1 = 1", [])
		case .inverted(let boxed):
			let (innerSql, innerArgs) = condition(for: boxed.option)
			return ("NOT (\(innerSql))", innerArgs)
		}
	}
}

import Foundation
import GRDB

public enum DownloadStatus: Int, Codable, Sendable, CaseIterable {
	case queued = 0
	case downloading = 1
	case paused = 2
	case completed = 3
	case failed = 4
	case cancelled = 5

	public var displayTitle: String {
		switch self {
		case .queued: return "Queued"
		case .downloading: return "Downloading"
		case .paused: return "Paused"
		case .completed: return "Completed"
		case .failed: return "Failed"
		case .cancelled: return "Cancelled"
		}
	}
}

public struct DownloadChapterRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Identifiable, Sendable {
	public static let databaseTableName = "download_chapters"
	public var id: String { "\(mangaId):\(chapterId)" }

	public var mangaId: Int64
	public var chapterId: Int64
	public var chapterName: String
	public var sourceName: String
	public var status: Int
	public var totalPages: Int
	public var downloadedPages: Int
	public var byteSize: Int64
	public var directoryPath: String
	public var errorMessage: String?
	public var updatedAt: Int64

	enum CodingKeys: String, CodingKey {
		case mangaId = "manga_id"
		case chapterId = "chapter_id"
		case chapterName = "chapter_name"
		case sourceName = "source_name"
		case status
		case totalPages = "total_pages"
		case downloadedPages = "downloaded_pages"
		case byteSize = "byte_size"
		case directoryPath = "directory_path"
		case errorMessage = "error_message"
		case updatedAt = "updated_at"
	}

	public init(
		mangaId: Int64,
		chapterId: Int64,
		chapterName: String,
		sourceName: String,
		status: Int = DownloadStatus.queued.rawValue,
		totalPages: Int = 0,
		downloadedPages: Int = 0,
		byteSize: Int64 = 0,
		directoryPath: String = "",
		errorMessage: String? = nil,
		updatedAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
	) {
		self.mangaId = mangaId
		self.chapterId = chapterId
		self.chapterName = chapterName
		self.sourceName = sourceName
		self.status = status
		self.totalPages = totalPages
		self.downloadedPages = downloadedPages
		self.byteSize = byteSize
		self.directoryPath = directoryPath
		self.errorMessage = errorMessage
		self.updatedAt = updatedAt
	}

	public var downloadStatus: DownloadStatus {
		DownloadStatus(rawValue: status) ?? .queued
	}
}

public struct BackgroundDownloadTaskRecord: Codable, FetchableRecord, PersistableRecord, Equatable, Sendable {
	public static let databaseTableName = "background_download_tasks"

	public var taskIdentifier: Int
	public var mangaId: Int64
	public var chapterId: Int64
	public var pageIndex: Int
	public var pageId: Int64
	public var sourceName: String
	public var remoteURL: String
	public var attempt: Int
	public var createdAt: Int64

	enum CodingKeys: String, CodingKey {
		case taskIdentifier = "task_identifier"
		case mangaId = "manga_id"
		case chapterId = "chapter_id"
		case pageIndex = "page_index"
		case pageId = "page_id"
		case sourceName = "source_name"
		case remoteURL = "remote_url"
		case attempt
		case createdAt = "created_at"
	}

	public init(
		taskIdentifier: Int,
		mangaId: Int64,
		chapterId: Int64,
		pageIndex: Int,
		pageId: Int64,
		sourceName: String,
		remoteURL: String,
		attempt: Int = 1,
		createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
	) {
		self.taskIdentifier = taskIdentifier
		self.mangaId = mangaId
		self.chapterId = chapterId
		self.pageIndex = pageIndex
		self.pageId = pageId
		self.sourceName = sourceName
		self.remoteURL = remoteURL
		self.attempt = attempt
		self.createdAt = createdAt
	}
}

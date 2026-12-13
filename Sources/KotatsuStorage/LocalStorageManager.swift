import Foundation
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork

public protocol LocalStorageManaging: Sendable {
	var mangaDirectoryURL: URL { get }
	func ensureDirectoriesExist() throws
}

public final class LocalStorageManager: LocalStorageManaging, Sendable {
	public let mangaDirectoryURL: URL
	private let logger = AppLogger(subsystem: .storage, category: "LocalStorageManager")

	public init(baseDirectoryURL: URL? = nil) {
		let docs = baseDirectoryURL
			?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
			?? FileManager.default.temporaryDirectory
		self.mangaDirectoryURL = docs.appendingPathComponent("manga", isDirectory: true)
	}

	public func ensureDirectoriesExist() throws {
		do {
			try FileManager.default.createDirectory(at: mangaDirectoryURL, withIntermediateDirectories: true)
		} catch {
			logger.error("Failed to create local manga directory", error: error)
			throw AppError.storage(message: error.localizedDescription)
		}
	}
}

import Foundation

public struct AppConfiguration: Sendable {
	public let bundleIdentifier: String
	public let appGroupIdentifier: String
	public let appLinkHost: String
	public let databaseDirectoryURL: URL
	public let communityDatabaseDirectoryURL: URL

	public var mangaDatabaseURL: URL {
		databaseDirectoryURL.appendingPathComponent("kotatsu.sqlite", isDirectory: false)
	}

	public var communityDatabaseURL: URL {
		communityDatabaseDirectoryURL.appendingPathComponent("community.sqlite", isDirectory: false)
	}

	public init(
		bundleIdentifier: String = "io.github.kotatsuredo.kotatsu",
		appGroupIdentifier: String = "group.io.github.kotatsuredo.kotatsu",
		appLinkHost: String = "kotatsuredo.app",
		databaseDirectoryURL: URL? = nil,
		communityDatabaseDirectoryURL: URL? = nil
	) {
		self.bundleIdentifier = bundleIdentifier
		self.appGroupIdentifier = appGroupIdentifier
		self.appLinkHost = appLinkHost

		let fileManager = FileManager.default
		let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
			?? fileManager.temporaryDirectory

		let groupContainer = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupIdentifier)
		self.databaseDirectoryURL = databaseDirectoryURL
			?? (groupContainer ?? appSupport).appendingPathComponent("Database", isDirectory: true)
		self.communityDatabaseDirectoryURL = communityDatabaseDirectoryURL
			?? appSupport.appendingPathComponent("CommunityDatabase", isDirectory: true)
	}
}

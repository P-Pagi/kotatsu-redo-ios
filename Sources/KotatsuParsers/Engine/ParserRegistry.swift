import Foundation
import KotatsuCore

public actor ParserRegistryActor {
	private var parsers: [String: any MangaParserProtocol] = [:]
	private let logger = AppLogger(subsystem: .parsers, category: "ParserRegistry")

	public init(initialParsers: [any MangaParserProtocol] = []) {
		for parser in initialParsers {
			parsers[parser.source.name] = parser
		}
	}

	public func register(_ parser: any MangaParserProtocol) {
		parsers[parser.source.name] = parser
		logger.info("Registered parser: \(parser.source.name)")
	}

	public func registerFromManifest(
		_ manifest: ParserManifest,
		scriptsByPath: [String: Data],
		loaderContext: any MangaLoaderContextProtocol
	) throws {
		for entry in manifest.parsers {
			guard let scriptData = scriptsByPath[entry.scriptPath] else {
				throw AppError.parser(sourceName: entry.name, message: "Missing script '\(entry.scriptPath)'")
			}
			guard ParserManifestVerifier.verifyScriptSHA256(scriptData: scriptData, expectedHex: entry.sha256) else {
				throw AppError.parser(sourceName: entry.name, message: "SHA-256 verification failed for '\(entry.scriptPath)'")
			}
			guard let script = String(data: scriptData, encoding: .utf8) else {
				throw AppError.parser(sourceName: entry.name, message: "Script '\(entry.scriptPath)' is not valid UTF-8")
			}
			let parser = try JavaScriptMangaParser(
				manifestEntry: entry,
				script: script,
				loaderContext: loaderContext
			)
			parsers[entry.name] = parser
		}
	}

	public func unregister(sourceName: String) {
		parsers.removeValue(forKey: sourceName)
	}

	public func parser(for sourceName: String) -> (any MangaParserProtocol)? {
		parsers[sourceName]
	}

	public func allSources() -> [AnyMangaSource] {
		parsers.values.map(\.source).sorted { $0.title < $1.title }
	}
}

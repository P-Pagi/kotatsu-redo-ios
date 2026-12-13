import Foundation
import KotatsuCore
import KotatsuNetwork

public actor MirrorSwitcher {
	private var blacklistedSources: Set<String> = []
	private let securityValidator: ParserURLSecurityValidator
	private let logger = AppLogger(subsystem: .parsers, category: "MirrorSwitcher")

	public init(securityValidator: ParserURLSecurityValidator = ParserURLSecurityValidator()) {
		self.securityValidator = securityValidator
	}

	public func isBlacklisted(_ sourceName: String) -> Bool {
		blacklistedSources.contains(sourceName)
	}

	public func resetBlacklist() {
		blacklistedSources.removeAll()
	}

	public func trySwitchMirror(
		for source: AnyMangaSource,
		domains: [String],
		httpClient: any HTTPClientProtocol
	) async -> String? {
		guard domains.count > 1, !blacklistedSources.contains(source.name) else {
			return nil
		}
		let settings = SourceSettings(sourceName: source.name)
		let current = settings.domain ?? domains.first

		for candidate in domains where candidate != current {
			let urlString = candidate.hasPrefix("http") ? candidate : "https://\(candidate)"
			guard let url = URL(string: urlString) else { continue }
			do {
				try await securityValidator.validateURL(url)
				let response = try await httpClient.head(url, headers: [:], sourceName: source.name)
				if (200...399).contains(response.statusCode) {
					let resolvedDomain = response.finalURL.host ?? candidate
					settings.domain = resolvedDomain
					logger.info("Switched \(source.name) mirror to \(resolvedDomain)")
					return resolvedDomain
				}
			} catch {
				continue
			}
		}

		blacklistedSources.insert(source.name)
		logger.warning("All mirrors failed for \(source.name); blacklisted for session")
		return nil
	}
}

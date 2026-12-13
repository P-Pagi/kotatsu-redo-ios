import Foundation

public final class DiagnosticLogStore: @unchecked Sendable {
	public static let shared = DiagnosticLogStore()

	private let lock = NSLock()
	private let logFileURL: URL
	private let maxBytes: Int
	private let dateFormatter: ISO8601DateFormatter

	private static let sensitivePatterns: [(NSRegularExpression, String)] = {
		let rules: [(String, String)] = [
			(#"(?i)(authorization\s*[:=]\s*)(?:bearer\s+)?[^\s,;]+"#, "$1[REDACTED]"),
			(#"(?i)(bearer\s+)[A-Za-z0-9\-._~+/]+=*"#, "$1[REDACTED]"),
			(#"(?i)((?:set-)?cookie\s*[:=]\s*)[^\r\n]+"#, "$1[REDACTED]"),
			(#"(?i)((?:password|passwd|pwd|token|access_token|refresh_token|secret|api_key|apikey)\s*[:=]\s*)[^\s&,;\"']+"#, "$1[REDACTED]"),
		]
		return rules.compactMap { pattern, replacement in
			guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
			return (regex, replacement)
		}
	}()

	public init(logFileURL: URL? = nil, maxBytes: Int = 512 * 1024) {
		if let logFileURL {
			self.logFileURL = logFileURL
		} else {
			let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
				?? FileManager.default.temporaryDirectory
			let dir = appSupport.appendingPathComponent("Logs", isDirectory: true)
			self.logFileURL = dir.appendingPathComponent("kotatsu-diagnostics.log", isDirectory: false)
		}
		self.maxBytes = max(4 * 1024, maxBytes)
		let formatter = ISO8601DateFormatter()
		formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
		self.dateFormatter = formatter
	}

	public static func sanitize(_ message: String) -> String {
		var result = message
		for (regex, replacement) in sensitivePatterns {
			let range = NSRange(result.startIndex..<result.endIndex, in: result)
			result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: replacement)
		}
		return result
	}

	public func append(level: String, subsystem: String, category: String, message: String) {
		let timestamp = dateFormatter.string(from: Date())
		let sanitized = Self.sanitize(message)
		let line = "[\(timestamp)] [\(level)] [\(subsystem)/\(category)] \(sanitized)\n"
		guard let data = line.data(using: .utf8) else { return }

		lock.lock()
		defer { lock.unlock() }

		let dir = logFileURL.deletingLastPathComponent()
		try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

		if !FileManager.default.fileExists(atPath: logFileURL.path) {
			try? data.write(to: logFileURL, options: .atomic)
			return
		}

		if let handle = try? FileHandle(forWritingTo: logFileURL) {
			defer { try? handle.close() }
			_ = try? handle.seekToEnd()
			try? handle.write(contentsOf: data)
		}

		rotateIfNeededLocked()
	}

	public func readAll() -> String {
		lock.lock()
		defer { lock.unlock() }
		guard let data = try? Data(contentsOf: logFileURL),
		      let text = String(data: data, encoding: .utf8) else {
			return ""
		}
		return text
	}

	public func exportFileURL() -> URL {
		lock.lock()
		defer { lock.unlock() }
		let dir = logFileURL.deletingLastPathComponent()
		try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		if !FileManager.default.fileExists(atPath: logFileURL.path) {
			try? Data().write(to: logFileURL, options: .atomic)
		}
		return logFileURL
	}

	public func clear() {
		lock.lock()
		defer { lock.unlock() }
		try? Data().write(to: logFileURL, options: .atomic)
	}

	private func rotateIfNeededLocked() {
		guard let attrs = try? FileManager.default.attributesOfItem(atPath: logFileURL.path),
		      let size = (attrs[.size] as? NSNumber)?.intValue,
		      size > maxBytes,
		      let data = try? Data(contentsOf: logFileURL) else {
			return
		}
		let keepCount = maxBytes / 2
		let tail = data.suffix(keepCount)
		try? Data(tail).write(to: logFileURL, options: .atomic)
	}
}

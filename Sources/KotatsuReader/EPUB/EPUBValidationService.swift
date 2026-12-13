import Foundation
import ZIPFoundation

public struct EPUBValidationLimits: Sendable {
	public let maxArchiveBytes: Int64
	public let maxEntryCount: Int
	public let maxSingleEntryBytes: Int64
	public let maxTotalExtractedBytes: Int64

	public init(
		maxArchiveBytes: Int64 = 250 * 1024 * 1024,
		maxEntryCount: Int = 10_000,
		maxSingleEntryBytes: Int64 = 25 * 1024 * 1024,
		maxTotalExtractedBytes: Int64 = 500 * 1024 * 1024
	) {
		self.maxArchiveBytes = maxArchiveBytes
		self.maxEntryCount = maxEntryCount
		self.maxSingleEntryBytes = maxSingleEntryBytes
		self.maxTotalExtractedBytes = maxTotalExtractedBytes
	}

	public static let `default` = EPUBValidationLimits()
}

public enum EPUBValidationService {
	public static func validateArchiveFile(
		at url: URL,
		limits: EPUBValidationLimits = .default
	) throws {
		let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
		if let fileSize = attrs[.size] as? NSNumber, fileSize.int64Value > limits.maxArchiveBytes {
			throw EPUBError.archiveTooLarge
		}
		let handle = try FileHandle(forReadingFrom: url)
		defer { try? handle.close() }
		let header = handle.readData(ofLength: 4)
		guard header.count >= 4, header[0] == 0x50, header[1] == 0x4B else {
			throw EPUBError.invalidArchive
		}
	}

	public static func validateArchiveStructure(
		_ archive: Archive,
		limits: EPUBValidationLimits = .default
	) throws {
		var count = 0
		var totalUncompressed: Int64 = 0

		for entry in archive {
			count += 1
			if count > limits.maxEntryCount {
				throw EPUBError.entryLimitExceeded
			}
			if entry.type == .symlink {
				throw EPUBError.zipSlipDetected(entry.path)
			}
			_ = try sanitizeArchivePath(entry.path)
			let size = Int64(entry.uncompressedSize)
			if size > limits.maxSingleEntryBytes {
				throw EPUBError.extractionLimitExceeded
			}
			totalUncompressed += size
			if totalUncompressed > limits.maxTotalExtractedBytes {
				throw EPUBError.extractionLimitExceeded
			}
		}

		if let mimeEntry = archive["mimetype"] {
			var mimeData = Data()
			_ = try archive.extract(mimeEntry) { chunk in
				if Int64(mimeData.count + chunk.count) <= 256 {
					mimeData.append(chunk)
				}
			}
			let mime = String(data: mimeData, encoding: .utf8)?
				.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
			if !mime.isEmpty && mime != "application/epub+zip" {
				throw EPUBError.invalidMimeType(mime)
			}
		}
	}

	/// Sanitizes a ZIP entry path and rejects any path traversal (`..`), absolute paths, or null bytes.
	public static func sanitizeArchivePath(_ rawPath: String) throws -> String {
		guard !rawPath.contains("\0") else {
			throw EPUBError.zipSlipDetected(rawPath)
		}
		let normalizedSlashes = rawPath.replacingOccurrences(of: "\\", with: "/")
		if normalizedSlashes.hasPrefix("/") || normalizedSlashes.hasPrefix("~") {
			throw EPUBError.zipSlipDetected(rawPath)
		}
		if normalizedSlashes.count >= 2,
		   normalizedSlashes[normalizedSlashes.index(normalizedSlashes.startIndex, offsetBy: 1)] == ":" {
			throw EPUBError.zipSlipDetected(rawPath)
		}

		let components = normalizedSlashes.split(separator: "/", omittingEmptySubsequences: true)
		var stack: [Substring] = []
		for comp in components {
			if comp == "." { continue }
			if comp == ".." {
				throw EPUBError.zipSlipDetected(rawPath)
			}
			stack.append(comp)
		}
		return stack.joined(separator: "/")
	}

	/// Resolves a relative href against a base directory inside the EPUB root, blocking escapes or external schemes.
	public static func resolveInternalPath(
		_ href: String,
		relativeTo baseDirectory: String
	) throws -> (path: String, anchor: String?) {
		let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
		let lower = trimmed.lowercased()
		if lower.hasPrefix("http://") || lower.hasPrefix("https://")
			|| lower.hasPrefix("file://") || lower.hasPrefix("javascript:")
			|| lower.hasPrefix("data:") {
			throw EPUBError.externalResourceBlocked(href)
		}

		let parts = trimmed.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
		let rawFilePart = String(parts[0])
		let anchor = parts.count > 1 ? String(parts[1]) : nil
		let decoded = rawFilePart.removingPercentEncoding ?? rawFilePart

		if decoded.hasPrefix("/") || decoded.contains("\0") {
			throw EPUBError.zipSlipDetected(href)
		}

		var segments = baseDirectory
			.replacingOccurrences(of: "\\", with: "/")
			.split(separator: "/", omittingEmptySubsequences: true)
			.map(String.init)

		for comp in decoded.replacingOccurrences(of: "\\", with: "/").split(separator: "/", omittingEmptySubsequences: true) {
			if comp == "." { continue }
			if comp == ".." {
				if segments.isEmpty {
					throw EPUBError.zipSlipDetected(href)
				}
				segments.removeLast()
			} else {
				segments.append(String(comp))
			}
		}

		return (segments.joined(separator: "/"), anchor)
	}
}

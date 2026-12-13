import Foundation
import ZIPFoundation

public actor EPUBArchiveReader {
	private let archive: Archive
	private let limits: EPUBValidationLimits
	private var totalExtractedBytes: Int64 = 0

	public init(url: URL, limits: EPUBValidationLimits = .default) throws {
		try EPUBValidationService.validateArchiveFile(at: url, limits: limits)
		let opened: Archive
		do {
			opened = try Archive(url: url, accessMode: .read)
		} catch {
			throw EPUBError.invalidArchive
		}
		try EPUBValidationService.validateArchiveStructure(opened, limits: limits)
		self.archive = opened
		self.limits = limits
	}

	public init(data: Data, limits: EPUBValidationLimits = .default) throws {
		if Int64(data.count) > limits.maxArchiveBytes {
			throw EPUBError.archiveTooLarge
		}
		let opened: Archive
		do {
			opened = try Archive(data: data, accessMode: .read)
		} catch {
			throw EPUBError.invalidArchive
		}
		try EPUBValidationService.validateArchiveStructure(opened, limits: limits)
		self.archive = opened
		self.limits = limits
	}

	public func extractData(at rawPath: String) throws -> Data {
		let safePath = try EPUBValidationService.sanitizeArchivePath(rawPath)
		guard let entry = archive[safePath] else {
			throw EPUBError.resourceNotFound(safePath)
		}
		let declaredSize = Int64(entry.uncompressedSize)
		if declaredSize > limits.maxSingleEntryBytes || totalExtractedBytes + declaredSize > limits.maxTotalExtractedBytes {
			throw EPUBError.extractionLimitExceeded
		}

		var result = Data()
		do {
			_ = try archive.extract(entry) { chunk in
				let nextCount = Int64(result.count + chunk.count)
				if nextCount > self.limits.maxSingleEntryBytes || self.totalExtractedBytes + nextCount > self.limits.maxTotalExtractedBytes {
					throw EPUBError.extractionLimitExceeded
				}
				result.append(chunk)
			}
		} catch let epubErr as EPUBError {
			throw epubErr
		} catch {
			throw EPUBError.invalidArchive
		}

		totalExtractedBytes += Int64(result.count)
		return result
	}

	public func containsEntry(at rawPath: String) -> Bool {
		guard let safePath = try? EPUBValidationService.sanitizeArchivePath(rawPath) else {
			return false
		}
		return archive[safePath] != nil
	}
}

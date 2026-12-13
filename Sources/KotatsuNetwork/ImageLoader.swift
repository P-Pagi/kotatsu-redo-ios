import CryptoKit
import Foundation
import UIKit
import KotatsuCore

public protocol ImageLoading: Sendable {
	func loadImage(from url: URL, sourceName: String?) async throws -> UIImage
	func clearMemoryCache() async
	func clearDiskCache() async
	func diskCacheSizeBytes() async -> Int64
}

public actor ImageLoaderActor: ImageLoading {
	private let httpClient: any HTTPClientProtocol
	private let memoryCache: NSCache<NSString, UIImage>
	private let diskCacheDirectory: URL
	private let semaphore: AsyncSemaphore
	private var inFlightTasks: [String: Task<UIImage, Error>] = [:]
	private let logger = AppLogger(subsystem: .network, category: "ImageLoader")

	public init(
		httpClient: any HTTPClientProtocol,
		diskCacheDirectory: URL? = nil,
		memoryLimitBytes: Int = 64 * 1024 * 1024,
		maxConcurrentDownloads: Int = 6
	) {
		self.httpClient = httpClient
		let cache = NSCache<NSString, UIImage>()
		cache.totalCostLimit = memoryLimitBytes
		cache.countLimit = 250
		self.memoryCache = cache

		let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
			?? FileManager.default.temporaryDirectory
		self.diskCacheDirectory = diskCacheDirectory
			?? caches.appendingPathComponent("MangaCovers", isDirectory: true)
		self.semaphore = AsyncSemaphore(value: maxConcurrentDownloads)
		try? FileManager.default.createDirectory(at: self.diskCacheDirectory, withIntermediateDirectories: true)
	}

	public func loadImage(from url: URL, sourceName: String? = nil) async throws -> UIImage {
		if url.isFileURL {
			guard let image = ImageDownsampler.decodeImage(at: url) else {
				throw AppError.storage(message: "Corrupt local image at \(url.lastPathComponent)")
			}
			return image
		}

		let cacheKey = Self.cacheKey(for: url, sourceName: sourceName)
		if let cached = memoryCache.object(forKey: cacheKey as NSString) {
			return cached
		}

		let diskURL = diskCacheDirectory.appendingPathComponent(cacheKey, isDirectory: false)
		if let diskData = try? Data(contentsOf: diskURL), let image = UIImage(data: diskData) {
			memoryCache.setObject(image, forKey: cacheKey as NSString, cost: diskData.count)
			return image
		}

		if let existing = inFlightTasks[cacheKey] {
			return try await existing.value
		}

		let task = Task<UIImage, Error> {
			try await semaphore.withPermit {
				try Task.checkCancellation()
				let descriptor = HTTPRequestDescriptor(
					url: url,
					method: .get,
					headers: ["Accept": "image/avif,image/webp,image/apng,image/*,*/*;q=0.8"],
					timeoutInterval: 20,
					sourceName: sourceName
				)
				let response = try await httpClient.execute(descriptor)
				try Task.checkCancellation()
				guard let image = ImageDownsampler.decodeImage(from: response.data) else {
					throw AppError.network(underlying: "Invalid image data from \(url.absoluteString)", statusCode: response.statusCode)
				}
				try? response.data.write(to: diskURL, options: [.atomic])
				memoryCache.setObject(image, forKey: cacheKey as NSString, cost: response.data.count)
				return image
			}
		}

		inFlightTasks[cacheKey] = task
		defer { inFlightTasks.removeValue(forKey: cacheKey) }

		do {
			return try await task.value
		} catch {
			if Task.isCancelled {
				task.cancel()
				throw AppError.cancelled
			}
			logger.warning("Image load failed for \(url.absoluteString): \(error.localizedDescription)")
			throw error
		}
	}

	public func clearMemoryCache() {
		memoryCache.removeAllObjects()
	}

	public func clearDiskCache() {
		try? FileManager.default.removeItem(at: diskCacheDirectory)
		try? FileManager.default.createDirectory(at: diskCacheDirectory, withIntermediateDirectories: true)
	}

	public func diskCacheSizeBytes() -> Int64 {
		let fm = FileManager.default
		guard let files = try? fm.contentsOfDirectory(
			at: diskCacheDirectory,
			includingPropertiesForKeys: [.fileSizeKey],
			options: [.skipsHiddenFiles]
		) else {
			return 0
		}
		return files.reduce(0) { sum, url in
			let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
			return sum + Int64(size)
		}
	}

	private static func cacheKey(for url: URL, sourceName: String?) -> String {
		let raw = "\(sourceName ?? "")|\(url.absoluteString)"
		let digest = SHA256.hash(data: Data(raw.utf8))
		return digest.map { String(format: "%02x", $0) }.joined()
	}
}

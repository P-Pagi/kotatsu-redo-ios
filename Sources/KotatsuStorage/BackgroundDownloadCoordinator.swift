import Foundation
import KotatsuCore
import KotatsuDatabase

public protocol BackgroundDownloadEventHandling: AnyObject, Sendable {
	func handleBackgroundPageCompleted(
		taskIdentifier: Int,
		stagedFileURL: URL,
		httpStatusCode: Int?,
		headers: [String: String]
	) async
	func handleBackgroundTaskFailed(taskIdentifier: Int, error: Error) async
}

public protocol BackgroundSessionTaskProtocol: Sendable {
	var taskIdentifier: Int { get }
	func resume()
	func cancel()
}

extension URLSessionDownloadTask: BackgroundSessionTaskProtocol {}

public protocol BackgroundSessionProtocol: Sendable {
	func makeDownloadTask(with request: URLRequest) -> any BackgroundSessionTaskProtocol
	func fetchAllTasks() async -> [any BackgroundSessionTaskProtocol]
}

private final class SystemBackgroundSessionAdapter: BackgroundSessionProtocol, @unchecked Sendable {
	private let session: URLSession

	init(session: URLSession) {
		self.session = session
	}

	func makeDownloadTask(with request: URLRequest) -> any BackgroundSessionTaskProtocol {
		session.downloadTask(with: request)
	}

	func fetchAllTasks() async -> [any BackgroundSessionTaskProtocol] {
		await withCheckedContinuation { continuation in
			session.getAllTasks { tasks in
				continuation.resume(returning: tasks.compactMap { $0 as? URLSessionDownloadTask })
			}
		}
	}
}

/// Manages `URLSessionConfiguration.background` transfers, persistent task mappings,
/// synchronous staging of downloaded files, and `AppDelegate` background completion handoff.
///
/// iOS Platform Limitations:
/// - Background `URLSession` transfers continue when the app is suspended by iOS,
///   but iOS cancels all background tasks if the user force-quits the app from the App Switcher.
public final class BackgroundDownloadCoordinator: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
	public static let sessionIdentifier = "io.github.kotatsuredo.kotatsu.bgdownload"

	private let taskStore: any BackgroundDownloadTaskStoreProtocol
	private let stagingDirectory: URL
	private let logger = AppLogger(subsystem: .storage, category: "BackgroundDownload")
	private var sessionAdapter: (any BackgroundSessionProtocol)!
	private weak var eventHandler: (any BackgroundDownloadEventHandling)?
	private let lock = NSLock()
	private var completionHandler: (() -> Void)?
	private var pendingDelegateOperations = 0
	private var sessionFinishedAllEvents = false

	public init(
		taskStore: any BackgroundDownloadTaskStoreProtocol,
		stagingDirectory: URL? = nil,
		sessionAdapter: (any BackgroundSessionProtocol)? = nil
	) {
		self.taskStore = taskStore
		let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
			?? FileManager.default.temporaryDirectory
		self.stagingDirectory = stagingDirectory ?? caches.appendingPathComponent("BackgroundStaging", isDirectory: true)
		try? FileManager.default.createDirectory(at: self.stagingDirectory, withIntermediateDirectories: true)
		super.init()

		if let sessionAdapter {
			self.sessionAdapter = sessionAdapter
		} else {
			let config = URLSessionConfiguration.background(withIdentifier: Self.sessionIdentifier)
			config.isDiscretionary = false
			config.sessionSendsLaunchEvents = true
			let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
			self.sessionAdapter = SystemBackgroundSessionAdapter(session: session)
		}
	}

	public func attachEventHandler(_ handler: any BackgroundDownloadEventHandling) {
		self.eventHandler = handler
	}

	public func setBackgroundCompletionHandler(_ handler: @escaping () -> Void) {
		lock.lock()
		self.completionHandler = handler
		self.sessionFinishedAllEvents = false
		lock.unlock()
	}

	@discardableResult
	public func enqueuePageTask(
		request: URLRequest,
		mangaId: Int64,
		chapterId: Int64,
		pageIndex: Int,
		pageId: Int64,
		sourceName: String,
		attempt: Int = 1
	) async throws -> Int {
		if let existing = try await taskStore.find(mangaId: mangaId, chapterId: chapterId, pageIndex: pageIndex) {
			let activeIds = await activeTaskIdentifiers()
			if activeIds.contains(existing.taskIdentifier) {
				return existing.taskIdentifier
			}
			try? await taskStore.delete(taskIdentifier: existing.taskIdentifier)
		}

		let task = sessionAdapter.makeDownloadTask(with: request)
		let record = BackgroundDownloadTaskRecord(
			taskIdentifier: task.taskIdentifier,
			mangaId: mangaId,
			chapterId: chapterId,
			pageIndex: pageIndex,
			pageId: pageId,
			sourceName: sourceName,
			remoteURL: request.url?.absoluteString ?? "",
			attempt: attempt
		)
		try await taskStore.upsert(record)
		task.resume()
		return task.taskIdentifier
	}

	public func cancelChapterTasks(mangaId: Int64, chapterId: Int64) async {
		let records = (try? await taskStore.fetchForChapter(mangaId: mangaId, chapterId: chapterId)) ?? []
		let targetIds = Set(records.map(\.taskIdentifier))
		let tasks = await sessionAdapter.fetchAllTasks()
		for task in tasks where targetIds.contains(task.taskIdentifier) {
			task.cancel()
		}
		try? await taskStore.deleteForChapter(mangaId: mangaId, chapterId: chapterId)
	}

	public func cancelAllTasks() async {
		let tasks = await sessionAdapter.fetchAllTasks()
		for task in tasks {
			task.cancel()
		}
		try? await taskStore.deleteAll()
	}

	public func activeTaskIdentifiers() async -> Set<Int> {
		let tasks = await sessionAdapter.fetchAllTasks()
		return Set(tasks.map(\.taskIdentifier))
	}

	// MARK: - URLSessionDownloadDelegate

	public func urlSession(
		_ session: URLSession,
		downloadTask: URLSessionDownloadTask,
		didFinishDownloadingTo location: URL
	) {
		// Copy synchronously before iOS removes `location` upon return
		let taskId = downloadTask.taskIdentifier
		let stagedURL = stagingDirectory.appendingPathComponent("bg_\(taskId)_\(UUID().uuidString).part")
		do {
			if FileManager.default.fileExists(atPath: stagedURL.path) {
				try FileManager.default.removeItem(at: stagedURL)
			}
			try FileManager.default.copyItem(at: location, to: stagedURL)
		} catch {
			logger.error("Failed to stage background download for task \(taskId)", error: error)
			return
		}

		let httpResponse = downloadTask.response as? HTTPURLResponse
		var headers: [String: String] = [:]
		if let allFields = httpResponse?.allHeaderFields {
			for (k, v) in allFields {
				if let ks = k as? String, let vs = v as? String {
					headers[ks] = vs
				}
			}
		}

		beginDelegateOperation()
		Task {
			defer { self.endDelegateOperation() }
			await self.eventHandler?.handleBackgroundPageCompleted(
				taskIdentifier: taskId,
				stagedFileURL: stagedURL,
				httpStatusCode: httpResponse?.statusCode,
				headers: headers
			)
		}
	}

	public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		guard let error else { return }
		let taskId = task.taskIdentifier
		beginDelegateOperation()
		Task {
			defer { self.endDelegateOperation() }
			await self.eventHandler?.handleBackgroundTaskFailed(taskIdentifier: taskId, error: error)
		}
	}

	public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
		lock.lock()
		sessionFinishedAllEvents = true
		lock.unlock()
		flushCompletionHandlerIfReady()
	}

	private func beginDelegateOperation() {
		lock.lock()
		pendingDelegateOperations += 1
		lock.unlock()
	}

	private func endDelegateOperation() {
		lock.lock()
		pendingDelegateOperations = max(0, pendingDelegateOperations - 1)
		lock.unlock()
		flushCompletionHandlerIfReady()
	}

	private func flushCompletionHandlerIfReady() {
		lock.lock()
		let handler: (() -> Void)?
		if sessionFinishedAllEvents && pendingDelegateOperations == 0 {
			handler = completionHandler
			completionHandler = nil
			sessionFinishedAllEvents = false
		} else {
			handler = nil
		}
		lock.unlock()

		if let handler {
			DispatchQueue.main.async {
				handler()
			}
		}
	}
}

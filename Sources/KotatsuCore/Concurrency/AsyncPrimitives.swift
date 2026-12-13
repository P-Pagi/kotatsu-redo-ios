import Foundation

public actor AsyncSemaphore {
	private var value: Int
	private var waiters: [CheckedContinuation<Void, Never>] = []

	public init(value: Int) {
		self.value = max(1, value)
	}

	public func acquire() async {
		if value > 0 {
			value -= 1
			return
		}
		await withCheckedContinuation { continuation in
			waiters.append(continuation)
		}
	}

	public func release() {
		if !waiters.isEmpty {
			let next = waiters.removeFirst()
			next.resume()
		} else {
			value += 1
		}
	}

	public func withPermit<T: Sendable>(_ operation: @Sendable () async throws -> T) async rethrows -> T {
		await acquire()
		defer { release() }
		return try await operation()
	}
}

public actor MultiMutexActor<Key: Hashable & Sendable> {
	private var locks: [Key: AsyncSemaphore] = [:]

	public init() {}

	public func withLock<T: Sendable>(for key: Key, operation: @Sendable () async throws -> T) async rethrows -> T {
		let semaphore = locks[key] ?? {
			let created = AsyncSemaphore(value: 1)
			locks[key] = created
			return created
		}()
		return try await semaphore.withPermit(operation)
	}
}

public actor MemoryContentCacheActor<Key: Hashable & Sendable, Value: Sendable> {
	private struct Entry {
		let value: Value
		let expiresAt: Date
	}

	private var storage: [Key: Entry] = [:]
	private let ttl: TimeInterval

	public init(ttl: TimeInterval = 300) {
		self.ttl = ttl
	}

	public func get(_ key: Key) -> Value? {
		guard let entry = storage[key] else { return nil }
		if entry.expiresAt < Date() {
			storage.removeValue(forKey: key)
			return nil
		}
		return entry.value
	}

	public func set(_ value: Value, for key: Key) {
		storage[key] = Entry(value: value, expiresAt: Date().addingTimeInterval(ttl))
	}

	public func removeAll() {
		storage.removeAll()
	}
}

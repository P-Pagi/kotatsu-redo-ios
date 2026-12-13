import Foundation
import Observation
import KotatsuDatabase

@Observable
@MainActor
public final class EraseMaskManager {
	public static let pageHiddenMarkerStrokeId = "__page_hidden__"

	public var isScribbleMode: Bool = false
	public var brushSize: Double = 0.035 {
		didSet {
			let clamped = EraseStroke.clampedBrushWidth(brushSize)
			if brushSize != clamped {
				brushSize = clamped
			}
		}
	}
	public var colorMode: EraseMaskColorMode = .backgroundMatch

	public private(set) var pageStates: [ErasePageKey: PageEraseMaskState] = [:]
	private var undoStacks: [ErasePageKey: [PageEraseMaskState]] = [:]
	private var redoStacks: [ErasePageKey: [PageEraseMaskState]] = [:]
	private var persistTasks: [ErasePageKey: Task<Void, Never>] = [:]

	private let store: (any EraseMaskStoreProtocol)?

	public init(store: (any EraseMaskStoreProtocol)? = nil) {
		self.store = store
	}

	public func state(for key: ErasePageKey) -> PageEraseMaskState {
		pageStates[key] ?? .empty
	}

	public func canUndo(for key: ErasePageKey) -> Bool {
		!(undoStacks[key]?.isEmpty ?? true)
	}

	public func canRedo(for key: ErasePageKey) -> Bool {
		!(redoStacks[key]?.isEmpty ?? true)
	}

	public func loadMasks(mangaId: Int64, chapterId: Int64) async {
		guard let store else { return }
		do {
			let records = try await store.fetchMasks(mangaId: mangaId, chapterId: chapterId)
			var grouped: [ErasePageKey: [EraseMaskRecord]] = [:]
			for record in records {
				let key = ErasePageKey(
					mangaId: record.mangaId,
					chapterId: record.chapterId,
					pageIndex: record.pageIndex
				)
				grouped[key, default: []].append(record)
			}

			for (key, pageRecords) in grouped {
				var strokes: [EraseStroke] = []
				var isPageHidden = false
				var isMaskVisible = true

				for record in pageRecords {
					if record.isPageHidden {
						isPageHidden = true
					}
					isMaskVisible = isMaskVisible && record.isVisible

					if record.strokeId == Self.pageHiddenMarkerStrokeId {
						continue
					}
					guard let points = EraseStroke.decodePoints(from: record.strokeJson), !points.isEmpty else {
						continue
					}
					let uuid = UUID(uuidString: record.strokeId) ?? UUID()
					let mode = EraseMaskColorMode(rawValue: record.colorMode) ?? .backgroundMatch
					strokes.append(
						EraseStroke(
							id: uuid,
							points: points,
							normalizedBrushWidth: record.brushSize,
							colorMode: mode,
							isVisible: record.isVisible
						)
					)
				}

				if !strokes.isEmpty || isPageHidden {
					pageStates[key] = PageEraseMaskState(
						strokes: strokes,
						isPageHidden: isPageHidden,
						isMaskVisible: isMaskVisible
					)
				}
			}
		} catch {
			// Preserve existing in-memory state if database load fails
		}
	}

	public func commitStroke(_ stroke: EraseStroke, for key: ErasePageKey, pageUrlHash: String = "") {
		guard !stroke.points.isEmpty else { return }
		let current = state(for: key)
		pushUndoSnapshot(current, for: key)
		var next = current
		next.strokes.append(stroke)
		next.isMaskVisible = true
		pageStates[key] = next
		persist(next, for: key, pageUrlHash: pageUrlHash)
	}

	public func toggleHidePage(for key: ErasePageKey, pageUrlHash: String = "") {
		let current = state(for: key)
		pushUndoSnapshot(current, for: key)
		var next = current
		next.isPageHidden.toggle()
		if next.isPageHidden {
			next.isMaskVisible = true
		}
		applyState(next, for: key, pageUrlHash: pageUrlHash)
	}

	public func toggleMaskVisibility(for key: ErasePageKey, pageUrlHash: String = "") {
		let current = state(for: key)
		guard !current.isEmpty else { return }
		pushUndoSnapshot(current, for: key)
		var next = current
		next.isMaskVisible.toggle()
		applyState(next, for: key, pageUrlHash: pageUrlHash)
	}

	public func undo(for key: ErasePageKey, pageUrlHash: String = "") {
		guard var stack = undoStacks[key], let previous = stack.popLast() else { return }
		undoStacks[key] = stack
		let current = state(for: key)
		redoStacks[key, default: []].append(current)
		applyState(previous, for: key, pageUrlHash: pageUrlHash)
	}

	public func redo(for key: ErasePageKey, pageUrlHash: String = "") {
		guard var stack = redoStacks[key], let restored = stack.popLast() else { return }
		redoStacks[key] = stack
		let current = state(for: key)
		undoStacks[key, default: []].append(current)
		applyState(restored, for: key, pageUrlHash: pageUrlHash)
	}

	public func clearMask(for key: ErasePageKey) {
		let current = state(for: key)
		guard !current.isEmpty else { return }
		pushUndoSnapshot(current, for: key)
		pageStates.removeValue(forKey: key)
		guard let store else { return }
		let previousTask = persistTasks[key]
		persistTasks[key] = Task {
			await previousTask?.value
			try? await store.clearPageMasks(
				mangaId: key.mangaId,
				chapterId: key.chapterId,
				pageIndex: key.pageIndex
			)
		}
	}

	public func clearSessionState() {
		pageStates.removeAll()
		undoStacks.removeAll()
		redoStacks.removeAll()
		persistTasks.removeAll()
		isScribbleMode = false
	}

	private func pushUndoSnapshot(_ snapshot: PageEraseMaskState, for key: ErasePageKey) {
		undoStacks[key, default: []].append(snapshot)
		redoStacks[key] = []
	}

	private func applyState(_ state: PageEraseMaskState, for key: ErasePageKey, pageUrlHash: String) {
		if state.isEmpty {
			pageStates.removeValue(forKey: key)
		} else {
			pageStates[key] = state
		}
		persist(state, for: key, pageUrlHash: pageUrlHash)
	}

	private func persist(_ state: PageEraseMaskState, for key: ErasePageKey, pageUrlHash: String) {
		guard let store else { return }
		let now = Int64(Date().timeIntervalSince1970 * 1000)

		let previousTask = persistTasks[key]
		if state.isEmpty {
			persistTasks[key] = Task {
				await previousTask?.value
				try? await store.clearPageMasks(
					mangaId: key.mangaId,
					chapterId: key.chapterId,
					pageIndex: key.pageIndex
				)
			}
			return
		}

		var records: [EraseMaskRecord] = state.strokes.compactMap { stroke in
			guard let json = EraseStroke.encodePoints(stroke.points) else { return nil }
			return EraseMaskRecord(
				mangaId: key.mangaId,
				chapterId: key.chapterId,
				pageIndex: key.pageIndex,
				pageUrlHash: pageUrlHash,
				strokeId: stroke.id.uuidString,
				strokeJson: json,
				brushSize: stroke.normalizedBrushWidth,
				colorMode: stroke.colorMode.rawValue,
				isPageHidden: state.isPageHidden,
				isVisible: state.isMaskVisible,
				createdAt: now,
				updatedAt: now
			)
		}

		if state.isPageHidden && records.isEmpty {
			records.append(
				EraseMaskRecord(
					mangaId: key.mangaId,
					chapterId: key.chapterId,
					pageIndex: key.pageIndex,
					pageUrlHash: pageUrlHash,
					strokeId: Self.pageHiddenMarkerStrokeId,
					strokeJson: "[]",
					brushSize: brushSize,
					colorMode: colorMode.rawValue,
					isPageHidden: true,
					isVisible: state.isMaskVisible,
					createdAt: now,
					updatedAt: now
				)
			)
		}

		let recordsToSave = records
		persistTasks[key] = Task {
			await previousTask?.value
			try? await store.replacePageMasks(
				mangaId: key.mangaId,
				chapterId: key.chapterId,
				pageIndex: key.pageIndex,
				records: recordsToSave
			)
		}
	}
}

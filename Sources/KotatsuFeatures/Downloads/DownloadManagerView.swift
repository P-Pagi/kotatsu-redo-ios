import Foundation
import Observation
import SwiftUI
import KotatsuCore
import KotatsuDatabase
import KotatsuStorage

@Observable
@MainActor
public final class DownloadManagerViewModel {
	public var jobs: [DownloadChapterRecord] = []
	public var errorMessage: String?

	private let downloadManager: DownloadManagerActor
	private let mangaStore: any MangaStoreProtocol
	private let chaptersStore: any ChaptersStoreProtocol

	public init(
		downloadManager: DownloadManagerActor,
		mangaStore: any MangaStoreProtocol,
		chaptersStore: any ChaptersStoreProtocol
	) {
		self.downloadManager = downloadManager
		self.mangaStore = mangaStore
		self.chaptersStore = chaptersStore
	}

	public func observe() async {
		await downloadManager.reconcileOnStartup()
		do {
			for try await updated in downloadManager.observeDownloads() {
				self.jobs = updated
			}
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	public func pause(_ record: DownloadChapterRecord) async {
		try? await downloadManager.pause(mangaId: record.mangaId, chapterId: record.chapterId)
	}

	public func cancel(_ record: DownloadChapterRecord) async {
		try? await downloadManager.cancel(mangaId: record.mangaId, chapterId: record.chapterId)
	}

	public func delete(_ record: DownloadChapterRecord) async {
		do {
			try await downloadManager.deleteChapter(mangaId: record.mangaId, chapterId: record.chapterId)
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	public func retryOrResume(_ record: DownloadChapterRecord) async {
		guard let manga = try? await mangaStore.findDomain(mangaId: record.mangaId),
		      let chapter = manga.chapters?.first(where: { $0.id == record.chapterId }) else {
			return
		}
		try? await downloadManager.resume(manga: manga, chapter: chapter)
	}
}

public struct DownloadProgressView: View {
	private let downloaded: Int
	private let total: Int

	public init(downloaded: Int, total: Int) {
		self.downloaded = downloaded
		self.total = total
	}

	public var body: some View {
		if total > 0 {
			ProgressView(value: Double(downloaded), total: Double(total))
				.tint(AppTheme.textPrimary)
		} else {
			ProgressView()
				.scaleEffect(0.8)
		}
	}
}

public struct DownloadChapterRow: View {
	private let record: DownloadChapterRecord
	private let onPause: () -> Void
	private let onResume: () -> Void
	private let onCancel: () -> Void
	private let onDelete: () -> Void

	public init(
		record: DownloadChapterRecord,
		onPause: @escaping () -> Void,
		onResume: @escaping () -> Void,
		onCancel: @escaping () -> Void,
		onDelete: @escaping () -> Void
	) {
		self.record = record
		self.onPause = onPause
		self.onResume = onResume
		self.onCancel = onCancel
		self.onDelete = onDelete
	}

	public var body: some View {
		VStack(alignment: .leading, spacing: 6) {
			HStack {
				Text(record.chapterName)
					.font(AppTypography.bodyMedium)
					.foregroundStyle(AppTheme.textPrimary)
					.lineLimit(1)
				Spacer()
				Text(record.downloadStatus.displayTitle)
					.font(AppTypography.micro)
					.foregroundStyle(record.downloadStatus == .failed ? AppTheme.destructive : AppTheme.textSecondary)
			}

			if record.downloadStatus == .downloading || record.downloadStatus == .queued {
				DownloadProgressView(downloaded: record.downloadedPages, total: record.totalPages)
			}

			HStack {
				if record.totalPages > 0 {
					Text("\(record.downloadedPages)/\(record.totalPages) pages")
						.font(AppTypography.micro)
						.foregroundStyle(AppTheme.textTertiary)
				}
				if record.byteSize > 0 {
					Text(ByteCountFormatter.string(fromByteCount: record.byteSize, countStyle: .file))
						.font(AppTypography.micro)
						.foregroundStyle(AppTheme.textTertiary)
				}
				Spacer()
				actionButtons
			}

			if let error = record.errorMessage {
				Text(error)
					.font(AppTypography.micro)
					.foregroundStyle(AppTheme.destructive)
					.lineLimit(2)
			}
		}
		.padding(.vertical, 4)
	}

	@ViewBuilder
	private var actionButtons: some View {
		switch record.downloadStatus {
		case .downloading, .queued:
			Button("Pause", action: onPause)
				.font(AppTypography.caption)
			Button("Cancel", action: onCancel)
				.font(AppTypography.caption)
				.foregroundStyle(AppTheme.destructive)
		case .paused, .failed, .cancelled:
			Button("Retry", action: onResume)
				.font(AppTypography.caption)
			Button("Delete", action: onDelete)
				.font(AppTypography.caption)
				.foregroundStyle(AppTheme.destructive)
		case .completed:
			Button("Delete", action: onDelete)
				.font(AppTypography.caption)
				.foregroundStyle(AppTheme.destructive)
		}
	}
}

public struct DownloadManagerView: View {
	@State private var viewModel: DownloadManagerViewModel

	public init(viewModel: DownloadManagerViewModel) {
		self._viewModel = State(initialValue: viewModel)
	}

	public var body: some View {
		Group {
			if viewModel.jobs.isEmpty {
				EmptyStateView(
					systemImage: "arrow.down.circle",
					title: "No Downloads",
					message: "Chapters you download for offline reading will appear here."
				)
			} else {
				List {
					ForEach(viewModel.jobs) { record in
						DownloadChapterRow(
							record: record,
							onPause: { Task { await viewModel.pause(record) } },
							onResume: { Task { await viewModel.retryOrResume(record) } },
							onCancel: { Task { await viewModel.cancel(record) } },
							onDelete: { Task { await viewModel.delete(record) } }
						)
					}
				}
				.listStyle(.plain)
			}
		}
		.background(AppTheme.backgroundPrimary)
		.navigationTitle("Downloads")
		.navigationBarTitleDisplayMode(.inline)
		.task {
			await viewModel.observe()
		}
	}
}

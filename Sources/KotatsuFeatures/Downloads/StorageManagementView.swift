import Foundation
import Observation
import SwiftUI
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork
import KotatsuStorage

@Observable
@MainActor
public final class StorageManagementViewModel {
	public var summary: StorageUsageSummary?
	public var downloadedRecords: [DownloadChapterRecord] = []
	public var errorMessage: String?

	private let storageManager: OfflineStorageManager
	private let downloadManager: DownloadManagerActor
	private let downloadStore: any DownloadStoreProtocol
	private let imageLoader: any ImageLoading

	public init(
		storageManager: OfflineStorageManager,
		downloadManager: DownloadManagerActor,
		downloadStore: any DownloadStoreProtocol,
		imageLoader: any ImageLoading
	) {
		self.storageManager = storageManager
		self.downloadManager = downloadManager
		self.downloadStore = downloadStore
		self.imageLoader = imageLoader
	}

	public func refresh() async {
		let all = (try? await downloadStore.fetchAll()) ?? []
		let completed = all.filter { $0.downloadStatus == .completed }
		self.downloadedRecords = completed

		let downloadBytes = await storageManager.calculateDownloadDirectoryBytes()
		let cacheBytes = await imageLoader.diskCacheSizeBytes()
		let mangaCount = Set(completed.map(\.mangaId)).count

		summary = StorageUsageSummary(
			totalDownloadBytes: downloadBytes,
			downloadedChaptersCount: completed.count,
			downloadedMangaCount: mangaCount,
			imageCacheBytes: cacheBytes
		)
	}

	public func clearImageCache() async {
		await imageLoader.clearMemoryCache()
		await imageLoader.clearDiskCache()
		await refresh()
	}

	public func deleteAllDownloads() async {
		do {
			try await downloadManager.deleteAll()
			await refresh()
		} catch {
			errorMessage = error.localizedDescription
		}
	}

	public func deleteMangaDownloads(mangaId: Int64) async {
		do {
			try await downloadManager.deleteManga(mangaId: mangaId)
			await refresh()
		} catch {
			errorMessage = error.localizedDescription
		}
	}
}

public struct StorageManagementView: View {
	@State private var viewModel: StorageManagementViewModel
	@State private var confirmDeleteAll = false

	public init(viewModel: StorageManagementViewModel) {
		self._viewModel = State(initialValue: viewModel)
	}

	public var body: some View {
		List {
			if let summary = viewModel.summary {
				Section("Storage Overview") {
					row("Offline Downloads", value: formatBytes(summary.totalDownloadBytes))
					row("Downloaded Chapters", value: "\(summary.downloadedChaptersCount)")
					row("Manga with Downloads", value: "\(summary.downloadedMangaCount)")
					row("Image Cache", value: formatBytes(summary.imageCacheBytes))
				}

				Section("Cleanup") {
					Button("Clear Image Cache") {
						Task { await viewModel.clearImageCache() }
					}
					Button("Delete All Offline Downloads", role: .destructive) {
						confirmDeleteAll = true
					}
					.disabled(summary.downloadedChaptersCount == 0)
				}
			}
		}
		.navigationTitle("Storage Management")
		.navigationBarTitleDisplayMode(.inline)
		.refreshable {
			await viewModel.refresh()
		}
		.task {
			await viewModel.refresh()
		}
		.confirmationDialog(
			"Delete all offline downloads?",
			isPresented: $confirmDeleteAll,
			titleVisibility: .visible
		) {
			Button("Delete All", role: .destructive) {
				Task { await viewModel.deleteAllDownloads() }
			}
			Button("Cancel", role: .cancel) {}
		} message: {
			Text("This removes all downloaded chapters from device storage. Your reading history and library remain intact.")
		}
	}

	private func row(_ title: String, value: String) -> some View {
		HStack {
			Text(title)
				.font(AppTypography.body)
				.foregroundStyle(AppTheme.textPrimary)
			Spacer()
			Text(value)
				.font(AppTypography.bodyMedium)
				.foregroundStyle(AppTheme.textSecondary)
		}
	}

	private func formatBytes(_ bytes: Int64) -> String {
		ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
	}
}

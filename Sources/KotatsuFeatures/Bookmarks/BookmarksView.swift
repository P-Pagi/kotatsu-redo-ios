import Foundation
import Observation
import SwiftUI
import KotatsuCore
import KotatsuDatabase

@Observable
@MainActor
public final class BookmarksViewModel {
	public var entries: [BookmarkEntry] = []
	public var selectedMangaId: Int64? = nil
	public var isLoading: Bool = false

	private let bookmarksStore: any BookmarksStoreProtocol

	public init(bookmarksStore: any BookmarksStoreProtocol) {
		self.bookmarksStore = bookmarksStore
	}

	public var distinctManga: [(id: Int64, title: String)] {
		var seen: Set<Int64> = []
		return entries.compactMap { entry in
			guard seen.insert(entry.bookmark.mangaId).inserted else { return nil }
			return (entry.bookmark.mangaId, entry.mangaTitle)
		}
	}

	public func load() async {
		isLoading = true
		entries = (try? await bookmarksStore.fetchAllEntries(mangaIdFilter: selectedMangaId)) ?? []
		isLoading = false
	}

	public func delete(_ entry: BookmarkEntry) async {
		try? await bookmarksStore.delete(mangaId: entry.bookmark.mangaId, pageId: entry.bookmark.pageId)
		await load()
	}
}

public struct BookmarksView: View {
	@State private var viewModel: BookmarksViewModel
	private let router: AppRouter

	public init(viewModel: BookmarksViewModel, router: AppRouter) {
		self._viewModel = State(initialValue: viewModel)
		self.router = router
	}

	public var body: some View {
		VStack(spacing: 0) {
			if viewModel.isLoading && viewModel.entries.isEmpty {
				LoadingView(message: "Loading bookmarks...")
			} else if viewModel.entries.isEmpty {
				EmptyStateView(
					systemImage: "bookmark",
					title: "No Bookmarks",
					message: "Bookmark manga or chapters from the details or reader screen."
				)
			} else {
				List {
					ForEach(viewModel.entries) { entry in
						Button {
							if entry.isChapterAvailable {
								router.push(
									.reader(
										mangaId: entry.bookmark.mangaId,
										chapterId: entry.bookmark.chapterId == 0 ? nil : entry.bookmark.chapterId,
										page: entry.bookmark.page
									)
								)
							}
						} label: {
							HStack {
								VStack(alignment: .leading, spacing: 3) {
									Text(entry.mangaTitle)
										.font(AppTypography.bodyMedium)
										.foregroundStyle(AppTheme.textPrimary)
									Text(entry.chapterTitle ?? "Page \(entry.bookmark.page + 1)")
										.font(AppTypography.caption)
										.foregroundStyle(entry.isChapterAvailable ? AppTheme.textSecondary : AppTheme.destructive)
									if !entry.isChapterAvailable {
										Text("Chapter no longer available in cache")
											.font(AppTypography.micro)
											.foregroundStyle(AppTheme.destructive)
									}
								}
								Spacer()
								Text(Date(timeIntervalSince1970: TimeInterval(entry.bookmark.createdAt) / 1000), style: .date)
									.font(AppTypography.micro)
									.foregroundStyle(AppTheme.textTertiary)
							}
						}
						.buttonStyle(.plain)
						.swipeActions(edge: .trailing) {
							Button("Delete", role: .destructive) {
								Task { await viewModel.delete(entry) }
							}
						}
					}
				}
				.listStyle(.plain)
			}
		}
		.background(AppTheme.backgroundPrimary)
		.navigationTitle("Bookmarks")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			if !viewModel.distinctManga.isEmpty {
				ToolbarItem(placement: .primaryAction) {
					Menu {
						Button("All Manga") {
							viewModel.selectedMangaId = nil
							Task { await viewModel.load() }
						}
						ForEach(viewModel.distinctManga, id: \.id) { item in
							Button(item.title) {
								viewModel.selectedMangaId = item.id
								Task { await viewModel.load() }
							}
						}
					} label: {
						Image(systemName: "line.3.horizontal.decrease.circle")
					}
				}
			}
		}
		.task {
			await viewModel.load()
		}
	}
}

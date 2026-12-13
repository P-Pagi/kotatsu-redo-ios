import SwiftUI
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork

public struct HomeView: View {
	private let router: AppRouter
	private let historyStore: any HistoryStoreProtocol
	private let favouritesStore: any FavouritesStoreProtocol
	private let imageLoader: any ImageLoading

	@State private var recentHistory: [HistoryEntry] = []
	@State private var libraryEntries: [LibraryMangaEntry] = []
	@State private var isLoading = false
	@State private var errorMessage: String?

	public init(
		router: AppRouter,
		historyStore: any HistoryStoreProtocol,
		favouritesStore: any FavouritesStoreProtocol,
		imageLoader: any ImageLoading
	) {
		self.router = router
		self.historyStore = historyStore
		self.favouritesStore = favouritesStore
		self.imageLoader = imageLoader
	}

	public var body: some View {
		VStack(spacing: 0) {
			AppNavigationBar(title: "Home", subtitle: "Updates & Continue Reading") {
				Button {
					router.push(.search(query: nil))
				} label: {
					Image(systemName: "magnifyingglass")
						.font(.system(size: 16, weight: .medium))
						.foregroundStyle(AppTheme.textPrimary)
				}
				.buttonStyle(.plain)
				.accessibilityIdentifier("home.searchButton")
			}

			if isLoading && recentHistory.isEmpty && libraryEntries.isEmpty {
				LoadingView(message: "Loading home...")
			} else if let errorMessage, recentHistory.isEmpty && libraryEntries.isEmpty {
				ErrorStateView(message: errorMessage) {
					Task { await load() }
				}
			} else if recentHistory.isEmpty && libraryEntries.isEmpty {
				VStack(spacing: AppSpacing.md) {
					EmptyStateView(
						systemImage: "house",
						title: "No Recent Updates",
						message: "Open Discover or Search to start reading manga."
					)

					HStack(spacing: AppSpacing.sm) {
						AppButton("Browse Discover", systemImage: "safari", variant: .primary) {
							router.selectTab(.discover)
						}
						AppButton("Search", systemImage: "magnifyingglass", variant: .secondary) {
							router.push(.search(query: nil))
						}
					}
					.padding(.horizontal, AppSpacing.md)
					.padding(.bottom, AppSpacing.lg)
				}
			} else {
				ScrollView {
					VStack(alignment: .leading, spacing: AppSpacing.lg) {
						if !recentHistory.isEmpty {
							VStack(alignment: .leading, spacing: AppSpacing.sm) {
								HStack {
									Text("Continue Reading")
										.font(AppTypography.sectionTitle)
										.foregroundStyle(AppTheme.textPrimary)
									Spacer()
									Button("See All") {
										router.selectTab(.history)
									}
									.font(AppTypography.caption)
									.foregroundStyle(AppTheme.textSecondary)
								}
								.padding(.horizontal, AppSpacing.md)

								ScrollView(.horizontal, showsIndicators: false) {
									HStack(spacing: AppSpacing.sm) {
										ForEach(recentHistory) { entry in
											Button {
												router.push(.reader(mangaId: entry.mangaId, chapterId: entry.chapterId, page: entry.page))
											} label: {
												VStack(alignment: .leading, spacing: AppSpacing.xs) {
													MangaCoverImageView(
														urlString: entry.coverUrl,
														sourceName: entry.sourceName,
														imageLoader: imageLoader
													)
													.frame(width: 112, height: 158)
													.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))

													Text(entry.mangaTitle)
														.font(AppTypography.caption)
														.fontWeight(.medium)
														.foregroundStyle(AppTheme.textPrimary)
														.lineLimit(2)

													Text("\(entry.chapterLabel ?? "Page \(entry.page + 1)") • \(Int((entry.percent * 100).rounded()))%")
														.font(AppTypography.micro)
														.foregroundStyle(AppTheme.textSecondary)
														.lineLimit(1)
												}
												.frame(width: 112, alignment: .leading)
											}
											.buttonStyle(.plain)
										}
									}
									.padding(.horizontal, AppSpacing.md)
								}
							}
						}

						if !libraryEntries.isEmpty {
							VStack(alignment: .leading, spacing: AppSpacing.sm) {
								HStack {
									Text("From Your Library")
										.font(AppTypography.sectionTitle)
										.foregroundStyle(AppTheme.textPrimary)
									Spacer()
									Button("Open Library") {
										router.selectTab(.library)
									}
									.font(AppTypography.caption)
									.foregroundStyle(AppTheme.textSecondary)
								}
								.padding(.horizontal, AppSpacing.md)

								VStack(spacing: AppSpacing.xs) {
									ForEach(libraryEntries.prefix(10)) { entry in
										Button {
											router.push(.mangaDetails(mangaId: entry.manga.id))
										} label: {
											HStack(spacing: AppSpacing.sm) {
												MangaCoverImageView(
													urlString: entry.manga.coverUrl,
													sourceName: entry.manga.sourceName,
													imageLoader: imageLoader
												)
												.frame(width: 48, height: 68)
												.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))

												VStack(alignment: .leading, spacing: 3) {
													Text(entry.manga.title)
														.font(AppTypography.bodyMedium)
														.foregroundStyle(AppTheme.textPrimary)
														.lineLimit(1)
													if let latest = entry.latestChapterTitle {
														Text(latest)
															.font(AppTypography.caption)
															.foregroundStyle(AppTheme.textSecondary)
															.lineLimit(1)
													}
													Text("\(entry.totalChapters) Chapters")
														.font(AppTypography.micro)
														.foregroundStyle(AppTheme.textTertiary)
												}

												Spacer()
												Image(systemName: "chevron.right")
													.font(.system(size: 13, weight: .medium))
													.foregroundStyle(AppTheme.textTertiary)
											}
											.padding(AppSpacing.sm)
											.background(AppTheme.backgroundSecondary)
											.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
										}
										.buttonStyle(.plain)
									}
								}
								.padding(.horizontal, AppSpacing.md)
							}
						}
					}
					.padding(.vertical, AppSpacing.md)
				}
				.refreshable {
					await load()
				}
			}
		}
		.background(AppTheme.backgroundPrimary)
		.task {
			await load()
		}
		.onChange(of: router.presentedReader) { _, newValue in
			if newValue == nil {
				Task { await load() }
			}
		}
	}

	@MainActor
	private func load() async {
		isLoading = true
		errorMessage = nil
		do {
			async let historyTask = historyStore.listRecentEntries(limit: 12)
			async let libraryTask = favouritesStore.fetchLibraryEntries(categoryId: nil)
			recentHistory = try await historyTask
			libraryEntries = try await libraryTask
		} catch {
			errorMessage = error.localizedDescription
		}
		isLoading = false
	}
}

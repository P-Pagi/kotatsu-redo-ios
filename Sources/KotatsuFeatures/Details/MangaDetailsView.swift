import SwiftUI
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork
import KotatsuParsers

public struct MangaDetailsView: View {
	@State private var viewModel: MangaDetailsViewModel
	@State private var isDescriptionExpanded = false
	@State private var showCategorySheet = false
	private let router: AppRouter
	private let imageLoader: any ImageLoading

	public init(
		viewModel: MangaDetailsViewModel,
		router: AppRouter,
		imageLoader: any ImageLoading
	) {
		self._viewModel = State(initialValue: viewModel)
		self.router = router
		self.imageLoader = imageLoader
	}

	public var body: some View {
		Group {
			if let snapshot = viewModel.snapshot {
				content(snapshot)
			} else if viewModel.isLoading {
				LoadingView(message: "Loading manga details...")
			} else if let error = viewModel.errorMessage {
				ErrorStateView(message: error) {
					Task { await viewModel.load(forceRefresh: true) }
				}
			} else {
				EmptyStateView(
					systemImage: "book.closed",
					title: "Unavailable",
					message: "Manga details could not be loaded."
				)
			}
		}
		.background(AppTheme.backgroundPrimary)
		.navigationTitle(viewModel.snapshot?.manga.title ?? "Details")
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			ToolbarItemGroup(placement: .primaryAction) {
				if !viewModel.displayedChapters.isEmpty {
					Button {
						Task { await viewModel.downloadAllDisplayedChapters() }
					} label: {
						Image(systemName: "arrow.down.circle")
					}
				}
				Button {
					Task { await viewModel.load(forceRefresh: true) }
				} label: {
					Image(systemName: "arrow.clockwise")
				}
			}
		}
		.task {
			await viewModel.load()
		}
		.onChange(of: router.presentedReader) { _, newValue in
			if newValue == nil {
				Task { await viewModel.refreshLocalState() }
			}
		}
		.sheet(isPresented: $showCategorySheet) {
			CategoryPickerSheet(
				categories: viewModel.categories,
				selectedIds: viewModel.snapshot?.favouriteCategoryIds ?? []
			) { updated in
				Task { await viewModel.setFavouriteCategories(updated) }
			}
		}
	}

	@ViewBuilder
	private func content(_ snapshot: MangaDetailsSnapshot) -> some View {
		let manga = snapshot.manga
		let chapters = viewModel.displayedChapters

		ScrollView {
			VStack(alignment: .leading, spacing: AppSpacing.md) {
				if snapshot.isSourceUnavailable {
					AppCard {
						HStack(spacing: AppSpacing.xs) {
							Image(systemName: "exclamationmark.circle")
								.foregroundStyle(AppTheme.destructive)
							Text("This title is no longer available on \(manga.sourceName). Showing cached details.")
								.font(AppTypography.caption)
								.foregroundStyle(AppTheme.textSecondary)
						}
					}
				}

				HStack(alignment: .top, spacing: AppSpacing.md) {
					MangaCoverImageView(
						urlString: manga.largeCoverUrl ?? manga.coverUrl,
						sourceName: manga.sourceName,
						imageLoader: imageLoader
					)
					.frame(width: 112)

					VStack(alignment: .leading, spacing: 6) {
						Text(manga.title)
							.font(AppTypography.pageTitle)
							.foregroundStyle(AppTheme.textPrimary)

						if let alt = manga.altTitles.first, !alt.isEmpty {
							Text(alt)
								.font(AppTypography.caption)
								.foregroundStyle(AppTheme.textSecondary)
								.lineLimit(2)
						}

						if !manga.authors.isEmpty {
							Text(manga.authors.sorted().joined(separator: ", "))
								.font(AppTypography.bodyMedium)
								.foregroundStyle(AppTheme.textSecondary)
						}

						HStack(spacing: AppSpacing.xs) {
							if let state = manga.state {
								badge(state.rawValue.capitalized)
							}
							badge(manga.sourceName)
							if manga.rating >= 0 {
								badge(String(format: "%.1f", manga.rating * 10))
							}
						}
						.padding(.top, 2)
					}
				}

				actionRow(snapshot: snapshot, chapters: chapters)

				if let desc = manga.description, !desc.isEmpty {
					VStack(alignment: .leading, spacing: 4) {
						Text(desc)
							.font(AppTypography.body)
							.foregroundStyle(AppTheme.textPrimary)
							.lineLimit(isDescriptionExpanded ? nil : 4)
						Button(isDescriptionExpanded ? "Show less" : "Read more") {
							isDescriptionExpanded.toggle()
						}
						.font(AppTypography.caption)
						.foregroundStyle(AppTheme.textSecondary)
					}
				}

				if !manga.tags.isEmpty {
					ScrollView(.horizontal, showsIndicators: false) {
						HStack(spacing: AppSpacing.xs) {
							ForEach(Array(manga.tags).sorted { $0.title < $1.title }) { tag in
								badge(tag.title)
							}
						}
					}
				}

				Rectangle()
					.fill(AppTheme.separator)
					.frame(height: AppSpacing.hairline)

				chaptersSection(chapters: chapters)
			}
			.padding(AppSpacing.md)
		}
		.refreshable {
			await viewModel.load(forceRefresh: true)
		}
	}

	@ViewBuilder
	private func actionRow(snapshot: MangaDetailsSnapshot, chapters: [ChapterDisplayItem]) -> some View {
		let isInLibrary = !snapshot.favouriteCategoryIds.isEmpty
		HStack(spacing: AppSpacing.xs) {
			AppButton(
				isInLibrary ? "In Library" : "Add to Library",
				systemImage: isInLibrary ? "heart.fill" : "heart",
				variant: isInLibrary ? .primary : .secondary,
				isFullWidth: true
			) {
				if viewModel.categories.count <= 1 {
					Task { await viewModel.quickToggleFavourite() }
				} else {
					showCategorySheet = true
				}
			}

			if viewModel.categories.count > 1 {
				Button {
					showCategorySheet = true
				} label: {
					Image(systemName: "folder")
						.padding(12)
						.background(AppTheme.backgroundSecondary)
						.overlay(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall).stroke(AppTheme.separator, lineWidth: 1))
						.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
				}
				.buttonStyle(.plain)
			}

			Button {
				Task { await viewModel.toggleMangaBookmark() }
			} label: {
				Image(systemName: snapshot.isBookmarked ? "bookmark.fill" : "bookmark")
					.padding(12)
					.foregroundStyle(AppTheme.textPrimary)
					.background(AppTheme.backgroundSecondary)
					.overlay(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall).stroke(AppTheme.separator, lineWidth: 1))
					.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
			}
			.buttonStyle(.plain)
		}

		if let firstChapter = chapters.first {
			AppButton(
				snapshot.history != nil ? "Continue Reading" : "Start Reading",
				systemImage: "book.pages",
				variant: .primary,
				isFullWidth: true
			) {
				let targetId = snapshot.history?.chapterId ?? firstChapter.id
				router.push(.reader(mangaId: snapshot.manga.id, chapterId: targetId, page: snapshot.history?.page))
			}
		}
	}

	@ViewBuilder
	private func chaptersSection(chapters: [ChapterDisplayItem]) -> some View {
		VStack(alignment: .leading, spacing: AppSpacing.sm) {
			HStack {
				Text("Chapters (\(chapters.count))")
					.font(AppTypography.sectionTitle)
					.foregroundStyle(AppTheme.textPrimary)
				Spacer()
				if viewModel.branches.count > 1 {
					Menu {
						ForEach(viewModel.branches, id: \.self) { branch in
							Button(branch ?? "Default") {
								viewModel.selectedBranch = branch
							}
						}
					} label: {
						Text(viewModel.selectedBranch ?? "Default")
							.font(AppTypography.caption)
							.foregroundStyle(AppTheme.textSecondary)
					}
				}
				Button {
					viewModel.toggleSortOrder()
				} label: {
					Image(systemName: viewModel.chaptersAscending ? "arrow.up" : "arrow.down")
						.font(.system(size: 14, weight: .medium))
						.foregroundStyle(AppTheme.textPrimary)
				}
				.buttonStyle(.plain)
			}

			if chapters.isEmpty {
				Text(viewModel.isLoading ? "Loading chapters..." : "No chapters available.")
					.font(AppTypography.caption)
					.foregroundStyle(AppTheme.textSecondary)
					.padding(.vertical, AppSpacing.sm)
			} else {
				LazyVStack(spacing: 0) {
					ForEach(chapters) { item in
						Button {
							router.push(.reader(mangaId: viewModel.mangaId, chapterId: item.id, page: nil))
						} label: {
							HStack {
								VStack(alignment: .leading, spacing: 2) {
									Text(item.chapter.shortDisplayTitle)
										.font(AppTypography.bodyMedium)
										.foregroundStyle(item.isRead ? AppTheme.textTertiary : AppTheme.textPrimary)
										.lineLimit(1)
									if let scanlator = item.chapter.scanlator, !scanlator.isEmpty {
										Text(scanlator)
											.font(AppTypography.micro)
											.foregroundStyle(AppTheme.textSecondary)
									}
								}
								Spacer()
								if viewModel.downloadedChapterIds.contains(item.id) {
									Image(systemName: "checkmark.circle.fill")
										.font(.system(size: 13))
										.foregroundStyle(AppTheme.textSecondary)
								} else {
									Button {
										Task { await viewModel.downloadChapter(item.chapter) }
									} label: {
										Image(systemName: "arrow.down.circle")
											.font(.system(size: 14))
											.foregroundStyle(AppTheme.textTertiary)
									}
									.buttonStyle(.plain)
								}
								if item.isCurrent {
									Text("Current")
										.font(AppTypography.micro)
										.foregroundStyle(AppTheme.textPrimary)
								}
							}
							.padding(.vertical, 10)
							.contentShape(Rectangle())
						}
						.buttonStyle(.plain)
						.contextMenu {
							if !viewModel.downloadedChapterIds.contains(item.id) {
								Button("Download Chapter", systemImage: "arrow.down.circle") {
									Task { await viewModel.downloadChapter(item.chapter) }
								}
							}
							Button("Mark Read Up to Here", systemImage: "checkmark.circle") {
								Task { await viewModel.markReadUpTo(item.chapter) }
							}
							if viewModel.snapshot?.history != nil {
								Button("Reset Reading Progress", systemImage: "arrow.counterclockwise", role: .destructive) {
									Task { await viewModel.clearReadingHistory() }
								}
							}
						}

						Rectangle()
							.fill(AppTheme.separator)
							.frame(height: AppSpacing.hairline)
					}
				}
			}
		}
	}

	private func badge(_ text: String) -> some View {
		Text(text)
			.font(AppTypography.micro)
			.foregroundStyle(AppTheme.textSecondary)
			.padding(.horizontal, 8)
			.padding(.vertical, 4)
			.background(AppTheme.backgroundSecondary)
			.overlay(RoundedRectangle(cornerRadius: 4).stroke(AppTheme.separator, lineWidth: 0.5))
			.clipShape(RoundedRectangle(cornerRadius: 4))
	}

	private func formatNumber(_ value: Float) -> String {
		value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(value)
	}
}

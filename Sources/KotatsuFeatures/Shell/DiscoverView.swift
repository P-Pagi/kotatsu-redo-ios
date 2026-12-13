import SwiftUI
import KotatsuCore
import KotatsuNetwork

public struct DiscoverView: View {
	@State private var viewModel: DiscoverViewModel
	@State private var showFilterSheet = false
	private let router: AppRouter
	private let imageLoader: any ImageLoading

	public init(
		viewModel: DiscoverViewModel,
		router: AppRouter,
		imageLoader: any ImageLoading
	) {
		self._viewModel = State(initialValue: viewModel)
		self.router = router
		self.imageLoader = imageLoader
	}

	public var body: some View {
		VStack(spacing: 0) {
			AppNavigationBar(
				title: "Discover",
				subtitle: viewModel.selectedSource?.source.title
			) {
				HStack(spacing: AppSpacing.sm) {
					if viewModel.selectedSource != nil {
						Button {
							showFilterSheet = true
						} label: {
							Image(systemName: "slider.horizontal.3")
								.font(.system(size: 16, weight: .medium))
								.foregroundStyle(AppTheme.textPrimary)
						}
						.buttonStyle(.plain)
					}

					Button {
						router.push(.search(query: nil))
					} label: {
						Image(systemName: "magnifyingglass")
							.font(.system(size: 16, weight: .medium))
							.foregroundStyle(AppTheme.textPrimary)
					}
					.buttonStyle(.plain)
					.accessibilityIdentifier("discover.searchButton")
				}
			}

			if !viewModel.sources.isEmpty {
				sourceStrip
			}

			contentBody
		}
		.background(AppTheme.backgroundPrimary)
		.accessibilityIdentifier("discover.root")
		.task {
			if viewModel.sources.isEmpty {
				await viewModel.loadSources()
			}
		}
		.sheet(isPresented: $showFilterSheet) {
			FilterSheetView(initialState: viewModel.filterState) { updated in
				viewModel.applyFilterState(updated)
			}
		}
	}

	private var sourceStrip: some View {
		VStack(spacing: 0) {
			ScrollView(.horizontal, showsIndicators: false) {
				HStack(spacing: AppSpacing.xs) {
					ForEach(viewModel.sources) { info in
						let isSelected = info.source.name == viewModel.selectedSource?.source.name
						Button {
							Task { await viewModel.selectSource(info) }
						} label: {
							Text(info.source.title)
								.font(AppTypography.caption)
								.padding(.horizontal, AppSpacing.sm)
								.padding(.vertical, 6)
								.foregroundStyle(isSelected ? AppTheme.accentInkForeground : AppTheme.textPrimary)
								.background(isSelected ? AppTheme.accentInk : AppTheme.backgroundSecondary)
								.overlay(
									RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall)
										.stroke(AppTheme.separator, lineWidth: isSelected ? 0 : 1)
								)
								.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
						}
						.buttonStyle(.plain)
					}
				}
				.padding(.horizontal, AppSpacing.md)
				.padding(.vertical, AppSpacing.xs)
			}

			Rectangle()
				.fill(AppTheme.separator)
				.frame(height: AppSpacing.hairline)
		}
	}

	@ViewBuilder
	private var contentBody: some View {
		if viewModel.sources.isEmpty && !viewModel.isLoading {
			EmptyStateView(
				systemImage: "safari",
				title: "No Sources Registered",
				message: "Register a manga source parser to browse catalogs and discover titles.",
				actionTitle: "Cross-Source Search"
			) {
				router.push(.search(query: nil))
			}
		} else if viewModel.isLoading && viewModel.items.isEmpty {
			LoadingView(message: "Loading catalog...")
		} else if let error = viewModel.errorMessage, viewModel.items.isEmpty {
			ErrorStateView(message: error) {
				Task { await viewModel.refresh() }
			}
		} else if viewModel.items.isEmpty {
			EmptyStateView(
				systemImage: "tray",
				title: "No Results",
				message: "No manga matched the current filter criteria.",
				actionTitle: "Refresh"
			) {
				Task { await viewModel.refresh() }
			}
		} else {
			ScrollView {
				LazyVGrid(
					columns: [GridItem(.adaptive(minimum: 105), spacing: AppSpacing.sm)],
					spacing: AppSpacing.md
				) {
					ForEach(viewModel.items) { manga in
						Button {
							viewModel.cacheSeedManga(manga)
							router.push(.mangaDetails(mangaId: manga.id))
						} label: {
							VStack(alignment: .leading, spacing: 6) {
								MangaCoverImageView(
									urlString: manga.coverUrl,
									sourceName: manga.sourceName,
									imageLoader: imageLoader
								)
								Text(manga.title)
									.font(AppTypography.caption)
									.foregroundStyle(AppTheme.textPrimary)
									.lineLimit(2)
									.multilineTextAlignment(.leading)
							}
						}
						.buttonStyle(.plain)
						.onAppear {
							viewModel.loadNextPageIfNeeded(currentItem: manga)
						}
					}
				}
				.padding(AppSpacing.md)

				if viewModel.isLoadingMore {
					ProgressView()
						.padding(.bottom, AppSpacing.md)
				}
			}
			.refreshable {
				await viewModel.refresh()
			}
		}
	}
}

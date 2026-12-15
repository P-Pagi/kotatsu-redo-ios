import SwiftUI
import KotatsuCore
import KotatsuNetwork

public struct SearchView: View {
	@State private var viewModel: SearchViewModel
	@State private var showSourceSelector = false
	private let router: AppRouter
	private let imageLoader: any ImageLoading

	public init(
		viewModel: SearchViewModel,
		router: AppRouter,
		imageLoader: any ImageLoading
	) {
		self._viewModel = State(initialValue: viewModel)
		self.router = router
		self.imageLoader = imageLoader
	}

	public var body: some View {
		VStack(spacing: 0) {
			VStack(spacing: AppSpacing.xs) {
				HStack(spacing: AppSpacing.xs) {
					AppTextField(
						"Search across sources",
						text: Binding(
							get: { viewModel.query },
							set: { viewModel.onQueryChanged($0) }
						),
						systemImage: "magnifyingglass"
					)
					.accessibilityIdentifier("search.queryField")
					.onSubmit {
						viewModel.executeSearchNow()
					}

					Button {
						showSourceSelector = true
					} label: {
						Image(systemName: "line.3.horizontal.decrease.circle")
							.font(.system(size: 18, weight: .medium))
							.foregroundStyle(AppTheme.textPrimary)
							.padding(10)
							.background(AppTheme.backgroundSecondary)
							.overlay(
								RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall)
									.stroke(AppTheme.separator, lineWidth: 1)
							)
							.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
					}
					.buttonStyle(.plain)
					.accessibilityIdentifier("search.sourceFilterButton")
				}
				.padding(.horizontal, AppSpacing.md)
				.padding(.top, AppSpacing.sm)
				.padding(.bottom, AppSpacing.xs)

				Rectangle()
					.fill(AppTheme.separator)
					.frame(height: AppSpacing.hairline)
			}

			if viewModel.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
				EmptyStateView(
					systemImage: "magnifyingglass",
					title: "Cross-Source Search",
					message: "Enter a title to search across \(viewModel.selectedSourceNames.count) selected sources simultaneously."
				)
			} else if viewModel.sections.isEmpty && !viewModel.isSearching {
				EmptyStateView(
					systemImage: "globe",
					title: "No Sources Selected",
					message: "Select at least one source to run a cross-source search.",
					actionTitle: "Select Sources"
				) {
					showSourceSelector = true
				}
			} else {
				ScrollView {
					LazyVStack(alignment: .leading, spacing: AppSpacing.md) {
						ForEach(viewModel.sections) { section in
							sectionView(section)
						}
					}
					.padding(AppSpacing.md)
				}
			}
		}
		.background(AppTheme.backgroundPrimary)
		.navigationTitle("Search")
		.navigationBarTitleDisplayMode(.inline)
		.task {
			await viewModel.loadSources()
		}
		.onDisappear {
			viewModel.cancelSearch()
		}
		.sheet(isPresented: $showSourceSelector) {
			SourceSelectionSheet(
				sources: viewModel.availableSources,
				selectedNames: viewModel.selectedSourceNames,
				onToggle: { viewModel.toggleSource($0) },
				onDone: { viewModel.executeSearchNow() }
			)
		}
	}

	@ViewBuilder
	private func sectionView(_ section: SourceSearchSection) -> some View {
		VStack(alignment: .leading, spacing: AppSpacing.xs) {
			HStack {
				Text(section.source.title)
					.font(AppTypography.sectionTitle)
					.foregroundStyle(AppTheme.textPrimary)
				Spacer()
				switch section.state {
				case .loading:
					ProgressView()
						.scaleEffect(0.75)
				case .loaded(let items):
					Text("\(items.count)")
						.font(AppTypography.caption)
						.foregroundStyle(AppTheme.textSecondary)
				case .failed:
					Text("Failed")
						.font(AppTypography.caption)
						.foregroundStyle(AppTheme.destructive)
				}
			}

			switch section.state {
			case .loading:
				Text("Searching \(section.source.title)...")
					.font(AppTypography.caption)
					.foregroundStyle(AppTheme.textSecondary)
					.padding(.vertical, AppSpacing.xs)
			case .failed(let message):
				Text(message)
					.font(AppTypography.caption)
					.foregroundStyle(AppTheme.destructive)
					.padding(.vertical, AppSpacing.xs)
			case .loaded(let results):
				if results.isEmpty {
					Text("No matches")
						.font(AppTypography.caption)
						.foregroundStyle(AppTheme.textTertiary)
						.padding(.vertical, AppSpacing.xs)
				} else {
					ScrollView(.horizontal, showsIndicators: false) {
						LazyHStack(alignment: .top, spacing: AppSpacing.sm) {
							ForEach(results) { manga in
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
										.frame(width: 105)

										Text(manga.title)
											.font(AppTypography.caption)
											.foregroundStyle(AppTheme.textPrimary)
											.lineLimit(2, reservesSpace: true)
											.multilineTextAlignment(.leading)
											.frame(width: 105, alignment: .topLeading)
									}
								}
								.buttonStyle(.plain)
					.accessibilityIdentifier("search.sourceFilterButton")
							}
						}
					}
				}
			}

			Rectangle()
				.fill(AppTheme.separator)
				.frame(height: AppSpacing.hairline)
				.padding(.top, AppSpacing.xs)
		}
	}
}

private struct SourceSelectionSheet: View {
	@Environment(\.dismiss) private var dismiss
	let sources: [MangaSourceInfo]
	let selectedNames: Set<String>
	let onToggle: (String) -> Void
	let onDone: () -> Void

	var body: some View {
		NavigationStack {
			List {
				ForEach(sources) { info in
					Button {
						onToggle(info.source.name)
					} label: {
						HStack {
							VStack(alignment: .leading, spacing: 2) {
								Text(info.source.title)
									.font(AppTypography.bodyMedium)
									.foregroundStyle(AppTheme.textPrimary)
								if let locale = info.source.localeIdentifier {
									Text(locale.uppercased())
										.font(AppTypography.micro)
										.foregroundStyle(AppTheme.textSecondary)
								}
							}
							Spacer()
							if selectedNames.contains(info.source.name) {
								Image(systemName: "checkmark")
									.foregroundStyle(AppTheme.textPrimary)
							}
						}
					}
					.buttonStyle(.plain)
					.accessibilityIdentifier("search.sourceFilterButton")
				}
			}
			.navigationTitle("Search Sources")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button("Done") {
						onDone()
						dismiss()
					}
				}
			}
		}
	}
}

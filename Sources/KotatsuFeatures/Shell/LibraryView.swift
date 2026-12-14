import SwiftUI
import UniformTypeIdentifiers
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork

public struct LibraryView: View {
	@State private var viewModel: LibraryViewModel
	@State private var showEPUBImporter = false
	@State private var showUpdatesSheet = false
	private let router: AppRouter
	private let imageLoader: any ImageLoading

	public init(
		viewModel: LibraryViewModel,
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
				title: "Library",
				subtitle: "\(viewModel.entries.count) Titles"
			) {
				HStack(spacing: AppSpacing.sm) {
					Menu {
						ForEach(LibraryQuickFilter.allCases, id: \.self) { filter in
							Button {
								viewModel.quickFilter = filter
							} label: {
								if viewModel.quickFilter == filter {
									Label(filter.rawValue, systemImage: "checkmark")
								} else {
									Text(filter.rawValue)
								}
							}
						}
					} label: {
						Image(systemName: viewModel.quickFilter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
							.font(.system(size: 15, weight: .medium))
							.foregroundStyle(viewModel.quickFilter == .all ? AppTheme.textPrimary : AppTheme.accentInk)
					}

					Menu {
						ForEach(LibrarySortKey.allCases, id: \.self) { key in
							Button {
								viewModel.sortKey = key
							} label: {
								if viewModel.sortKey == key {
									Label(key.rawValue, systemImage: "checkmark")
								} else {
									Text(key.rawValue)
								}
							}
						}
					} label: {
						Image(systemName: "arrow.up.arrow.down")
							.font(.system(size: 15, weight: .medium))
							.foregroundStyle(AppTheme.textPrimary)
					}

					Button {
						viewModel.toggleLayoutMode()
					} label: {
						Image(systemName: viewModel.isGridMode ? "list.bullet" : "square.grid.2x2")
							.font(.system(size: 15, weight: .medium))
							.foregroundStyle(AppTheme.textPrimary)
					}
					.buttonStyle(.plain)
					.accessibilityIdentifier("library.layoutToggleButton")

					Menu {
						Button("Check Chapter Updates", systemImage: "arrow.triangle.2.circlepath") {
							Task { await viewModel.checkForUpdates() }
						}
						.disabled(viewModel.isCheckingUpdates)
						Button("Recent Updates", systemImage: "bell.badge") {
							showUpdatesSheet = true
						}
						Button("Import EPUB", systemImage: "doc.badge.plus") {
							showEPUBImporter = true
						}
						Divider()
						Button("Manage Categories", systemImage: "folder") {
							router.push(.categories)
						}
						Button("Bookmarks", systemImage: "bookmark") {
							router.push(.bookmarks)
						}
						Button("Downloads", systemImage: "arrow.down.circle") {
							router.push(.downloads)
						}
						Button("Storage Management", systemImage: "internaldrive") {
							router.push(.storageManagement)
						}
					} label: {
						Image(systemName: "ellipsis.circle")
							.font(.system(size: 16, weight: .medium))
							.foregroundStyle(AppTheme.textPrimary)
					}
				}
			}

			categoryStrip

			if viewModel.isImportingEPUB {
				HStack(spacing: AppSpacing.xs) {
					ProgressView()
					Text("Importing EPUB...")
						.font(AppTypography.caption)
						.foregroundStyle(AppTheme.textSecondary)
					Spacer()
				}
				.padding(.horizontal, AppSpacing.md)
				.padding(.vertical, AppSpacing.xs)
				.background(AppTheme.backgroundSecondary)
			}

			if let banner = viewModel.updateBannerMessage {
				HStack(spacing: AppSpacing.xs) {
					Image(systemName: "bell.badge")
						.font(.system(size: 13))
					Text(banner)
						.font(AppTypography.caption)
					Spacer()
					Button {
						viewModel.updateBannerMessage = nil
					} label: {
						Image(systemName: "xmark")
							.font(.system(size: 11, weight: .semibold))
					}
					.buttonStyle(.plain)
				}
				.foregroundStyle(AppTheme.textPrimary)
				.padding(.horizontal, AppSpacing.md)
				.padding(.vertical, AppSpacing.xs)
				.background(AppTheme.backgroundSecondary)
			}

			if viewModel.isLoading && viewModel.entries.isEmpty {
				LoadingView(message: "Loading library...")
			} else if let error = viewModel.errorMessage, viewModel.entries.isEmpty {
				ErrorStateView(message: error) {
					Task { await viewModel.load() }
				}
			} else if viewModel.sortedEntries.isEmpty {
				EmptyStateView(
					systemImage: "books.vertical",
					title: "No Manga in Category",
					message: "Add manga from Discover or Search to organize your reading library."
				)
			} else if viewModel.isGridMode {
				LibraryGridView(
					entries: viewModel.sortedEntries,
					newChaptersByManga: viewModel.newChaptersByManga,
					imageLoader: imageLoader,
					onOpenDetails: { router.push(.mangaDetails(mangaId: $0)) },
					onContinueReading: { router.push(.reader(mangaId: $0, chapterId: nil, page: nil)) },
					onRemove: { id in Task { await viewModel.removeFromLibrary(mangaId: id) } }
				)
				.refreshable { await viewModel.refreshMetadata() }
			} else {
				LibraryListView(
					entries: viewModel.sortedEntries,
					newChaptersByManga: viewModel.newChaptersByManga,
					imageLoader: imageLoader,
					onOpenDetails: { router.push(.mangaDetails(mangaId: $0)) },
					onContinueReading: { router.push(.reader(mangaId: $0, chapterId: nil, page: nil)) },
					onRemove: { id in Task { await viewModel.removeFromLibrary(mangaId: id) } }
				)
				.refreshable { await viewModel.refreshMetadata() }
			}
		}
		.background(AppTheme.backgroundPrimary)
		.task {
			await viewModel.load()
		}
		.fileImporter(
			isPresented: $showEPUBImporter,
			allowedContentTypes: [UTType.epub, UTType(filenameExtension: "epub")].compactMap { $0 },
			allowsMultipleSelection: false
		) { result in
			switch result {
			case .success(let urls):
				if let url = urls.first {
					Task { await viewModel.importEPUB(from: url) }
				}
			case .failure(let error):
				viewModel.importErrorMessage = error.localizedDescription
			}
		}
		.sheet(isPresented: $showUpdatesSheet) {
			NavigationStack {
				Group {
					if viewModel.recentUpdateLogs.isEmpty {
						EmptyStateView(
							systemImage: "bell.slash",
							title: "No Recent Updates",
							message: "Pull down in Library or tap Check Chapter Updates to scan your favourites."
						)
					} else {
						List(viewModel.recentUpdateLogs, id: \.log.createdAt) { item in
							Button {
								showUpdatesSheet = false
								router.push(.mangaDetails(mangaId: item.log.mangaId))
							} label: {
								VStack(alignment: .leading, spacing: 4) {
									HStack {
										Text(item.mangaTitle)
											.font(AppTypography.bodyMedium)
											.foregroundStyle(AppTheme.textPrimary)
										Spacer()
										if item.log.unread {
											Text("NEW")
												.font(AppTypography.micro)
												.padding(.horizontal, 6)
												.padding(.vertical, 2)
												.foregroundStyle(.white)
												.background(Color.blue)
												.clipShape(RoundedRectangle(cornerRadius: 4))
										}
									}
									Text(item.log.chapters)
										.font(AppTypography.caption)
										.foregroundStyle(AppTheme.textSecondary)
										.lineLimit(2)
								}
							}
							.buttonStyle(.plain)
						}
					}
				}
				.navigationTitle("Chapter Updates")
				.navigationBarTitleDisplayMode(.inline)
				.toolbar {
					ToolbarItem(placement: .confirmationAction) {
						Button("Done") { showUpdatesSheet = false }
					}
				}
			}
		}
		.alert(
			"EPUB Import Failed",
			isPresented: Binding(
				get: { viewModel.importErrorMessage != nil },
				set: { presented in
					if !presented { viewModel.importErrorMessage = nil }
				}
			)
		) {
			Button("OK", role: .cancel) { viewModel.importErrorMessage = nil }
		} message: {
			if let msg = viewModel.importErrorMessage {
				Text(msg)
			}
		}
	}

	private var categoryStrip: some View {
		VStack(spacing: 0) {
			ScrollView(.horizontal, showsIndicators: false) {
				HStack(spacing: AppSpacing.xs) {
					categoryChip(title: "All", isSelected: viewModel.selectedCategoryId == nil) {
						Task { await viewModel.selectCategory(nil) }
					}
					ForEach(viewModel.categories, id: \.categoryId) { category in
						if let id = category.categoryId {
							categoryChip(title: category.title, isSelected: viewModel.selectedCategoryId == id) {
								Task { await viewModel.selectCategory(id) }
							}
						}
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

	private func categoryChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
		Button(action: action) {
			Text(title)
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

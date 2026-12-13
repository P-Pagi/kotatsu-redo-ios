import SwiftUI
import UniformTypeIdentifiers
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork

public struct LibraryView: View {
	@State private var viewModel: LibraryViewModel
	@State private var showEPUBImporter = false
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
					imageLoader: imageLoader,
					onOpenDetails: { router.push(.mangaDetails(mangaId: $0)) },
					onContinueReading: { router.push(.reader(mangaId: $0, chapterId: nil, page: nil)) },
					onRemove: { id in Task { await viewModel.removeFromLibrary(mangaId: id) } }
				)
				.refreshable { await viewModel.refreshMetadata() }
			} else {
				LibraryListView(
					entries: viewModel.sortedEntries,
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

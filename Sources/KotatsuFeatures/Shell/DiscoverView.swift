import SwiftUI
import KotatsuCore
import KotatsuNetwork

public struct DiscoverView: View {
	@State private var viewModel: DiscoverViewModel
	@State private var showFilterSheet = false
	@State private var showSourcesSheet = false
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

			if !viewModel.enabledSources.isEmpty {
				sourceStrip
			}

			contentBody
		}
		.background(AppTheme.backgroundPrimary)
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
		.sheet(isPresented: $showSourcesSheet) {
			SourcePickerSheet(
				sources: viewModel.sources,
				selectedSourceName: viewModel.selectedSource?.source.name,
				onToggle: { info, enabled in
					Task { await viewModel.setSourceEnabled(info, enabled: enabled) }
				},
				onSelect: { info in
					showSourcesSheet = false
					Task { await viewModel.enableAndSelectSource(info) }
				},
				onSaveDomain: { sourceName, domain in
					Task { await viewModel.setCustomDomain(domain, for: sourceName) }
				}
			)
		}
	}

	private var sourceStrip: some View {
		VStack(spacing: 0) {
			ScrollView(.horizontal, showsIndicators: false) {
				HStack(spacing: AppSpacing.xs) {
					ForEach(viewModel.enabledSources) { info in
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

					Button {
						showSourcesSheet = true
					} label: {
						HStack(spacing: 4) {
							Image(systemName: "plus")
								.font(.system(size: 11, weight: .semibold))
							Text("Sources")
								.font(AppTypography.caption)
						}
						.padding(.horizontal, AppSpacing.sm)
						.padding(.vertical, 6)
						.foregroundStyle(AppTheme.textSecondary)
						.background(AppTheme.backgroundSecondary)
						.overlay(
							RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall)
								.stroke(AppTheme.separator, lineWidth: 1)
						)
						.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
					}
					.buttonStyle(.plain)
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
		} else if viewModel.selectedSource == nil && !viewModel.isLoading {
			sourceOnboardingPicker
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
									.lineLimit(2, reservesSpace: true)
									.multilineTextAlignment(.leading)
									.frame(maxWidth: .infinity, alignment: .topLeading)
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

	private var sourceOnboardingPicker: some View {
		ScrollView {
			VStack(alignment: .leading, spacing: AppSpacing.md) {
				VStack(alignment: .leading, spacing: 6) {
					Text("Choose a Manga Source")
						.font(AppTypography.sectionTitle)
						.foregroundStyle(AppTheme.textPrimary)
					Text("Select a source below to enable and browse its catalog. You can enable multiple sources anytime.")
						.font(AppTypography.caption)
						.foregroundStyle(AppTheme.textSecondary)
				}

				ForEach(viewModel.sources) { info in
					sourceOnboardingCard(info)
				}
			}
			.padding(AppSpacing.md)
		}
	}

	private func sourceOnboardingCard(_ info: MangaSourceInfo) -> some View {
		HStack(spacing: AppSpacing.sm) {
			VStack(alignment: .leading, spacing: 4) {
				Text(info.source.title)
					.font(AppTypography.bodyMedium)
					.foregroundStyle(AppTheme.textPrimary)
				HStack(spacing: 6) {
					Text((info.source.localeIdentifier ?? "id").uppercased())
						.font(AppTypography.micro)
						.padding(.horizontal, 6)
						.padding(.vertical, 2)
						.background(AppTheme.backgroundSecondary)
						.clipShape(RoundedRectangle(cornerRadius: 4))
					Text(info.source.contentType.rawValue.capitalized)
						.font(AppTypography.micro)
						.foregroundStyle(AppTheme.textSecondary)
				}
			}
			Spacer()
			AppButton("Browse", variant: .primary) {
				Task { await viewModel.enableAndSelectSource(info) }
			}
		}
		.padding(AppSpacing.md)
		.background(AppTheme.backgroundSecondary)
		.overlay(
			RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusMedium)
				.stroke(AppTheme.separator, lineWidth: 1)
		)
		.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusMedium))
	}
}

private struct SourcePickerSheet: View {
	let sources: [MangaSourceInfo]
	let selectedSourceName: String?
	let onToggle: (MangaSourceInfo, Bool) -> Void
	let onSelect: (MangaSourceInfo) -> Void
	let onSaveDomain: (String, String) -> Void
	@Environment(\.dismiss) private var dismiss
	@State private var editingSource: MangaSourceInfo?
	@State private var domainDraft: String = ""

	var body: some View {
		NavigationStack {
			List {
				Section("Available Sources") {
					ForEach(sources) { info in
						sourceRow(info)
					}
				}
			}
			.navigationTitle("Manage Sources")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button("Done") { dismiss() }
				}
			}
			.alert(
				"Custom Domain (\(editingSource?.source.title ?? ""))",
				isPresented: Binding(
					get: { editingSource != nil },
					set: { if !$0 { editingSource = nil } }
				)
			) {
				TextField("contoh: komiku.org (kosongkan = default)", text: $domainDraft)
					.textInputAutocapitalization(.never)
					.autocorrectionDisabled()
				Button("Save") {
					if let target = editingSource {
						onSaveDomain(target.source.name, domainDraft)
					}
					editingSource = nil
				}
				Button("Reset Default", role: .destructive) {
					if let target = editingSource {
						onSaveDomain(target.source.name, "")
					}
					editingSource = nil
				}
				Button("Cancel", role: .cancel) {
					editingSource = nil
				}
			} message: {
				Text("Ubah domain jika situs sumber mengganti alamatnya.")
			}
		}
	}

	private func sourceRow(_ info: MangaSourceInfo) -> some View {
		let customDomain = SourceSettings(sourceName: info.source.name).domain
		let subtitle = (customDomain?.isEmpty == false)
			? "Domain: \(customDomain!)"
			: "Language: \((info.source.localeIdentifier ?? "id").uppercased())"

		return HStack(spacing: AppSpacing.sm) {
			Button {
				onSelect(info)
			} label: {
				HStack {
					VStack(alignment: .leading, spacing: 2) {
						Text(info.source.title)
							.font(AppTypography.bodyMedium)
							.foregroundStyle(AppTheme.textPrimary)
						Text(subtitle)
							.font(AppTypography.micro)
							.foregroundStyle(AppTheme.textSecondary)
					}
					Spacer()
					if info.source.name == selectedSourceName {
						Image(systemName: "checkmark")
							.font(.system(size: 13, weight: .semibold))
							.foregroundStyle(AppTheme.accentInk)
					}
				}
			}
			.buttonStyle(.plain)

			Button {
				domainDraft = customDomain ?? ""
				editingSource = info
			} label: {
				Image(systemName: "globe")
					.font(.system(size: 14))
					.foregroundStyle(AppTheme.textSecondary)
			}
			.buttonStyle(.plain)

			Toggle(
				"",
				isOn: Binding(
					get: { info.isEnabled },
					set: { onToggle(info, $0) }
				)
			)
			.labelsHidden()
		}
	}
}

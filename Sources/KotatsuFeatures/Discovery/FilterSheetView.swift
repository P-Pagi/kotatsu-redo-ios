import SwiftUI
import KotatsuCore
import KotatsuParsers

public struct FilterSheetView: View {
	@Environment(\.dismiss) private var dismiss
	@State private var draftState: SourceFilterState
	private let onApply: (SourceFilterState) -> Void

	public init(initialState: SourceFilterState, onApply: @escaping (SourceFilterState) -> Void) {
		self._draftState = State(initialValue: initialState)
		self.onApply = onApply
	}

	public var body: some View {
		NavigationStack {
			ScrollView {
				VStack(alignment: .leading, spacing: AppSpacing.lg) {
					if !draftState.availableSortOrders.isEmpty {
						sectionHeader("Sort Order")
						FlowLayoutStack(items: draftState.availableSortOrders, id: \.self) { order in
							selectableChip(
								title: order.displayTitle,
								isSelected: draftState.sortOrder == order
							) {
								draftState.sortOrder = order
							}
						}
					}

					if !draftState.options.availableStates.isEmpty {
						sectionHeader("Publication Status")
						let states = Array(draftState.options.availableStates).sorted { $0.rawValue < $1.rawValue }
						FlowLayoutStack(items: states, id: \.self) { state in
							let selected = draftState.filter.states.contains(state)
							selectableChip(title: state.displayTitle, isSelected: selected) {
								if selected {
									draftState.filter.states.remove(state)
								} else {
									draftState.filter.states.insert(state)
								}
							}
						}
					}

					if !draftState.options.availableTags.isEmpty {
						sectionHeader(draftState.capabilities.isMultipleTagsSupported ? "Genres & Tags" : "Genre / Tag (Single)")
						let tags = Array(draftState.options.availableTags).sorted { $0.title < $1.title }
						FlowLayoutStack(items: tags, id: \.id) { tag in
							let selected = draftState.filter.tags.contains(tag)
							selectableChip(title: tag.title, isSelected: selected) {
								if selected {
									draftState.filter.tags.remove(tag)
								} else {
									if !draftState.capabilities.isMultipleTagsSupported {
										draftState.filter.tags.removeAll()
									}
									draftState.filter.tags.insert(tag)
								}
							}
						}
					}

					if draftState.capabilities.isAuthorSearchSupported {
						sectionHeader("Author")
						AppTextField(
							"Filter by author",
							text: Binding(
								get: { draftState.filter.author ?? "" },
								set: { draftState.filter.author = $0.isEmpty ? nil : $0 }
							)
						)
					}
				}
				.padding(AppSpacing.md)
			}
			.background(AppTheme.backgroundPrimary)
			.navigationTitle("Filters")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button("Reset") {
						draftState.filter = MangaListFilter()
					}
				}
				ToolbarItem(placement: .confirmationAction) {
					Button("Apply") {
						onApply(draftState)
						dismiss()
					}
					.fontWeight(.semibold)
				}
			}
		}
	}

	private func sectionHeader(_ title: String) -> some View {
		Text(title)
			.font(AppTypography.sectionTitle)
			.foregroundStyle(AppTheme.textPrimary)
	}

	private func selectableChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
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

private struct FlowLayoutStack<Data: RandomAccessCollection, ID: Hashable, Content: View>: View {
	let items: Data
	let id: KeyPath<Data.Element, ID>
	@ViewBuilder let content: (Data.Element) -> Content

	var body: some View {
		LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: AppSpacing.xs)], alignment: .leading, spacing: AppSpacing.xs) {
			ForEach(items, id: id) { item in
				content(item)
			}
		}
	}
}

private extension KotatsuCore.SortOrder {
	var displayTitle: String {
		switch self {
		case .popularity: return "Popular"
		case .popularityAsc: return "Least Popular"
		case .updated: return "Latest"
		case .updatedAsc: return "Oldest Updated"
		case .newest: return "Newest"
		case .newestAsc: return "Oldest"
		case .rating: return "Top Rated"
		case .alphabetical: return "A-Z"
		case .alphabeticalDesc: return "Z-A"
		case .added: return "Recently Added"
		case .addedAsc: return "First Added"
		case .relevance: return "Relevance"
		}
	}
}

private extension MangaState {
	var displayTitle: String {
		switch self {
		case .ongoing: return "Ongoing"
		case .finished: return "Completed"
		case .abandoned: return "Abandoned"
		case .paused: return "Hiatus"
		case .upcoming: return "Upcoming"
		case .restricted: return "Restricted"
		}
	}
}

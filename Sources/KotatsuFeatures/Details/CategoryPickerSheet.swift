import SwiftUI
import KotatsuDatabase

public struct CategoryPickerSheet: View {
	@Environment(\.dismiss) private var dismiss
	private let categories: [FavouriteCategoryRecord]
	@State private var selectedIds: Set<Int64>
	private let onSave: (Set<Int64>) -> Void

	public init(
		categories: [FavouriteCategoryRecord],
		selectedIds: Set<Int64>,
		onSave: @escaping (Set<Int64>) -> Void
	) {
		self.categories = categories
		self._selectedIds = State(initialValue: selectedIds)
		self.onSave = onSave
	}

	public var body: some View {
		NavigationStack {
			List {
				ForEach(categories, id: \.categoryId) { category in
					if let id = category.categoryId {
						Button {
							if selectedIds.contains(id) {
								selectedIds.remove(id)
							} else {
								selectedIds.insert(id)
							}
						} label: {
							HStack {
								Text(category.title)
									.font(AppTypography.bodyMedium)
									.foregroundStyle(AppTheme.textPrimary)
								Spacer()
								if selectedIds.contains(id) {
									Image(systemName: "checkmark")
										.foregroundStyle(AppTheme.textPrimary)
								}
							}
						}
						.buttonStyle(.plain)
					}
				}
			}
			.navigationTitle("Favourite Categories")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button("Cancel") { dismiss() }
				}
				ToolbarItem(placement: .confirmationAction) {
					Button("Save") {
						onSave(selectedIds)
						dismiss()
					}
					.fontWeight(.semibold)
				}
			}
		}
	}
}

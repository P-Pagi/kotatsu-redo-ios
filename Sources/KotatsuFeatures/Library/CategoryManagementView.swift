import SwiftUI
import KotatsuCore
import KotatsuDatabase

public struct CategoryManagementView: View {
	private let favouritesStore: any FavouritesStoreProtocol
	@State private var categories: [FavouriteCategoryRecord] = []
	@State private var newCategoryTitle = ""
	@State private var renamingCategory: FavouriteCategoryRecord?
	@State private var renameText = ""
	@State private var errorMessage: String?

	public init(favouritesStore: any FavouritesStoreProtocol) {
		self.favouritesStore = favouritesStore
	}

	public var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: AppSpacing.xs) {
				AppTextField("New category name", text: $newCategoryTitle)
				AppButton("Add", variant: .primary) {
					Task { await createCategory() }
				}
			}
			.padding(AppSpacing.md)

			Rectangle()
				.fill(AppTheme.separator)
				.frame(height: AppSpacing.hairline)

			List {
				ForEach(categories, id: \.categoryId) { category in
					HStack {
						VStack(alignment: .leading, spacing: 2) {
							Text(category.title)
								.font(AppTypography.bodyMedium)
								.foregroundStyle(AppTheme.textPrimary)
							Text(category.showInLib ? "Visible in Library" : "Hidden")
								.font(AppTypography.micro)
								.foregroundStyle(AppTheme.textSecondary)
						}
						Spacer()
						Button("Rename") {
							renamingCategory = category
							renameText = category.title
						}
						.font(AppTypography.caption)
						.foregroundStyle(AppTheme.textSecondary)
					}
					.swipeActions(edge: .trailing) {
						if categories.count > 1, let id = category.categoryId {
							Button("Delete", role: .destructive) {
								Task { await deleteCategory(id) }
							}
						}
					}
				}
			}
			.listStyle(.plain)
		}
		.background(AppTheme.backgroundPrimary)
		.navigationTitle("Categories")
		.navigationBarTitleDisplayMode(.inline)
		.task {
			await reload()
		}
		.alert("Rename Category", isPresented: Binding(
			get: { renamingCategory != nil },
			set: { if !$0 { renamingCategory = nil } }
		)) {
			TextField("Category Name", text: $renameText)
			Button("Save") {
				if let id = renamingCategory?.categoryId {
					Task { await renameCategory(id, title: renameText) }
				}
				renamingCategory = nil
			}
			Button("Cancel", role: .cancel) { renamingCategory = nil }
		}
	}

	private func reload() async {
		categories = (try? await favouritesStore.getCategories(includeHidden: true)) ?? []
	}

	private func createCategory() async {
		let trimmed = newCategoryTitle.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return }
		_ = try? await favouritesStore.createCategory(title: trimmed, order: .newest, track: true, showInLib: true)
		newCategoryTitle = ""
		await reload()
	}

	private func renameCategory(_ id: Int64, title: String) async {
		let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
		guard !trimmed.isEmpty else { return }
		try? await favouritesStore.renameCategory(categoryId: id, title: trimmed)
		await reload()
	}

	private func deleteCategory(_ id: Int64) async {
		try? await favouritesStore.deleteCategory(categoryId: id)
		await reload()
	}
}

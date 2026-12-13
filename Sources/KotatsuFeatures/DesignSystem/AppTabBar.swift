import SwiftUI
import KotatsuCore

public struct AppTabBar: View {
	private let items: [NavItem]
	private let selected: NavItem
	private let onSelect: (NavItem) -> Void

	public init(
		items: [NavItem],
		selected: NavItem,
		onSelect: @escaping (NavItem) -> Void
	) {
		self.items = items
		self.selected = selected
		self.onSelect = onSelect
	}

	public var body: some View {
		VStack(spacing: 0) {
			Rectangle()
				.fill(AppTheme.separator)
				.frame(height: AppSpacing.hairline)

			HStack(spacing: 0) {
				ForEach(items) { item in
					let isSelected = item == selected
					Button {
						onSelect(item)
					} label: {
						VStack(spacing: 3) {
							Image(systemName: item.systemImage)
								.font(.system(size: 18, weight: isSelected ? .semibold : .regular))
								.symbolVariant(isSelected ? .fill : .none)
							Text(item.title)
								.font(AppTypography.micro)
								.lineLimit(1)
						}
						.frame(maxWidth: .infinity)
						.padding(.vertical, 8)
						.foregroundStyle(isSelected ? AppTheme.textPrimary : AppTheme.textTertiary)
						.contentShape(Rectangle())
					}
					.buttonStyle(.plain)
					.accessibilityIdentifier("tab.\(item.rawValue.lowercased())")
				}
			}
			.padding(.horizontal, AppSpacing.xs)
			.background(AppTheme.backgroundPrimary)
		}
	}
}

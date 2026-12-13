import SwiftUI

public struct AppNavigationBar<Trailing: View>: View {
	private let title: String
	private let subtitle: String?
	private let trailing: Trailing

	public init(
		title: String,
		subtitle: String? = nil,
		@ViewBuilder trailing: () -> Trailing = { EmptyView() }
	) {
		self.title = title
		self.subtitle = subtitle
		self.trailing = trailing()
	}

	public var body: some View {
		VStack(spacing: 0) {
			HStack(alignment: .center, spacing: AppSpacing.sm) {
				VStack(alignment: .leading, spacing: 2) {
					Text(title)
						.font(AppTypography.pageTitle)
						.foregroundStyle(AppTheme.textPrimary)
					if let subtitle {
						Text(subtitle)
							.font(AppTypography.caption)
							.foregroundStyle(AppTheme.textSecondary)
					}
				}
				Spacer()
				trailing
			}
			.padding(.horizontal, AppSpacing.md)
			.padding(.vertical, AppSpacing.sm)
			.background(AppTheme.backgroundPrimary)

			Rectangle()
				.fill(AppTheme.separator)
				.frame(height: AppSpacing.hairline)
		}
	}
}

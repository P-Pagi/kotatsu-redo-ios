import SwiftUI

public struct EmptyStateView: View {
	private let systemImage: String
	private let title: String
	private let message: String
	private let actionTitle: String?
	private let action: (() -> Void)?

	public init(
		systemImage: String,
		title: String,
		message: String,
		actionTitle: String? = nil,
		action: (() -> Void)? = nil
	) {
		self.systemImage = systemImage
		self.title = title
		self.message = message
		self.actionTitle = actionTitle
		self.action = action
	}

	public var body: some View {
		VStack(spacing: AppSpacing.sm) {
			Image(systemName: systemImage)
				.font(.system(size: 32, weight: .light))
				.foregroundStyle(AppTheme.textTertiary)
				.padding(.bottom, AppSpacing.xxs)

			Text(title)
				.font(AppTypography.sectionTitle)
				.foregroundStyle(AppTheme.textPrimary)
				.multilineTextAlignment(.center)

			Text(message)
				.font(AppTypography.body)
				.foregroundStyle(AppTheme.textSecondary)
				.multilineTextAlignment(.center)
				.frame(maxWidth: 300)

			if let actionTitle, let action {
				AppButton(actionTitle, variant: .secondary, action: action)
					.padding(.top, AppSpacing.xs)
			}
		}
		.padding(AppSpacing.lg)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(AppTheme.backgroundPrimary)
	}
}

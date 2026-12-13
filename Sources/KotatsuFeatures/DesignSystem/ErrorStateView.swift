import SwiftUI

public struct ErrorStateView: View {
	private let title: String
	private let message: String
	private let retryTitle: String
	private let onRetry: (() -> Void)?

	public init(
		title: String = "Unable to Load",
		message: String,
		retryTitle: String = "Retry",
		onRetry: (() -> Void)? = nil
	) {
		self.title = title
		self.message = message
		self.retryTitle = retryTitle
		self.onRetry = onRetry
	}

	public var body: some View {
		VStack(spacing: AppSpacing.sm) {
			Image(systemName: "exclamationmark.triangle")
				.font(.system(size: 30, weight: .light))
				.foregroundStyle(AppTheme.destructive)
				.padding(.bottom, AppSpacing.xxs)

			Text(title)
				.font(AppTypography.sectionTitle)
				.foregroundStyle(AppTheme.textPrimary)

			Text(message)
				.font(AppTypography.body)
				.foregroundStyle(AppTheme.textSecondary)
				.multilineTextAlignment(.center)
				.frame(maxWidth: 300)

			if let onRetry {
				AppButton(retryTitle, systemImage: "arrow.clockwise", variant: .secondary, action: onRetry)
					.padding(.top, AppSpacing.xs)
			}
		}
		.padding(AppSpacing.lg)
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(AppTheme.backgroundPrimary)
	}
}

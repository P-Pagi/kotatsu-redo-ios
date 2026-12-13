import SwiftUI

public struct LoadingView: View {
	private let message: String?

	public init(message: String? = nil) {
		self.message = message
	}

	public var body: some View {
		VStack(spacing: AppSpacing.sm) {
			ProgressView()
				.tint(AppTheme.textPrimary)
			if let message {
				Text(message)
					.font(AppTypography.caption)
					.foregroundStyle(AppTheme.textSecondary)
			}
		}
		.frame(maxWidth: .infinity, maxHeight: .infinity)
		.background(AppTheme.backgroundPrimary)
	}
}

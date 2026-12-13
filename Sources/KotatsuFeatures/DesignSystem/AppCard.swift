import SwiftUI

public struct AppCard<Content: View>: View {
	private let content: Content

	public init(@ViewBuilder content: () -> Content) {
		self.content = content()
	}

	public var body: some View {
		VStack(alignment: .leading, spacing: AppSpacing.xs) {
			content
		}
		.padding(AppSpacing.md)
		.frame(maxWidth: .infinity, alignment: .leading)
		.background(AppTheme.backgroundSecondary)
		.overlay(
			RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusMedium)
				.stroke(AppTheme.separator, lineWidth: 1)
		)
		.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusMedium))
	}
}

import SwiftUI

public struct MangaPlaceholder: View {
	private let aspectRatio: CGFloat

	public init(aspectRatio: CGFloat = 2.0 / 3.0) {
		self.aspectRatio = aspectRatio
	}

	public var body: some View {
		ZStack {
			AppTheme.surfaceElevated
			Image(systemName: "book.closed")
				.font(.system(size: 22, weight: .light))
				.foregroundStyle(AppTheme.textTertiary)
		}
		.aspectRatio(aspectRatio, contentMode: .fit)
		.overlay(
			RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall)
				.stroke(AppTheme.separator, lineWidth: 0.5)
		)
		.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
	}
}

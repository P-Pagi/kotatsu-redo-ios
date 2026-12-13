import SwiftUI

public struct AppTextField: View {
	private let placeholder: String
	@Binding private var text: String
	private let systemImage: String?

	public init(
		_ placeholder: String,
		text: Binding<String>,
		systemImage: String? = nil
	) {
		self.placeholder = placeholder
		self._text = text
		self.systemImage = systemImage
	}

	public var body: some View {
		HStack(spacing: AppSpacing.xs) {
			if let systemImage {
				Image(systemName: systemImage)
					.font(.system(size: 14))
					.foregroundStyle(AppTheme.textSecondary)
			}
			TextField(placeholder, text: $text)
				.font(AppTypography.body)
				.foregroundStyle(AppTheme.textPrimary)
				.textFieldStyle(.plain)

			if !text.isEmpty {
				Button {
					text = ""
				} label: {
					Image(systemName: "xmark.circle.fill")
						.font(.system(size: 14))
						.foregroundStyle(AppTheme.textTertiary)
				}
				.buttonStyle(.plain)
			}
		}
		.padding(.horizontal, AppSpacing.sm)
		.padding(.vertical, 10)
		.background(AppTheme.backgroundSecondary)
		.overlay(
			RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall)
				.stroke(AppTheme.separator, lineWidth: 1)
		)
		.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
	}
}

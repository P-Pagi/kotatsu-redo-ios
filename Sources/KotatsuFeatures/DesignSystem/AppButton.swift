import SwiftUI

public enum AppButtonVariant {
	case primary
	case secondary
	case ghost
	case destructive
}

public struct AppButton: View {
	private let title: String
	private let systemImage: String?
	private let variant: AppButtonVariant
	private let isFullWidth: Bool
	private let action: () -> Void

	public init(
		_ title: String,
		systemImage: String? = nil,
		variant: AppButtonVariant = .primary,
		isFullWidth: Bool = false,
		action: @escaping () -> Void
	) {
		self.title = title
		self.systemImage = systemImage
		self.variant = variant
		self.isFullWidth = isFullWidth
		self.action = action
	}

	public var body: some View {
		Button(action: action) {
			HStack(spacing: AppSpacing.xs) {
				if let systemImage {
					Image(systemName: systemImage)
						.font(.system(size: 14, weight: .medium))
				}
				Text(title)
					.font(AppTypography.bodyMedium)
			}
			.padding(.horizontal, AppSpacing.md)
			.padding(.vertical, AppSpacing.sm)
			.frame(maxWidth: isFullWidth ? .infinity : nil)
			.foregroundStyle(foregroundColor)
			.background(backgroundColor)
			.overlay(
				RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall)
					.stroke(borderColor, lineWidth: variant == .secondary ? 1 : 0)
			)
			.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))
		}
		.buttonStyle(.plain)
	}

	private var foregroundColor: Color {
		switch variant {
		case .primary: return AppTheme.accentInkForeground
		case .secondary: return AppTheme.textPrimary
		case .ghost: return AppTheme.textPrimary
		case .destructive: return .white
		}
	}

	private var backgroundColor: Color {
		switch variant {
		case .primary: return AppTheme.accentInk
		case .secondary: return AppTheme.backgroundSecondary
		case .ghost: return .clear
		case .destructive: return AppTheme.destructive
		}
	}

	private var borderColor: Color {
		switch variant {
		case .secondary: return AppTheme.separator
		default: return .clear
		}
	}
}

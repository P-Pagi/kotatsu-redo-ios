import SwiftUI
import UIKit

public enum AppTheme {
	public static let backgroundPrimary = dynamicColor(
		light: UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
		dark: UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1.0)
	)

	public static let backgroundSecondary = dynamicColor(
		light: UIColor(red: 0.969, green: 0.969, blue: 0.973, alpha: 1.0), // #F7F7F8
		dark: UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)
	)

	public static let surfaceElevated = dynamicColor(
		light: UIColor(red: 0.941, green: 0.941, blue: 0.949, alpha: 1.0), // #F0F0F2
		dark: UIColor(red: 0.15, green: 0.15, blue: 0.16, alpha: 1.0)
	)

	public static let textPrimary = dynamicColor(
		light: UIColor(red: 0.067, green: 0.067, blue: 0.067, alpha: 1.0), // #111111
		dark: UIColor(red: 0.95, green: 0.95, blue: 0.96, alpha: 1.0)
	)

	public static let textSecondary = dynamicColor(
		light: UIColor(red: 0.42, green: 0.42, blue: 0.431, alpha: 1.0), // #6B6B6E
		dark: UIColor(red: 0.64, green: 0.64, blue: 0.67, alpha: 1.0)
	)

	public static let textTertiary = dynamicColor(
		light: UIColor(red: 0.604, green: 0.604, blue: 0.627, alpha: 1.0), // #9A9AA0
		dark: UIColor(red: 0.46, green: 0.46, blue: 0.49, alpha: 1.0)
	)

	public static let separator = dynamicColor(
		light: UIColor(red: 0.898, green: 0.898, blue: 0.906, alpha: 1.0), // #E5E5E7
		dark: UIColor(red: 0.22, green: 0.22, blue: 0.24, alpha: 1.0)
	)

	public static let accentInk = dynamicColor(
		light: UIColor(red: 0.067, green: 0.067, blue: 0.067, alpha: 1.0), // Editorial black ink
		dark: UIColor(red: 0.95, green: 0.95, blue: 0.96, alpha: 1.0)
	)

	public static let accentInkForeground = dynamicColor(
		light: UIColor.white,
		dark: UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1.0)
	)

	public static let destructive = dynamicColor(
		light: UIColor(red: 0.78, green: 0.19, blue: 0.19, alpha: 1.0),
		dark: UIColor(red: 0.92, green: 0.34, blue: 0.34, alpha: 1.0)
	)

	private static func dynamicColor(light: UIColor, dark: UIColor) -> Color {
		Color(uiColor: UIColor { traits in
			traits.userInterfaceStyle == .dark ? dark : light
		})
	}
}

public enum AppSpacing {
	public static let xxs: CGFloat = 4
	public static let xs: CGFloat = 8
	public static let sm: CGFloat = 12
	public static let md: CGFloat = 16
	public static let lg: CGFloat = 24
	public static let xl: CGFloat = 32
	public static let hairline: CGFloat = 0.5
	public static let cornerRadiusSmall: CGFloat = 6
	public static let cornerRadiusMedium: CGFloat = 10
}

public enum AppTypography {
	public static let pageTitle = Font.system(size: 22, weight: .semibold, design: .default)
	public static let sectionTitle = Font.system(size: 16, weight: .semibold, design: .default)
	public static let body = Font.system(size: 15, weight: .regular, design: .default)
	public static let bodyMedium = Font.system(size: 15, weight: .medium, design: .default)
	public static let caption = Font.system(size: 13, weight: .regular, design: .default)
	public static let micro = Font.system(size: 11, weight: .medium, design: .default)
}

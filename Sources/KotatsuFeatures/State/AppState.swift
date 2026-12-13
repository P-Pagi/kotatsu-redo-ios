import Foundation
import Observation
import SwiftUI
import KotatsuCore

@Observable
@MainActor
public final class AppState {
	public var isUnlocked: Bool = true
	public var isNetworkAvailable: Bool = true
	public var isIncognitoActive: Bool

	public let settings: AppSettings

	public var preferredColorScheme: ColorScheme? {
		switch settings.themeMode {
		case .system: return nil
		case .light: return .light
		case .dark: return .dark
		}
	}

	public init(settings: AppSettings) {
		self.settings = settings
		self.isIncognitoActive = settings.isIncognitoModeEnabled
	}

	public func toggleIncognito() {
		isIncognitoActive.toggle()
		settings.isIncognitoModeEnabled = isIncognitoActive
	}
}

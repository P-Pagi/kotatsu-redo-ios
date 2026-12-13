import Foundation
import UIKit

public enum NovelTheme: Int, Codable, CaseIterable, Sendable {
	case light = 0
	case sepia = 1
	case dark = 2
	case black = 3

	public var displayTitle: String {
		switch self {
		case .light: return "Light"
		case .sepia: return "Sepia"
		case .dark: return "Dark"
		case .black: return "Black"
		}
	}

	public var backgroundUIColor: UIColor {
		switch self {
		case .light: return UIColor(red: 0.99, green: 0.99, blue: 0.99, alpha: 1.0)
		case .sepia: return UIColor(red: 0.96, green: 0.94, blue: 0.89, alpha: 1.0)
		case .dark: return UIColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)
		case .black: return .black
		}
	}

	public var textUIColor: UIColor {
		switch self {
		case .light: return UIColor(red: 0.08, green: 0.08, blue: 0.09, alpha: 1.0)
		case .sepia: return UIColor(red: 0.22, green: 0.17, blue: 0.12, alpha: 1.0)
		case .dark: return UIColor(red: 0.90, green: 0.90, blue: 0.91, alpha: 1.0)
		case .black: return UIColor(red: 0.85, green: 0.85, blue: 0.86, alpha: 1.0)
		}
	}

	public var secondaryUIColor: UIColor {
		switch self {
		case .light: return UIColor(white: 0.42, alpha: 1.0)
		case .sepia: return UIColor(red: 0.45, green: 0.38, blue: 0.30, alpha: 1.0)
		case .dark, .black: return UIColor(white: 0.62, alpha: 1.0)
		}
	}
}

public enum NovelFontFamily: Int, Codable, CaseIterable, Sendable {
	case system = 0
	case serif = 1
	case rounded = 2
	case monospaced = 3

	public var displayTitle: String {
		switch self {
		case .system: return "Sans Serif"
		case .serif: return "Serif"
		case .rounded: return "Rounded"
		case .monospaced: return "Monospace"
		}
	}

	public func uiFont(size: CGFloat, weight: UIFont.Weight = .regular, italic: Bool = false) -> UIFont {
		let base: UIFont
		switch self {
		case .system:
			base = .systemFont(ofSize: size, weight: weight)
		case .serif:
			if let desc = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body)
				.withDesign(.serif) {
				base = UIFont(descriptor: desc, size: size)
			} else {
				base = UIFont(name: "Georgia", size: size) ?? .systemFont(ofSize: size, weight: weight)
			}
		case .rounded:
			if let desc = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .body)
				.withDesign(.rounded) {
				base = UIFont(descriptor: desc, size: size)
			} else {
				base = .systemFont(ofSize: size, weight: weight)
			}
		case .monospaced:
			base = .monospacedSystemFont(ofSize: size, weight: weight)
		}

		var traits = base.fontDescriptor.symbolicTraits
		if weight == .bold || weight == .semibold {
			traits.insert(.traitBold)
		}
		if italic {
			traits.insert(.traitItalic)
		}
		if let modified = base.fontDescriptor.withSymbolicTraits(traits) {
			return UIFont(descriptor: modified, size: size)
		}
		return base
	}
}

public enum NovelTextAlignment: Int, Codable, CaseIterable, Sendable {
	case natural = 0
	case left = 1
	case justified = 2
	case center = 3

	public var displayTitle: String {
		switch self {
		case .natural: return "Natural"
		case .left: return "Left"
		case .justified: return "Justified"
		case .center: return "Center"
		}
	}

	public var nsTextAlignment: NSTextAlignment {
		switch self {
		case .natural: return .natural
		case .left: return .left
		case .justified: return .justified
		case .center: return .center
		}
	}
}

public struct NovelTTSPreferences: Equatable, Codable, Sendable {
	public var voiceIdentifier: String?
	public var languageCode: String
	public var speakingRate: Float
	public var pitchMultiplier: Float
	public var autoNextChapter: Bool
	public var autoScroll: Bool
	public var sentenceHighlighting: Bool

	public init(
		voiceIdentifier: String? = nil,
		languageCode: String = Locale.current.language.languageCode?.identifier ?? "en",
		speakingRate: Float = 0.5,
		pitchMultiplier: Float = 1.0,
		autoNextChapter: Bool = true,
		autoScroll: Bool = true,
		sentenceHighlighting: Bool = true
	) {
		self.voiceIdentifier = voiceIdentifier
		self.languageCode = languageCode.isEmpty ? "en" : languageCode
		self.speakingRate = min(1.0, max(0.1, speakingRate))
		self.pitchMultiplier = min(2.0, max(0.5, pitchMultiplier))
		self.autoNextChapter = autoNextChapter
		self.autoScroll = autoScroll
		self.sentenceHighlighting = sentenceHighlighting
	}
}

public struct NovelTextSelection: Equatable, Sendable {
	public let startBlock: Int
	public let startOffset: Int
	public let endBlock: Int
	public let endOffset: Int
	public let quote: String

	public init(startBlock: Int, startOffset: Int, endBlock: Int, endOffset: Int, quote: String) {
		self.startBlock = startBlock
		self.startOffset = startOffset
		self.endBlock = endBlock
		self.endOffset = endOffset
		self.quote = quote
	}
}

public struct NovelReaderPreferences: Equatable, Codable, Sendable {
	public var fontFamily: NovelFontFamily
	public var fontSize: Double
	public var lineSpacing: Double
	public var paragraphSpacing: Double
	public var textAlignment: NovelTextAlignment
	public var horizontalMargin: Double
	public var theme: NovelTheme

	public init(
		fontFamily: NovelFontFamily = .serif,
		fontSize: Double = 18,
		lineSpacing: Double = 1.45,
		paragraphSpacing: Double = 12,
		textAlignment: NovelTextAlignment = .natural,
		horizontalMargin: Double = 20,
		theme: NovelTheme = .light
	) {
		self.fontFamily = fontFamily
		self.fontSize = min(36, max(12, fontSize))
		self.lineSpacing = min(2.5, max(1.0, lineSpacing))
		self.paragraphSpacing = min(32, max(0, paragraphSpacing))
		self.textAlignment = textAlignment
		self.horizontalMargin = min(48, max(8, horizontalMargin))
		self.theme = theme
	}
}

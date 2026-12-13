import SwiftUI
import UIKit
import KotatsuDatabase
import KotatsuReader

public struct NovelTextKitView: UIViewRepresentable {
	private let content: EPUBChapterContent
	private let images: [String: UIImage]
	private let highlights: [TextHighlightRecord]
	private let ttsHighlightRange: NSRange?
	private let autoScrollToTTS: Bool
	private let preferences: NovelReaderPreferences
	private let restoreCharacterOffset: Int?
	private let scrollToAnchor: String?
	private let onTapSurface: () -> Void
	private let onInternalLink: (String) -> Void
	private let onScrollChanged: (Int, Int, Double) -> Void
	private let onSelectionChanged: ((NovelTextSelection?) -> Void)?
	private let onLayoutBlockRanges: (([NSRange], Int) -> Void)?

	public init(
		content: EPUBChapterContent,
		images: [String: UIImage],
		highlights: [TextHighlightRecord] = [],
		ttsHighlightRange: NSRange? = nil,
		autoScrollToTTS: Bool = true,
		preferences: NovelReaderPreferences,
		restoreCharacterOffset: Int? = nil,
		scrollToAnchor: String? = nil,
		onTapSurface: @escaping () -> Void,
		onInternalLink: @escaping (String) -> Void,
		onScrollChanged: @escaping (Int, Int, Double) -> Void,
		onSelectionChanged: ((NovelTextSelection?) -> Void)? = nil,
		onLayoutBlockRanges: (([NSRange], Int) -> Void)? = nil
	) {
		self.content = content
		self.images = images
		self.highlights = highlights
		self.ttsHighlightRange = ttsHighlightRange
		self.autoScrollToTTS = autoScrollToTTS
		self.preferences = preferences
		self.restoreCharacterOffset = restoreCharacterOffset
		self.scrollToAnchor = scrollToAnchor
		self.onTapSurface = onTapSurface
		self.onInternalLink = onInternalLink
		self.onScrollChanged = onScrollChanged
		self.onSelectionChanged = onSelectionChanged
		self.onLayoutBlockRanges = onLayoutBlockRanges
	}

	public func makeCoordinator() -> Coordinator {
		Coordinator(
			onTapSurface: onTapSurface,
			onInternalLink: onInternalLink,
			onScrollChanged: onScrollChanged,
			onSelectionChanged: onSelectionChanged
		)
	}

	public func makeUIView(context: Context) -> UITextView {
		// Explicitly opt into TextKit 2 (NSTextLayoutManager + NSTextContentStorage)
		let textView = UITextView(usingTextLayoutManager: true)
		textView.isEditable = false
		textView.isSelectable = true
		textView.alwaysBounceVertical = true
		textView.showsVerticalScrollIndicator = true
		textView.adjustsFontForContentSizeCategory = false
		textView.delegate = context.coordinator

		let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
		tap.cancelsTouchesInView = false
		tap.delegate = context.coordinator
		textView.addGestureRecognizer(tap)

		context.coordinator.textView = textView
		return textView
	}

	public func updateUIView(_ uiView: UITextView, context: Context) {
		context.coordinator.onTapSurface = onTapSurface
		context.coordinator.onInternalLink = onInternalLink
		context.coordinator.onScrollChanged = onScrollChanged
		context.coordinator.onSelectionChanged = onSelectionChanged

		uiView.backgroundColor = preferences.theme.backgroundUIColor
		let margin = CGFloat(preferences.horizontalMargin)
		uiView.textContainerInset = UIEdgeInsets(top: 24, left: margin, bottom: 48, right: margin)

		let chapterChanged = context.coordinator.lastChapterKey != "\(content.spineIndex)-\(content.href)"
		let prefsChanged = context.coordinator.lastPreferences != preferences
		let imagesChanged = context.coordinator.lastImageCount != images.count
		let highlightsChanged = context.coordinator.lastHighlights != highlights

		if chapterChanged || prefsChanged || imagesChanged || highlightsChanged {
			let preservedOffset = chapterChanged ? nil : currentVisibleCharacterOffset(in: uiView)
			let maxWidth = max(200, uiView.bounds.width - margin * 2)
			let built = Self.buildAttributedString(
				content: content,
				images: images,
				highlights: highlights,
				preferences: preferences,
				maxImageWidth: maxWidth
			)
			uiView.attributedText = built.attributedString
			context.coordinator.blockCharacterRanges = built.blockRanges
			context.coordinator.lastChapterKey = "\(content.spineIndex)-\(content.href)"
			context.coordinator.lastPreferences = preferences
			context.coordinator.lastImageCount = images.count
			context.coordinator.lastHighlights = highlights
			context.coordinator.lastAppliedTTSRange = nil
			onLayoutBlockRanges?(built.blockRanges, built.attributedString.length)

			if let anchor = scrollToAnchor,
			   let blockIdx = content.anchorBlockIndices[anchor],
			   built.blockRanges.indices.contains(blockIdx) {
				let range = built.blockRanges[blockIdx]
				DispatchQueue.main.async {
					uiView.scrollRangeToVisible(range)
				}
			} else if let targetOffset = preservedOffset ?? restoreCharacterOffset, targetOffset > 0 {
				let clamped = min(targetOffset, max(0, uiView.attributedText.length - 1))
				DispatchQueue.main.async {
					uiView.scrollRangeToVisible(NSRange(location: clamped, length: 1))
				}
			} else if chapterChanged {
				uiView.setContentOffset(.zero, animated: false)
			}
		} else if let anchor = scrollToAnchor,
		          context.coordinator.lastHandledAnchor != anchor,
		          let blockIdx = content.anchorBlockIndices[anchor],
		          context.coordinator.blockCharacterRanges.indices.contains(blockIdx) {
			context.coordinator.lastHandledAnchor = anchor
			let range = context.coordinator.blockCharacterRanges[blockIdx]
			DispatchQueue.main.async {
				uiView.scrollRangeToVisible(range)
			}
		}

		// Apply temporary TTS sentence highlight without mutating permanent text_highlights
		if context.coordinator.lastAppliedTTSRange != ttsHighlightRange {
			let textLength = uiView.textStorage.length
			uiView.textStorage.beginEditing()
			if let prev = context.coordinator.lastAppliedTTSRange,
			   prev.location + prev.length <= textLength {
				uiView.textStorage.removeAttribute(.backgroundColor, range: prev)
				// Re-apply any permanent user highlight overlapping the cleared range
				Self.applyHighlights(highlights, to: uiView.textStorage, blockRanges: context.coordinator.blockCharacterRanges)
			}
			if let next = ttsHighlightRange, next.length > 0, next.location + next.length <= textLength {
				let ttsColor = UIColor.systemBlue.withAlphaComponent(0.18)
				uiView.textStorage.addAttribute(.backgroundColor, value: ttsColor, range: next)
				if autoScrollToTTS {
					DispatchQueue.main.async {
						uiView.scrollRangeToVisible(next)
					}
				}
			}
			uiView.textStorage.endEditing()
			context.coordinator.lastAppliedTTSRange = ttsHighlightRange
		}
	}

	private func currentVisibleCharacterOffset(in textView: UITextView) -> Int? {
		guard textView.attributedText.length > 0 else { return nil }
		let topPoint = CGPoint(x: textView.textContainerInset.left + 8, y: textView.contentOffset.y + textView.textContainerInset.top + 8)
		if let pos = textView.closestPosition(to: topPoint) {
			return textView.offset(from: textView.beginningOfDocument, to: pos)
		}
		return nil
	}

	public static func buildAttributedString(
		content: EPUBChapterContent,
		images: [String: UIImage],
		highlights: [TextHighlightRecord] = [],
		preferences: NovelReaderPreferences,
		maxImageWidth: CGFloat
	) -> (attributedString: NSAttributedString, blockRanges: [NSRange]) {
		let result = NSMutableAttributedString()
		var blockRanges: [NSRange] = []

		let baseSize = CGFloat(preferences.fontSize)
		let textColor = preferences.theme.textUIColor
		let secondaryColor = preferences.theme.secondaryUIColor

		for block in content.blocks {
			let startLoc = result.length
			switch block.kind {
			case .heading(let level):
				let scale: CGFloat = level == 1 ? 1.45 : (level == 2 ? 1.25 : 1.12)
				let para = makeParagraphStyle(preferences: preferences, extraBefore: 10, extraAfter: 6)
				for span in block.spans {
					let font = preferences.fontFamily.uiFont(size: baseSize * scale, weight: .bold, italic: span.style.isItalic)
					result.append(makeSpanString(span, font: font, color: textColor, paragraphStyle: para))
				}
				result.append(NSAttributedString(string: "\n"))

			case .paragraph:
				let para = makeParagraphStyle(preferences: preferences)
				for span in block.spans {
					let weight: UIFont.Weight = span.style.isBold ? .bold : .regular
					let font = span.style.isCode
						? NovelFontFamily.monospaced.uiFont(size: baseSize * 0.9, weight: weight, italic: span.style.isItalic)
						: preferences.fontFamily.uiFont(size: baseSize, weight: weight, italic: span.style.isItalic)
					result.append(makeSpanString(span, font: font, color: textColor, paragraphStyle: para))
				}
				result.append(NSAttributedString(string: "\n"))

			case .blockquote:
				let para = makeParagraphStyle(preferences: preferences, headIndent: 16)
				for span in block.spans {
					let font = preferences.fontFamily.uiFont(size: baseSize * 0.95, weight: .regular, italic: true)
					result.append(makeSpanString(span, font: font, color: secondaryColor, paragraphStyle: para))
				}
				result.append(NSAttributedString(string: "\n"))

			case .listItem:
				let para = makeParagraphStyle(preferences: preferences, headIndent: 18)
				let bulletFont = preferences.fontFamily.uiFont(size: baseSize)
				result.append(NSAttributedString(string: "• ", attributes: [
					.font: bulletFont,
					.foregroundColor: textColor,
					.paragraphStyle: para,
				]))
				for span in block.spans {
					let weight: UIFont.Weight = span.style.isBold ? .bold : .regular
					let font = preferences.fontFamily.uiFont(size: baseSize, weight: weight, italic: span.style.isItalic)
					result.append(makeSpanString(span, font: font, color: textColor, paragraphStyle: para))
				}
				result.append(NSAttributedString(string: "\n"))

			case .image(let resourcePath, let alt):
				if let image = images[resourcePath], image.size.width > 0 {
					let attachment = NSTextAttachment()
					attachment.image = image
					let scale = min(1.0, maxImageWidth / image.size.width)
					attachment.bounds = CGRect(
						x: 0,
						y: 0,
						width: image.size.width * scale,
						height: image.size.height * scale
					)
					let para = makeParagraphStyle(preferences: preferences, overrideAlignment: .center)
					let attr = NSMutableAttributedString(attachment: attachment)
					attr.addAttribute(.paragraphStyle, value: para, range: NSRange(location: 0, length: attr.length))
					result.append(attr)
					result.append(NSAttributedString(string: "\n"))
				} else if let alt, !alt.isEmpty {
					let para = makeParagraphStyle(preferences: preferences, overrideAlignment: .center)
					result.append(NSAttributedString(string: "[\(alt)]\n", attributes: [
						.font: preferences.fontFamily.uiFont(size: baseSize * 0.85, italic: true),
						.foregroundColor: secondaryColor,
						.paragraphStyle: para,
					]))
				}

			case .divider:
				let para = makeParagraphStyle(preferences: preferences, overrideAlignment: .center)
				result.append(NSAttributedString(string: "———\n", attributes: [
					.font: preferences.fontFamily.uiFont(size: baseSize),
					.foregroundColor: secondaryColor,
					.paragraphStyle: para,
				]))
			}
			blockRanges.append(NSRange(location: startLoc, length: max(0, result.length - startLoc)))
		}

		applyHighlights(highlights, to: result, blockRanges: blockRanges)
		return (result, blockRanges)
	}

	private static func applyHighlights(
		_ highlights: [TextHighlightRecord],
		to attributed: NSMutableAttributedString,
		blockRanges: [NSRange]
	) {
		for hl in highlights {
			guard blockRanges.indices.contains(hl.startBlock),
			      blockRanges.indices.contains(hl.endBlock) else {
				continue
			}
			let startBase = blockRanges[hl.startBlock].location
			let endBase = blockRanges[hl.endBlock].location
			let loc = min(attributed.length, max(0, startBase + hl.startOffset))
			let end = min(attributed.length, max(loc, endBase + hl.endOffset))
			let len = end - loc
			guard len > 0 else { continue }
			let bgColor = UIColor(red: 0.98, green: 0.89, blue: 0.48, alpha: 0.45)
			attributed.addAttribute(.backgroundColor, value: bgColor, range: NSRange(location: loc, length: len))
		}
	}

	private static func makeParagraphStyle(
		preferences: NovelReaderPreferences,
		headIndent: CGFloat = 0,
		extraBefore: CGFloat = 0,
		extraAfter: CGFloat = 0,
		overrideAlignment: NSTextAlignment? = nil
	) -> NSParagraphStyle {
		let style = NSMutableParagraphStyle()
		style.lineHeightMultiple = CGFloat(preferences.lineSpacing)
		style.paragraphSpacing = CGFloat(preferences.paragraphSpacing) + extraAfter
		style.paragraphSpacingBefore = extraBefore
		style.alignment = overrideAlignment ?? preferences.textAlignment.nsTextAlignment
		style.firstLineHeadIndent = headIndent
		style.headIndent = headIndent
		return style
	}

	private static func makeSpanString(
		_ span: TextSpan,
		font: UIFont,
		color: UIColor,
		paragraphStyle: NSParagraphStyle
	) -> NSAttributedString {
		var attrs: [NSAttributedString.Key: Any] = [
			.font: font,
			.foregroundColor: color,
			.paragraphStyle: paragraphStyle,
		]
		if span.style.isUnderline {
			attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
		}
		if span.style.isStrikethrough {
			attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
		}
		if let href = span.style.linkHref,
		   let encoded = href.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
		   let url = URL(string: "kotatsu-epub://\(encoded)") {
			attrs[.link] = url
		}
		let text = span.style.rubyAnnotation.map { "\(span.text) (\($0))" } ?? span.text
		return NSAttributedString(string: text, attributes: attrs)
	}

	public final class Coordinator: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
		weak var textView: UITextView?
		var onTapSurface: () -> Void
		var onInternalLink: (String) -> Void
		var onScrollChanged: (Int, Int, Double) -> Void
		var onSelectionChanged: ((NovelTextSelection?) -> Void)?

		var lastChapterKey: String = ""
		var lastPreferences: NovelReaderPreferences?
		var lastImageCount: Int = -1
		var lastHighlights: [TextHighlightRecord] = []
		var lastAppliedTTSRange: NSRange?
		var lastHandledAnchor: String?
		var blockCharacterRanges: [NSRange] = []

		init(
			onTapSurface: @escaping () -> Void,
			onInternalLink: @escaping (String) -> Void,
			onScrollChanged: @escaping (Int, Int, Double) -> Void,
			onSelectionChanged: ((NovelTextSelection?) -> Void)?
		) {
			self.onTapSurface = onTapSurface
			self.onInternalLink = onInternalLink
			self.onScrollChanged = onScrollChanged
			self.onSelectionChanged = onSelectionChanged
		}

		public func textViewDidChangeSelection(_ textView: UITextView) {
			let range = textView.selectedRange
			guard range.length > 0, range.location != NSNotFound else {
				onSelectionChanged?(nil)
				return
			}
			let fullText = textView.attributedText.string as NSString
			let endLocation = range.location + range.length
			guard endLocation <= fullText.length else {
				onSelectionChanged?(nil)
				return
			}
			let quote = fullText.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
			guard !quote.isEmpty else {
				onSelectionChanged?(nil)
				return
			}
			let startBlock = blockCharacterRanges.lastIndex(where: { $0.location <= range.location }) ?? 0
			let endBlock = blockCharacterRanges.lastIndex(where: { $0.location <= endLocation }) ?? startBlock
			let startOffset = max(0, range.location - blockCharacterRanges[startBlock].location)
			let endOffset = max(0, endLocation - blockCharacterRanges[endBlock].location)

			onSelectionChanged?(
				NovelTextSelection(
					startBlock: startBlock,
					startOffset: startOffset,
					endBlock: endBlock,
					endOffset: endOffset,
					quote: quote
				)
			)
		}

		@objc func handleTap(_ gesture: UITapGestureRecognizer) {
			guard let textView, textView.selectedRange.length == 0 else { return }
			onTapSurface()
		}

		public func gestureRecognizer(
			_ gestureRecognizer: UIGestureRecognizer,
			shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
		) -> Bool {
			true
		}

		public func textView(
			_ textView: UITextView,
			shouldInteractWith URL: URL,
			in characterRange: NSRange,
			interaction: UITextItemInteraction
		) -> Bool {
			if URL.scheme == "kotatsu-epub" {
				let raw = URL.absoluteString.replacingOccurrences(of: "kotatsu-epub://", with: "")
				let decoded = raw.removingPercentEncoding ?? raw
				onInternalLink(decoded)
			}
			return false
		}

		public func scrollViewDidScroll(_ scrollView: UIScrollView) {
			guard let textView else { return }
			let totalLength = textView.attributedText.length
			guard totalLength > 0 else { return }

			let maxOffset = max(1, scrollView.contentSize.height - scrollView.bounds.height)
			let fraction = min(1.0, max(0.0, Double(scrollView.contentOffset.y / maxOffset)))

			let topPoint = CGPoint(
				x: textView.textContainerInset.left + 8,
				y: max(0, scrollView.contentOffset.y) + textView.textContainerInset.top + 8
			)
			let charOffset: Int
			if let pos = textView.closestPosition(to: topPoint) {
				charOffset = textView.offset(from: textView.beginningOfDocument, to: pos)
			} else {
				charOffset = Int(Double(totalLength) * fraction)
			}
			onScrollChanged(charOffset, totalLength, fraction)
		}
	}
}

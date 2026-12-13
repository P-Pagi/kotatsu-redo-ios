import Foundation
import NaturalLanguage

public struct SpeechSegment: Identifiable, Equatable, Sendable {
	public let id: Int
	public let text: String
	public let nsRange: NSRange
	public let blockIndex: Int

	public init(id: Int, text: String, nsRange: NSRange, blockIndex: Int) {
		self.id = id
		self.text = text
		self.nsRange = nsRange
		self.blockIndex = blockIndex
	}
}

public enum NovelSpeechSegmenter {
	private static let abbreviations: Set<String> = [
		"mr.", "mrs.", "ms.", "dr.", "prof.", "sr.", "jr.",
		"e.g.", "i.e.", "etc.", "vs.", "no.", "ch.", "vol.", "st."
	]

	/// Segments a plain string into ordered `SpeechSegment`s with exact UTF-16 `NSRange`s.
	public static func segment(text: String, blockIndex: Int = 0, baseUTF16Offset: Int = 0) -> [SpeechSegment] {
		guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
			return []
		}

		let tokenizer = NLTokenizer(unit: .sentence)
		tokenizer.string = text

		var rawRanges: [Range<String.Index>] = []
		tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
			rawRanges.append(range)
			return true
		}

		if rawRanges.isEmpty {
			rawRanges = [text.startIndex..<text.endIndex]
		}

		// Merge segments split prematurely on common abbreviations (e.g., "Dr. Smith")
		var mergedRanges: [Range<String.Index>] = []
		for range in rawRanges {
			let trimmed = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
			if trimmed.isEmpty || trimmed == "———" {
				continue
			}
			if let last = mergedRanges.last {
				let lastLower = text[last].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
				if abbreviations.contains(where: { lastLower.hasSuffix($0) }) {
					mergedRanges[mergedRanges.count - 1] = last.lowerBound..<range.upperBound
					continue
				}
			}
			mergedRanges.append(range)
		}

		var segments: [SpeechSegment] = []
		for (idx, strRange) in mergedRanges.enumerated() {
			guard let trimmedRange = trimmedSubstringRange(strRange, in: text) else { continue }
			let slice = String(text[trimmedRange])
			let localNS = NSRange(trimmedRange, in: text)
			let globalNS = NSRange(location: baseUTF16Offset + localNS.location, length: localNS.length)
			segments.append(SpeechSegment(id: idx, text: slice, nsRange: globalNS, blockIndex: blockIndex))
		}
		return segments
	}

	private static func trimmedSubstringRange(_ range: Range<String.Index>, in text: String) -> Range<String.Index>? {
		var start = range.lowerBound
		var end = range.upperBound
		while start < end, text[start].unicodeScalars.allSatisfy(CharacterSet.whitespacesAndNewlines.contains) {
			start = text.index(after: start)
		}
		while end > start {
			let prev = text.index(before: end)
			if text[prev].unicodeScalars.allSatisfy(CharacterSet.whitespacesAndNewlines.contains) {
				end = prev
			} else {
				break
			}
		}
		return start < end ? start..<end : nil
	}

	/// Segments an `EPUBChapterContent` aligned with rendered `blockCharacterRanges` in TextKit 2.
	public static func segment(
		content: EPUBChapterContent,
		blockCharacterRanges: [NSRange]
	) -> [SpeechSegment] {
		var all: [SpeechSegment] = []
		var nextId = 0

		for (blockIdx, block) in content.blocks.enumerated() {
			switch block.kind {
			case .divider, .image:
				continue
			case .heading, .paragraph, .blockquote, .listItem:
				let blockText = block.spans.map { span in
					span.style.rubyAnnotation.map { "\(span.text) (\($0))" } ?? span.text
				}.joined()
				let baseOffset = blockCharacterRanges.indices.contains(blockIdx)
					? blockCharacterRanges[blockIdx].location
					: 0
				let prefixLen: Int
				if case .listItem = block.kind {
					prefixLen = 2 // "• " prepended in NovelTextKitView
				} else {
					prefixLen = 0
				}
				let blockSegments = segment(
					text: blockText,
					blockIndex: blockIdx,
					baseUTF16Offset: baseOffset + prefixLen
				)
				for seg in blockSegments {
					all.append(
						SpeechSegment(
							id: nextId,
							text: seg.text,
							nsRange: seg.nsRange,
							blockIndex: blockIdx
						)
					)
					nextId += 1
				}
			}
		}
		return all
	}
}

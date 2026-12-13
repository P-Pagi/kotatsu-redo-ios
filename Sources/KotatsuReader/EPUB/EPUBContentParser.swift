import Foundation
import SwiftSoup

public enum EPUBContentParser {
	private static let blockedTags = [
		"script", "iframe", "object", "embed", "noscript", "form", "input", "button", "textarea", "select", "style", "link"
	]

	/// Parses and sanitizes chapter XHTML/HTML into semantic `TextBlock`s without executing any scripts
	/// or allowing external filesystem/network resource references.
	public static func parseChapter(
		data: Data,
		spineIndex: Int,
		chapterPath: String
	) throws -> EPUBChapterContent {
		let html = String(data: data, encoding: .utf8)
			?? String(data: data, encoding: .isoLatin1)
			?? ""
		let doc = try SwiftSoup.parse(html)

		sanitizeDocument(doc)

		let docTitle = ((try? doc.title()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
		let body = doc.body() ?? doc

		var blocks: [TextBlock] = []
		var anchorIndices: [String: Int] = [:]

		func appendBlock(_ block: TextBlock) {
			let idx = blocks.count
			if let anchor = block.anchorId, !anchor.isEmpty, anchorIndices[anchor] == nil {
				anchorIndices[anchor] = idx
			}
			blocks.append(block)
		}

		func addAnchor(_ anchor: String) {
			if anchorIndices[anchor] == nil {
				anchorIndices[anchor] = blocks.count
			}
		}

		for element in body.children().array() {
			extractBlocks(
				from: element,
				chapterPath: chapterPath,
				appendBlock: appendBlock,
				addAnchor: addAnchor
			)
		}

		if blocks.isEmpty {
			let fallbackText = ((try? body.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
			if !fallbackText.isEmpty {
				appendBlock(TextBlock(kind: .paragraph, spans: [TextSpan(text: fallbackText)]))
			}
		}

		return EPUBChapterContent(
			spineIndex: spineIndex,
			href: chapterPath,
			title: docTitle.isEmpty ? nil : docTitle,
			blocks: blocks,
			anchorBlockIndices: anchorIndices
		)
	}

	private static func sanitizeDocument(_ doc: Document) {
		for tag in blockedTags {
			_ = try? doc.select(tag).remove()
		}
		if let metas = try? doc.select("meta[http-equiv]") {
			for meta in metas {
				let equiv = ((try? meta.attr("http-equiv")) ?? "").lowercased()
				if equiv == "refresh" {
					_ = try? meta.remove()
				}
			}
		}
		if let allElements = try? doc.getAllElements() {
			for element in allElements {
				guard let attrs = element.getAttributes() else { continue }
				for attr in attrs.asList() {
					let key = attr.getKey().lowercased()
					let val = attr.getValue().trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
					if key.hasPrefix("on") {
						_ = try? element.removeAttr(attr.getKey())
					} else if (key == "href" || key == "src") && val.hasPrefix("javascript:") {
						_ = try? element.removeAttr(attr.getKey())
					} else if key == "style" && (val.contains("url(") || val.contains("expression(")) {
						_ = try? element.removeAttr(attr.getKey())
					}
				}
			}
		}
	}

	private static func extractBlocks(
		from element: Element,
		chapterPath: String,
		appendBlock: (TextBlock) -> Void,
		addAnchor: (String) -> Void
	) {
		let tag = element.tagName().lowercased()
		let anchorId = ((try? element.attr("id")) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
		let resolvedAnchor = anchorId.isEmpty ? nil : anchorId

		if let resolvedAnchor {
			addAnchor(resolvedAnchor)
		}

		switch tag {
		case "h1", "h2", "h3", "h4", "h5", "h6":
			let level = Int(String(tag.dropFirst())) ?? 1
			let spans = extractSpans(from: element, chapterPath: chapterPath, baseStyle: cssStyleHints(for: element))
			if !spans.isEmpty {
				appendBlock(TextBlock(kind: .heading(level: level), spans: spans, anchorId: resolvedAnchor))
			}
		case "p":
			// Check for standalone img inside <p>
			if let imgs = try? element.select("img"), !imgs.isEmpty() {
				for img in imgs {
					if let block = makeImageBlock(from: img, chapterPath: chapterPath, anchorId: resolvedAnchor) {
						appendBlock(block)
					}
				}
			}
			let spans = extractSpans(from: element, chapterPath: chapterPath, baseStyle: cssStyleHints(for: element))
			if !spans.isEmpty {
				appendBlock(TextBlock(kind: .paragraph, spans: spans, anchorId: resolvedAnchor))
			}
		case "blockquote":
			let spans = extractSpans(from: element, chapterPath: chapterPath, baseStyle: cssStyleHints(for: element))
			if !spans.isEmpty {
				appendBlock(TextBlock(kind: .blockquote, spans: spans, anchorId: resolvedAnchor))
			}
		case "ul", "ol":
			for child in element.children().array() where child.tagName().lowercased() == "li" {
				let spans = extractSpans(from: child, chapterPath: chapterPath, baseStyle: cssStyleHints(for: child))
				if !spans.isEmpty {
					appendBlock(TextBlock(kind: .listItem, spans: spans, anchorId: resolvedAnchor))
				}
			}
		case "img":
			if let block = makeImageBlock(from: element, chapterPath: chapterPath, anchorId: resolvedAnchor) {
				appendBlock(block)
			}
		case "hr":
			appendBlock(TextBlock(kind: .divider, spans: [], anchorId: resolvedAnchor))
		default:
			let children = element.children().array()
			if children.isEmpty {
				let spans = extractSpans(from: element, chapterPath: chapterPath, baseStyle: cssStyleHints(for: element))
				if !spans.isEmpty {
					appendBlock(TextBlock(kind: .paragraph, spans: spans, anchorId: resolvedAnchor))
				}
			} else {
				for child in children {
					extractBlocks(
						from: child,
						chapterPath: chapterPath,
						appendBlock: appendBlock,
						addAnchor: addAnchor
					)
				}
			}
		}
	}

	private static func makeImageBlock(from img: Element, chapterPath: String, anchorId: String?) -> TextBlock? {
		guard let src = try? img.attr("src"), !src.isEmpty else { return nil }
		guard let resolved = try? EPUBResourceResolver.resolve(src, relativeTo: chapterPath) else {
			return nil
		}
		let alt = try? img.attr("alt")
		return TextBlock(kind: .image(resourcePath: resolved.path, alt: alt), spans: [], anchorId: anchorId)
	}

	private static func extractSpans(
		from node: Node,
		chapterPath: String,
		baseStyle: TextSpanStyle
	) -> [TextSpan] {
		var spans: [TextSpan] = []

		for child in node.getChildNodes() {
			if let textNode = child as? TextNode {
				let raw = textNode.text()
				if !raw.isEmpty {
					spans.append(TextSpan(text: raw, style: baseStyle))
				}
			} else if let el = child as? Element {
				let tag = el.tagName().lowercased()
				if tag == "img" || blockedTags.contains(tag) {
					continue
				}
				if tag == "br" {
					spans.append(TextSpan(text: "\n", style: baseStyle))
					continue
				}
				var nextStyle = mergeStyle(baseStyle, with: cssStyleHints(for: el))
				switch tag {
				case "b", "strong":
					nextStyle.isBold = true
				case "i", "em":
					nextStyle.isItalic = true
				case "u":
					nextStyle.isUnderline = true
				case "s", "strike", "del":
					nextStyle.isStrikethrough = true
				case "code", "pre":
					nextStyle.isCode = true
				case "a":
					if let rawHref = try? el.attr("href") {
						let href = rawHref.trimmingCharacters(in: .whitespacesAndNewlines)
						if !href.isEmpty,
						   let resolved = try? EPUBResourceResolver.resolve(href, relativeTo: chapterPath) {
							nextStyle.linkHref = resolved.anchor.map { "\(resolved.path)#\($0)" } ?? resolved.path
						}
					}
				case "ruby":
					let rtText = ((try? el.select("rt").text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
					if !rtText.isEmpty {
						nextStyle.rubyAnnotation = rtText
					}
				case "rt", "rp":
					continue
				default:
					break
				}
				spans.append(contentsOf: extractSpans(from: el, chapterPath: chapterPath, baseStyle: nextStyle))
			}
		}

		return spans
	}

	private static func cssStyleHints(for element: Element) -> TextSpanStyle {
		var style = TextSpanStyle()
		let rawCSS = ((try? element.attr("style")) ?? "").lowercased()
		if rawCSS.contains("font-weight") && (rawCSS.contains("bold") || rawCSS.contains("700")) {
			style.isBold = true
		}
		if rawCSS.contains("font-style") && rawCSS.contains("italic") {
			style.isItalic = true
		}
		if rawCSS.contains("text-align") {
			if rawCSS.contains("center") { style.alignment = 2 }
			else if rawCSS.contains("right") { style.alignment = 3 }
			else if rawCSS.contains("justify") { style.alignment = 4 }
			else if rawCSS.contains("left") { style.alignment = 1 }
		}
		return style
	}

	private static func mergeStyle(_ lhs: TextSpanStyle, with rhs: TextSpanStyle) -> TextSpanStyle {
		TextSpanStyle(
			isBold: lhs.isBold || rhs.isBold,
			isItalic: lhs.isItalic || rhs.isItalic,
			isUnderline: lhs.isUnderline || rhs.isUnderline,
			isStrikethrough: lhs.isStrikethrough || rhs.isStrikethrough,
			isCode: lhs.isCode || rhs.isCode,
			alignment: rhs.alignment ?? lhs.alignment,
			linkHref: rhs.linkHref ?? lhs.linkHref,
			rubyAnnotation: rhs.rubyAnnotation ?? lhs.rubyAnnotation
		)
	}
}

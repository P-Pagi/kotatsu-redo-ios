import Foundation
import SwiftSoup

public enum EPUBResourceResolver {
	public static func directoryPath(of filePath: String) -> String {
		let normalized = filePath.replacingOccurrences(of: "\\", with: "/")
		guard let slash = normalized.lastIndex(of: "/") else { return "" }
		return String(normalized[..<slash])
	}

	public static func resolve(_ href: String, relativeTo filePath: String) throws -> (path: String, anchor: String?) {
		let dir = directoryPath(of: filePath)
		return try EPUBValidationService.resolveInternalPath(href, relativeTo: dir)
	}
}

public final class EPUBContainerParser: NSObject, XMLParserDelegate {
	private var rootfilePath: String?
	private var parseError: Error?

	public static func parseOPFPath(from data: Data) throws -> String {
		let parser = XMLParser(data: data)
		let delegate = EPUBContainerParser()
		parser.delegate = delegate
		guard parser.parse() else {
			throw EPUBError.malformedXML(parser.parserError?.localizedDescription ?? "container.xml")
		}
		if let err = delegate.parseError {
			throw err
		}
		guard let opfPath = delegate.rootfilePath, !opfPath.isEmpty else {
			throw EPUBError.missingOPF
		}
		return try EPUBValidationService.sanitizeArchivePath(opfPath)
	}

	public func parser(
		_ parser: XMLParser,
		didStartElement elementName: String,
		namespaceURI: String?,
		qualifiedName qName: String?,
		attributes attributeDict: [String: String] = [:]
	) {
		if localName(elementName) == "rootfile", rootfilePath == nil {
			if let path = attributeDict["full-path"] {
				rootfilePath = path
			}
		}
	}

	public func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
		self.parseError = parseError
	}
}

public struct EPUBParsedPackage: Equatable, Sendable {
	public let version: EPUBVersion
	public let metadata: EPUBMetadata
	public let manifestById: [String: EPUBManifestItem]
	public let spine: [EPUBSpineItem]
	public let ncxId: String?
	public let navHref: String?
}

public final class EPUBPackageParser: NSObject, XMLParserDelegate {
	private var version: EPUBVersion = .epub3
	private var title: String = ""
	private var author: String?
	private var language: String?
	private var identifier: String?
	private var coverMetaId: String?

	private var currentElement: String = ""
	private var currentText: String = ""
	private var inMetadata = false
	private var inManifest = false
	private var inSpine = false

	private var manifestItems: [String: EPUBManifestItem] = [:]
	private var spineItems: [EPUBSpineItem] = []
	private var ncxId: String?
	private var navHref: String?
	private var parseError: Error?

	public static func parse(data: Data) throws -> EPUBParsedPackage {
		let parser = XMLParser(data: data)
		let delegate = EPUBPackageParser()
		parser.delegate = delegate
		guard parser.parse() else {
			throw EPUBError.malformedXML(parser.parserError?.localizedDescription ?? "OPF")
		}
		if let err = delegate.parseError {
			throw err
		}

		var coverHref: String?
		if let coverMetaId = delegate.coverMetaId, let item = delegate.manifestItems[coverMetaId] {
			coverHref = item.href
		} else if let coverPropItem = delegate.manifestItems.values.first(where: {
			$0.properties?.split(separator: " ").contains("cover-image") == true
		}) {
			coverHref = coverPropItem.href
		}

		let finalTitle = delegate.title.trimmingCharacters(in: .whitespacesAndNewlines)
		let metadata = EPUBMetadata(
			title: finalTitle.isEmpty ? "Untitled EPUB" : finalTitle,
			author: delegate.author?.trimmingCharacters(in: .whitespacesAndNewlines),
			language: delegate.language?.trimmingCharacters(in: .whitespacesAndNewlines),
			identifier: delegate.identifier?.trimmingCharacters(in: .whitespacesAndNewlines),
			coverHref: coverHref
		)

		return EPUBParsedPackage(
			version: delegate.version,
			metadata: metadata,
			manifestById: delegate.manifestItems,
			spine: delegate.spineItems,
			ncxId: delegate.ncxId,
			navHref: delegate.navHref
		)
	}

	public func parser(
		_ parser: XMLParser,
		didStartElement elementName: String,
		namespaceURI: String?,
		qualifiedName qName: String?,
		attributes attributeDict: [String: String] = [:]
	) {
		let name = localName(elementName)
		currentElement = name
		currentText = ""

		switch name {
		case "package":
			if let ver = attributeDict["version"], ver.hasPrefix("2") {
				version = .epub2
			} else {
				version = .epub3
			}
		case "metadata":
			inMetadata = true
		case "manifest":
			inManifest = true
		case "spine":
			inSpine = true
			if let toc = attributeDict["toc"] {
				ncxId = toc
			}
		case "meta" where inMetadata:
			if attributeDict["name"] == "cover", let content = attributeDict["content"] {
				coverMetaId = content
			}
		case "item" where inManifest:
			if let id = attributeDict["id"], let href = attributeDict["href"], let mediaType = attributeDict["media-type"] {
				let props = attributeDict["properties"]
				manifestItems[id] = EPUBManifestItem(id: id, href: href, mediaType: mediaType, properties: props)
				if props?.split(separator: " ").contains("nav") == true {
					navHref = href
				}
			}
		case "itemref" where inSpine:
			if let idref = attributeDict["idref"] {
				let linear = attributeDict["linear"]?.lowercased() != "no"
				spineItems.append(EPUBSpineItem(idref: idref, linear: linear))
			}
		default:
			break
		}
	}

	public func parser(_ parser: XMLParser, foundCharacters string: String) {
		if inMetadata {
			currentText += string
		}
	}

	public func parser(
		_ parser: XMLParser,
		didEndElement elementName: String,
		namespaceURI: String?,
		qualifiedName qName: String?
	) {
		let name = localName(elementName)
		switch name {
		case "metadata":
			inMetadata = false
		case "manifest":
			inManifest = false
		case "spine":
			inSpine = false
		case "title" where inMetadata && title.isEmpty:
			title = currentText
		case "creator" where inMetadata && author == nil:
			let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
			if !trimmed.isEmpty { author = trimmed }
		case "language" where inMetadata && language == nil:
			let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
			if !trimmed.isEmpty { language = trimmed }
		case "identifier" where inMetadata && identifier == nil:
			let trimmed = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
			if !trimmed.isEmpty { identifier = trimmed }
		default:
			break
		}
		currentElement = ""
		currentText = ""
	}

	public func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
		self.parseError = parseError
	}
}

public enum EPUBManifestParser {
	public static func parse(from opfData: Data) throws -> [String: EPUBManifestItem] {
		try EPUBPackageParser.parse(data: opfData).manifestById
	}
}

public enum EPUBSpineParser {
	public static func parse(from opfData: Data) throws -> [EPUBSpineItem] {
		try EPUBPackageParser.parse(data: opfData).spine
	}
}

public enum EPUBNavigationParser {
	/// Parses EPUB 3 Navigation Document (`nav` XHTML).
	public static func parseNavXHTML(data: Data, navFilePath: String) throws -> [EPUBTOCEntry] {
		guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
			return []
		}
		let doc = try SwiftSoup.parse(html)
		let navs = try doc.select("nav")
		let tocNav = navs.first { el in
			let epubType = (try? el.attr("epub:type")) ?? ""
			let role = (try? el.attr("role")) ?? ""
			return epubType.contains("toc") || role.contains("doc-toc")
		} ?? navs.first()

		guard let tocNav, let ol = try tocNav.select("> ol").first() ?? tocNav.select("ol").first() else {
			return []
		}
		return parseList(ol, relativeTo: navFilePath)
	}

	private static func parseList(_ list: Element, relativeTo filePath: String) -> [EPUBTOCEntry] {
		var entries: [EPUBTOCEntry] = []
		for li in list.children().array() where li.tagName() == "li" {
			guard let anchorEl = try? li.select("> a").first(),
			      let rawHref = try? anchorEl.attr("href"),
			      !rawHref.isEmpty,
			      let resolved = try? EPUBResourceResolver.resolve(rawHref, relativeTo: filePath) else {
				continue
			}
			let label = ((try? anchorEl.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
			let nestedOL = try? li.select("> ol").first()
			let children = nestedOL.map { parseList($0, relativeTo: filePath) } ?? []
			entries.append(
				EPUBTOCEntry(
					id: UUID().uuidString,
					title: label.isEmpty ? resolved.path : label,
					href: resolved.path,
					anchor: resolved.anchor,
					children: children
				)
			)
		}
		return entries
	}

	/// Parses EPUB 2 NCX (`toc.ncx`).
	public static func parseNCX(data: Data, ncxFilePath: String) throws -> [EPUBTOCEntry] {
		let parser = XMLParser(data: data)
		let delegate = NCXParserDelegate(ncxFilePath: ncxFilePath)
		parser.delegate = delegate
		guard parser.parse() else {
			throw EPUBError.malformedXML(parser.parserError?.localizedDescription ?? "NCX")
		}
		return delegate.rootEntries
	}
}

private final class NCXParserDelegate: NSObject, XMLParserDelegate {
	private struct Builder {
		let id: String
		var title: String = ""
		var href: String = ""
		var anchor: String?
		var children: [EPUBTOCEntry] = []
	}

	private let ncxFilePath: String
	private var stack: [Builder] = []
	private var inNavLabel = false
	private var inText = false
	private var currentText = ""
	var rootEntries: [EPUBTOCEntry] = []

	init(ncxFilePath: String) {
		self.ncxFilePath = ncxFilePath
	}

	func parser(
		_ parser: XMLParser,
		didStartElement elementName: String,
		namespaceURI: String?,
		qualifiedName qName: String?,
		attributes attributeDict: [String: String] = [:]
	) {
		let name = localName(elementName)
		switch name {
		case "navPoint":
			let id = attributeDict["id"] ?? UUID().uuidString
			stack.append(Builder(id: id))
		case "navLabel":
			inNavLabel = true
		case "text" where inNavLabel:
			inText = true
			currentText = ""
		case "content":
			if let src = attributeDict["src"], !stack.isEmpty {
				if let resolved = try? EPUBResourceResolver.resolve(src, relativeTo: ncxFilePath) {
					stack[stack.count - 1].href = resolved.path
					stack[stack.count - 1].anchor = resolved.anchor
				}
			}
		default:
			break
		}
	}

	func parser(_ parser: XMLParser, foundCharacters string: String) {
		if inText {
			currentText += string
		}
	}

	func parser(
		_ parser: XMLParser,
		didEndElement elementName: String,
		namespaceURI: String?,
		qualifiedName qName: String?
	) {
		let name = localName(elementName)
		switch name {
		case "text":
			if inText, !stack.isEmpty {
				stack[stack.count - 1].title = currentText.trimmingCharacters(in: .whitespacesAndNewlines)
			}
			inText = false
			currentText = ""
		case "navLabel":
			inNavLabel = false
		case "navPoint":
			guard let finished = stack.popLast() else { return }
			guard !finished.href.isEmpty else { return }
			let entry = EPUBTOCEntry(
				id: finished.id,
				title: finished.title.isEmpty ? finished.href : finished.title,
				href: finished.href,
				anchor: finished.anchor,
				children: finished.children
			)
			if stack.isEmpty {
				rootEntries.append(entry)
			} else {
				stack[stack.count - 1].children.append(entry)
			}
		default:
			break
		}
	}
}

private func localName(_ elementName: String) -> String {
	if let idx = elementName.lastIndex(of: ":") {
		return String(elementName[elementName.index(after: idx)...])
	}
	return elementName
}

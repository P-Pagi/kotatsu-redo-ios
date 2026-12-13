import Foundation

public enum EPUBVersion: String, Codable, Sendable {
	case epub2 = "2.0"
	case epub3 = "3.0"
}

public struct EPUBMetadata: Equatable, Codable, Sendable {
	public let title: String
	public let author: String?
	public let language: String?
	public let identifier: String?
	public let coverHref: String?

	public init(
		title: String,
		author: String? = nil,
		language: String? = nil,
		identifier: String? = nil,
		coverHref: String? = nil
	) {
		self.title = title
		self.author = author
		self.language = language
		self.identifier = identifier
		self.coverHref = coverHref
	}
}

public struct EPUBManifestItem: Equatable, Codable, Sendable {
	public let id: String
	public let href: String
	public let mediaType: String
	public let properties: String?

	public init(id: String, href: String, mediaType: String, properties: String? = nil) {
		self.id = id
		self.href = href
		self.mediaType = mediaType
		self.properties = properties
	}
}

public struct EPUBSpineItem: Equatable, Codable, Sendable {
	public let idref: String
	public let linear: Bool

	public init(idref: String, linear: Bool = true) {
		self.idref = idref
		self.linear = linear
	}
}

public struct EPUBTOCEntry: Identifiable, Equatable, Codable, Sendable {
	public let id: String
	public let title: String
	public let href: String
	public let anchor: String?
	public let children: [EPUBTOCEntry]

	public init(
		id: String,
		title: String,
		href: String,
		anchor: String? = nil,
		children: [EPUBTOCEntry] = []
	) {
		self.id = id
		self.title = title
		self.href = href
		self.anchor = anchor
		self.children = children
	}
}

public struct EPUBDocument: Equatable, Sendable {
	public let version: EPUBVersion
	public let opfPath: String
	public let rootDirectoryPath: String
	public let metadata: EPUBMetadata
	public let manifestById: [String: EPUBManifestItem]
	public let spine: [EPUBSpineItem]
	public let toc: [EPUBTOCEntry]
	public let coverPath: String?

	public init(
		version: EPUBVersion,
		opfPath: String,
		rootDirectoryPath: String,
		metadata: EPUBMetadata,
		manifestById: [String: EPUBManifestItem],
		spine: [EPUBSpineItem],
		toc: [EPUBTOCEntry],
		coverPath: String?
	) {
		self.version = version
		self.opfPath = opfPath
		self.rootDirectoryPath = rootDirectoryPath
		self.metadata = metadata
		self.manifestById = manifestById
		self.spine = spine
		self.toc = toc
		self.coverPath = coverPath
	}

	public var spineManifestItems: [EPUBManifestItem] {
		spine.compactMap { item in
			guard item.linear else { return nil }
			return manifestById[item.idref]
		}
	}
}

public enum TextBlockKind: Equatable, Codable, Sendable {
	case heading(level: Int)
	case paragraph
	case blockquote
	case listItem
	case image(resourcePath: String, alt: String?)
	case divider
}

public struct TextSpanStyle: Equatable, Codable, Sendable {
	public var isBold: Bool
	public var isItalic: Bool
	public var isUnderline: Bool
	public var isStrikethrough: Bool
	public var isCode: Bool
	public var alignment: Int? // 0: natural, 1: left, 2: center, 3: right, 4: justified
	public var linkHref: String?
	public var rubyAnnotation: String?

	public init(
		isBold: Bool = false,
		isItalic: Bool = false,
		isUnderline: Bool = false,
		isStrikethrough: Bool = false,
		isCode: Bool = false,
		alignment: Int? = nil,
		linkHref: String? = nil,
		rubyAnnotation: String? = nil
	) {
		self.isBold = isBold
		self.isItalic = isItalic
		self.isUnderline = isUnderline
		self.isStrikethrough = isStrikethrough
		self.isCode = isCode
		self.alignment = alignment
		self.linkHref = linkHref
		self.rubyAnnotation = rubyAnnotation
	}
}

public struct TextSpan: Equatable, Codable, Sendable {
	public let text: String
	public let style: TextSpanStyle

	public init(text: String, style: TextSpanStyle = TextSpanStyle()) {
		self.text = text
		self.style = style
	}
}

public struct TextBlock: Identifiable, Equatable, Codable, Sendable {
	public let id: String
	public let kind: TextBlockKind
	public let spans: [TextSpan]
	public let anchorId: String?

	public init(
		id: String = UUID().uuidString,
		kind: TextBlockKind,
		spans: [TextSpan],
		anchorId: String? = nil
	) {
		self.id = id
		self.kind = kind
		self.spans = spans
		self.anchorId = anchorId
	}
}

public struct EPUBChapterContent: Equatable, Sendable {
	public let spineIndex: Int
	public let href: String
	public let title: String?
	public let blocks: [TextBlock]
	public let anchorBlockIndices: [String: Int]

	public init(
		spineIndex: Int,
		href: String,
		title: String? = nil,
		blocks: [TextBlock],
		anchorBlockIndices: [String: Int] = [:]
	) {
		self.spineIndex = spineIndex
		self.href = href
		self.title = title
		self.blocks = blocks
		self.anchorBlockIndices = anchorBlockIndices
	}
}

public enum EPUBError: Error, LocalizedError, Equatable, Sendable {
	case invalidArchive
	case missingContainer
	case missingOPF
	case malformedXML(String)
	case zipSlipDetected(String)
	case entryLimitExceeded
	case archiveTooLarge
	case extractionLimitExceeded
	case invalidMimeType(String)
	case resourceNotFound(String)
	case externalResourceBlocked(String)

	public var errorDescription: String? {
		switch self {
		case .invalidArchive: return "Invalid or unreadable EPUB archive."
		case .missingContainer: return "EPUB is missing META-INF/container.xml."
		case .missingOPF: return "EPUB is missing OPF package document."
		case .malformedXML(let detail): return "Malformed EPUB XML: \(detail)"
		case .zipSlipDetected(let path): return "Blocked unsafe EPUB path: \(path)"
		case .entryLimitExceeded: return "EPUB archive exceeds maximum allowed entry count."
		case .archiveTooLarge: return "EPUB file exceeds maximum allowed size."
		case .extractionLimitExceeded: return "EPUB extraction exceeded safe memory limits."
		case .invalidMimeType(let mime): return "Invalid EPUB mimetype: \(mime)"
		case .resourceNotFound(let path): return "Missing EPUB resource: \(path)"
		case .externalResourceBlocked(let url): return "Blocked external resource in EPUB: \(url)"
		}
	}
}

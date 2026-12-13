import XCTest
import ZIPFoundation
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuFeatures
@testable import KotatsuReader
@testable import KotatsuStorage

final class Phase6_6EPUBNovelTests: XCTestCase {
	func testEPUB3ParsingSpineOrderNavMetadataAndInternalLinks() async throws {
		let data = try makeSyntheticEPUB3()
		let session = try await EPUBBookSession(data: data)
		let doc = await session.document

		XCTAssertEqual(doc.version, .epub3)
		XCTAssertEqual(doc.metadata.title, "Test Novel 3")
		XCTAssertEqual(doc.metadata.author, "Test Author")
		XCTAssertEqual(doc.metadata.language, "en")
		XCTAssertEqual(doc.coverPath, "OEBPS/images/cover.png")
		XCTAssertEqual(doc.spineManifestItems.map(\.href), ["OEBPS/ch1.xhtml", "OEBPS/ch2.xhtml"])
		XCTAssertEqual(doc.toc.count, 2)
		XCTAssertEqual(doc.toc[1].anchor, "sec2")

		let ch1 = try await session.loadChapter(atSpineIndex: 0)
		XCTAssertFalse(ch1.blocks.isEmpty)
		let ch2 = try await session.loadChapter(atSpineIndex: 1)
		XCTAssertNotNil(ch2.anchorBlockIndices["sec2"])
	}

	func testEPUB2ParsingWithNCX() async throws {
		let data = try makeSyntheticEPUB2()
		let session = try await EPUBBookSession(data: data)
		let doc = await session.document

		XCTAssertEqual(doc.version, .epub2)
		XCTAssertEqual(doc.metadata.title, "Test Novel 2")
		XCTAssertEqual(doc.toc.count, 1)
		XCTAssertEqual(doc.toc[0].title, "Prologue")
		XCTAssertEqual(doc.toc[0].href, "OPS/prologue.html")
	}

	func testSecurityZipSlipAndPathTraversalRejected() throws {
		XCTAssertThrowsError(try EPUBValidationService.sanitizeArchivePath("../etc/passwd")) { error in
			XCTAssertEqual(error as? EPUBError, .zipSlipDetected("../etc/passwd"))
		}
		XCTAssertThrowsError(try EPUBValidationService.sanitizeArchivePath("/abs/path.xhtml"))
		XCTAssertThrowsError(try EPUBValidationService.resolveInternalPath("../../secret.txt", relativeTo: "OEBPS"))
		XCTAssertThrowsError(try EPUBValidationService.resolveInternalPath("https://evil.example/x.png", relativeTo: "OEBPS")) { error in
			XCTAssertEqual(error as? EPUBError, .externalResourceBlocked("https://evil.example/x.png"))
		}
	}

	func testSecurityLimitsRejectExcessiveExtraction() async throws {
		let data = try makeSyntheticEPUB3()
		let tinyLimits = EPUBValidationLimits(maxArchiveBytes: 10, maxEntryCount: 100, maxSingleEntryBytes: 100, maxTotalExtractedBytes: 100)
		do {
			_ = try await EPUBBookSession(data: data, limits: tinyLimits)
			XCTFail("Expected archiveTooLarge")
		} catch let error as EPUBError {
			XCTAssertEqual(error, .archiveTooLarge)
		}
	}

	func testHTMLSanitizationStripsScriptsIframesAndEventHandlers() throws {
		let maliciousHTML = """
		<html><body>
		<h1 id="top" onclick="alert(1)">Safe Heading</h1>
		<script>alert('xss')</script>
		<iframe src="https://evil.example"></iframe>
		<p onmouseover="steal()">Hello <a href="javascript:alert(2)">bad link</a> <a href="ch2.xhtml#sec2">good link</a></p>
		</body></html>
		"""
		let parsed = try EPUBContentParser.parseChapter(
			data: Data(maliciousHTML.utf8),
			spineIndex: 0,
			chapterPath: "OEBPS/ch1.xhtml"
		)
		let allText = parsed.blocks.flatMap(\.spans).map(\.text).joined()
		XCTAssertFalse(allText.contains("alert"))
		XCTAssertTrue(allText.contains("Safe Heading"))

		let links = parsed.blocks.flatMap(\.spans).compactMap(\.style.linkHref)
		XCTAssertEqual(links, ["OEBPS/ch2.xhtml#sec2"])
	}

	func testImportServiceContentRoutingAndProgressWithIncognito() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "epub-import-\(UUID().uuidString)"))
		let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("kotatsu-epub-test-\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: tempDir) }

		let epubURL = tempDir.appendingPathComponent("sample.epub")
		try makeSyntheticEPUB3().write(to: epubURL)

		let storage = LocalStorageManager(baseDirectoryURL: tempDir)
		let mangaStore = GRDBMangaStore(database: db)
		let chaptersStore = GRDBChaptersStore(database: db)
		let historyStore = GRDBHistoryStore(database: db)
		let prefsStore = GRDBReaderMangaPrefsStore(database: db)

		let importer = EPUBImportService(
			storageManager: storage,
			mangaStore: mangaStore,
			chaptersStore: chaptersStore,
			favouritesStore: GRDBFavouritesStore(database: db),
			database: db
		)
		let imported = try await importer.importEPUB(from: epubURL)
		XCTAssertEqual(imported.title, "Test Novel 3")
		XCTAssertEqual(imported.sourceName, "LOCAL_EPUB")

		let favs = try await GRDBFavouritesStore(database: db).fetchLibraryEntries(categoryId: nil)
		XCTAssertTrue(favs.contains(where: { $0.id == imported.id }))

		let kind = ReaderContentRouter.detectContentKind(
			sourceName: imported.sourceName,
			url: imported.url,
			persistedContentType: MangaContentType.epub.rawValue
		)
		XCTAssertEqual(kind, .novel)

		let suite = "epub-settings-\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suite)!
		let settings = AppSettings(userDefaults: defaults)
		defer { defaults.removePersistentDomain(forName: suite) }

		// Incognito mode must not save history
		settings.isIncognitoModeEnabled = true
		let vmIncognito = await NovelReaderViewModel(
			mangaId: imported.id,
			mangaStore: mangaStore,
			historyStore: historyStore,
			readerPrefsStore: prefsStore,
			appSettings: settings
		)
		await vmIncognito.start()
		await vmIncognito.onScrollChanged(characterOffset: 25, totalCharacters: 100, scrollFraction: 0.25)
		await vmIncognito.closeReader()
		let historyIncognito = try await historyStore.find(mangaId: imported.id)
		XCTAssertNil(historyIncognito)

		// Normal mode saves and restores progress + per-manga novel overrides
		settings.isIncognitoModeEnabled = false
		let vm = await NovelReaderViewModel(
			mangaId: imported.id,
			mangaStore: mangaStore,
			historyStore: historyStore,
			readerPrefsStore: prefsStore,
			appSettings: settings
		)
		await vm.start()
		await vm.updateNovelPreferences { $0.theme = .sepia; $0.fontSize = 22 }
		await vm.onScrollChanged(characterOffset: 40, totalCharacters: 100, scrollFraction: 0.4)
		await vm.closeReader()

		let savedHistory = try await historyStore.find(mangaId: imported.id)
		XCTAssertEqual(savedHistory?.page, 40)
		let savedPrefs = try await prefsStore.find(mangaId: imported.id)
		XCTAssertEqual(savedPrefs?.novelTheme, NovelTheme.sepia.rawValue)
		XCTAssertEqual(savedPrefs?.novelFontSize, 22)

		// Delete cleanup removes file and library entry
		try await importer.deleteImportedEPUB(mangaId: imported.id)
		XCTAssertFalse(FileManager.default.fileExists(atPath: imported.url))
		let favsAfterDelete = try await GRDBFavouritesStore(database: db).fetchLibraryEntries(categoryId: nil)
		XCTAssertFalse(favsAfterDelete.contains(where: { $0.id == imported.id }))
	}

	func testDuplicateFilenameInvalidEPUBCSSSanitizationAndHighlights() async throws {
		// CSS url() and <style> stripped
		let cssHTML = """
		<html><head><style>body { background: url(https://evil.example/track.png); }</style></head>
		<body><p style="background: url(https://evil.example/bg.png)">Clean text</p></body></html>
		"""
		let parsedCSS = try EPUBContentParser.parseChapter(data: Data(cssHTML.utf8), spineIndex: 0, chapterPath: "OEBPS/c.xhtml")
		let text = parsedCSS.blocks.flatMap(\.spans).map(\.text).joined()
		XCTAssertTrue(text.contains("Clean text"))
		XCTAssertFalse(text.contains("evil.example"))

		// Highlight persistence and TextKit 2 attribution across font changes
		let db = try MangaDatabase(storageMode: .inMemory(name: "epub-hl-\(UUID().uuidString)"))
		let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("kotatsu-hl-test-\(UUID().uuidString)", isDirectory: true)
		try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: tempDir) }

		let storage = LocalStorageManager(baseDirectoryURL: tempDir)
		let mangaStore = GRDBMangaStore(database: db)
		let chaptersStore = GRDBChaptersStore(database: db)
		let favStore = GRDBFavouritesStore(database: db)
		let highlightStore = GRDBTextHighlightStore(database: db)
		let importer = EPUBImportService(
			storageManager: storage,
			mangaStore: mangaStore,
			chaptersStore: chaptersStore,
			favouritesStore: favStore,
			database: db
		)

		// Invalid EPUB must fail cleanly without adding to Library
		let invalidURL = tempDir.appendingPathComponent("bad.epub")
		try Data("not-a-zip".utf8).write(to: invalidURL)
		do {
			_ = try await importer.importEPUB(from: invalidURL)
			XCTFail("Expected invalidArchive")
		} catch let err as EPUBError {
			XCTAssertEqual(err, .invalidArchive)
		}

		// Two distinct EPUBs with same filename "book.epub" get distinct IDs
		let urlA = tempDir.appendingPathComponent("book.epub")
		try makeSyntheticEPUB3().write(to: urlA)
		let importedA = try await importer.importEPUB(from: urlA)

		try makeSyntheticEPUB2().write(to: urlA)
		let importedB = try await importer.importEPUB(from: urlA)
		XCTAssertNotEqual(importedA.id, importedB.id)

		// Highlight save, reload, render, and delete
		let suite = "epub-hl-settings-\(UUID().uuidString)"
		let defaults = UserDefaults(suiteName: suite)!
		let settings = AppSettings(userDefaults: defaults)
		defer { defaults.removePersistentDomain(forName: suite) }

		let vm = await NovelReaderViewModel(
			mangaId: importedA.id,
			mangaStore: mangaStore,
			historyStore: GRDBHistoryStore(database: db),
			highlightStore: highlightStore,
			appSettings: settings
		)
		await vm.start()
		await MainActor.run {
			vm.activeSelection = NovelTextSelection(startBlock: 0, startOffset: 0, endBlock: 0, endOffset: 5, quote: "Chapt")
		}
		await vm.addHighlightFromSelection()
		let currentHighlights = await MainActor.run { vm.highlights }
		XCTAssertEqual(currentHighlights.count, 1)

		let content = await MainActor.run { vm.currentContent! }
		let built = NovelTextKitView.buildAttributedString(
			content: content,
			images: [:],
			highlights: currentHighlights,
			preferences: NovelReaderPreferences(fontSize: 24, theme: .dark),
			maxImageWidth: 320
		)
		var hasBg = false
		built.attributedString.enumerateAttribute(.backgroundColor, in: NSRange(location: 0, length: built.attributedString.length)) { val, _, _ in
			if val != nil { hasBg = true }
		}
		XCTAssertTrue(hasBg)

		if let hlId = currentHighlights.first?.id {
			await vm.deleteHighlight(id: hlId)
		}
		let remainingHL = try await highlightStore.fetch(mangaId: importedA.id, chapterId: 0)
		XCTAssertTrue(remainingHL.isEmpty)
	}

	private func makeSyntheticEPUB3() throws -> Data {
		let archive = try Archive(accessMode: .create)
		try addString("application/epub+zip", named: "mimetype", to: archive)
		try addString("""
		<?xml version="1.0"?>
		<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
		  <rootfiles>
		    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
		  </rootfiles>
		</container>
		""", named: "META-INF/container.xml", to: archive)
		try addString("""
		<?xml version="1.0" encoding="utf-8"?>
		<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
		  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
		    <dc:title>Test Novel 3</dc:title>
		    <dc:creator>Test Author</dc:creator>
		    <dc:language>en</dc:language>
		    <dc:identifier id="uid">urn:uuid:test-novel-3</dc:identifier>
		  </metadata>
		  <manifest>
		    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
		    <item id="cover" href="images/cover.png" media-type="image/png" properties="cover-image"/>
		    <item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
		    <item id="c2" href="ch2.xhtml" media-type="application/xhtml+xml"/>
		  </manifest>
		  <spine>
		    <itemref idref="c1"/>
		    <itemref idref="c2"/>
		  </spine>
		</package>
		""", named: "OEBPS/content.opf", to: archive)
		try addString("""
		<html><body><nav epub:type="toc"><ol>
		  <li><a href="ch1.xhtml">Chapter One</a></li>
		  <li><a href="ch2.xhtml#sec2">Chapter Two</a></li>
		</ol></nav></body></html>
		""", named: "OEBPS/nav.xhtml", to: archive)
		try addString("<html><head><title>Chapter 1</title></head><body><h1>Chapter One</h1><p>First paragraph of the test novel.</p></body></html>", named: "OEBPS/ch1.xhtml", to: archive)
		try addString("<html><head><title>Chapter 2</title></head><body><h1 id=\"sec2\">Chapter Two</h1><p>Second chapter content.</p></body></html>", named: "OEBPS/ch2.xhtml", to: archive)
		try addString("PNGDATA", named: "OEBPS/images/cover.png", to: archive)
		return archive.data!
	}

	private func makeSyntheticEPUB2() throws -> Data {
		let archive = try Archive(accessMode: .create)
		try addString("application/epub+zip", named: "mimetype", to: archive)
		try addString("""
		<?xml version="1.0"?>
		<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
		  <rootfiles>
		    <rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/>
		  </rootfiles>
		</container>
		""", named: "META-INF/container.xml", to: archive)
		try addString("""
		<?xml version="1.0" encoding="utf-8"?>
		<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="uid">
		  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
		    <dc:title>Test Novel 2</dc:title>
		    <dc:identifier id="uid">urn:uuid:test-novel-2</dc:identifier>
		  </metadata>
		  <manifest>
		    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>
		    <item id="p1" href="prologue.html" media-type="application/xhtml+xml"/>
		  </manifest>
		  <spine toc="ncx">
		    <itemref idref="p1"/>
		  </spine>
		</package>
		""", named: "OPS/book.opf", to: archive)
		try addString("""
		<?xml version="1.0" encoding="utf-8"?>
		<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
		  <navMap>
		    <navPoint id="np1" playOrder="1">
		      <navLabel><text>Prologue</text></navLabel>
		      <content src="prologue.html"/>
		    </navPoint>
		  </navMap>
		</ncx>
		""", named: "OPS/toc.ncx", to: archive)
		try addString("<html><body><p>Prologue text.</p></body></html>", named: "OPS/prologue.html", to: archive)
		return archive.data!
	}

	private func addString(_ content: String, named name: String, to archive: Archive) throws {
		let data = Data(content.utf8)
		try archive.addEntry(with: name, type: .file, uncompressedSize: Int64(data.count)) { pos, size in
			data.subdata(in: Int(pos)..<min(data.count, Int(pos) + size))
		}
	}
}

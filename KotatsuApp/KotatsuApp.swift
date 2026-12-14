import BackgroundTasks
import SwiftUI
import KotatsuCore
import KotatsuFeatures
import KotatsuParsers

@main
struct KotatsuApp: App {
	private static let chapterRefreshTaskId = "io.github.kotatsuredo.kotatsu.chapterRefresh"

	@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
	@Environment(\.scenePhase) private var scenePhase
	@State private var container: AppContainer?
	@State private var initError: Error?
	@State private var didRegisterBackgroundTask = false

	var body: some Scene {
		WindowGroup {
			Group {
				if let container {
					MainShellView(container: container)
						.onOpenURL { url in
							container.router.handleDeepLink(url)
						}
				} else if let initError {
					ErrorStateView(
						title: "Startup Failure",
						message: initError.localizedDescription
					) {
						Task { await bootstrap() }
					}
				} else {
					LoadingView(message: "Initializing Kotatsu...")
						.task {
							await bootstrap()
						}
				}
			}
		}
		.onChange(of: scenePhase) { _, newPhase in
			if newPhase == .background {
				scheduleChapterRefresh()
			}
		}
	}

	private func registerBackgroundChapterRefresh(container: AppContainer) {
		guard !didRegisterBackgroundTask else { return }
		didRegisterBackgroundTask = true
		BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.chapterRefreshTaskId, using: nil) { task in
			guard let refreshTask = task as? BGAppRefreshTask else {
				task.setTaskCompleted(success: false)
				return
			}
			scheduleChapterRefresh()
			let workTask = Task {
				_ = await container.chapterUpdateChecker.checkAllFavourites(notify: true)
				refreshTask.setTaskCompleted(success: true)
			}
			refreshTask.expirationHandler = {
				workTask.cancel()
			}
		}
	}

	private func scheduleChapterRefresh() {
		let request = BGAppRefreshTaskRequest(identifier: Self.chapterRefreshTaskId)
		request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60)
		try? BGTaskScheduler.shared.submit(request)
	}

	@MainActor
	private func bootstrap() async {
		do {
			initError = nil
			let args = ProcessInfo.processInfo.arguments
			let isUITesting = args.contains("--uitesting")
			let initialized: AppContainer
			if isUITesting {
				let suiteName = "kotatsu.uitesting.\(UUID().uuidString)"
				let defaults = UserDefaults(suiteName: suiteName)
				initialized = try AppContainer(userDefaults: defaults, inMemoryDatabase: true)
				if args.contains("--uitesting-seed-fixture") {
					try await initialized.parserRegistry.register(FixtureLocalParser())
					let fixtureChapter = MangaChapter(
						id: 888_002,
						title: "Chapter 1: Awakening",
						number: 1,
						url: "/fixture/c1",
						sourceName: "FIXTURE_LOCAL"
					)
					let fixtureChapter2 = MangaChapter(
						id: 888_003,
						title: "Chapter 2: Rising",
						number: 2,
						url: "/fixture/c2",
						sourceName: "FIXTURE_LOCAL"
					)
					let fixtureManga = Manga(
						id: 888_001,
						title: "Fixture E2E Manga",
						url: "/fixture/manga",
						publicUrl: "https://example.invalid/fixture/manga",
						contentRating: .safe,
						state: .ongoing,
						authors: ["Fixture Author"],
						description: "Deterministic UI test fixture manga.",
						chapters: [fixtureChapter, fixtureChapter2],
						sourceName: "FIXTURE_LOCAL"
					)
					try await initialized.mangaStore.upsertMangaWithTags(fixtureManga)
					try await initialized.chaptersStore.replaceDomainChapters(mangaId: fixtureManga.id, chapters: [fixtureChapter, fixtureChapter2])
					let categories = try await initialized.favouritesStore.getCategories(includeHidden: false)
					let targetCategoryId = categories.first?.categoryId ?? 1
					try await initialized.favouritesStore.setCategories(mangaId: fixtureManga.id, categoryIds: [targetCategoryId])
				}
				if args.contains("--uitesting-open-reader-fixture") {
					initialized.router.push(.reader(mangaId: 999_001, chapterId: 999_002, page: 0))
				}
			} else {
				initialized = try AppContainer()
			}
			appDelegate.backgroundCoordinator = initialized.backgroundDownloadCoordinator
			appDelegate.onOpenMangaId = { mangaId in
				initialized.router.push(.mangaDetails(mangaId: mangaId))
			}
			registerBackgroundChapterRefresh(container: initialized)
			container = initialized
		} catch {
			initError = error
		}
	}
}

private final class FixtureLocalParser: MangaParserProtocol, @unchecked Sendable {
	let source = AnyMangaSource(
		name: "FIXTURE_LOCAL",
		title: "Fixture Local",
		localeIdentifier: "en",
		contentType: .manga,
		isNsfw: false
	)
	let domains = ["example.invalid"]
	let sortOrders: Set<KotatsuCore.SortOrder> = [.popularity]
	let filterCapabilities = MangaListFilterCapabilities()

	private static let onePixelPNG = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aW1sAAAAASUVORK5CYII=")!

	func getList(offset: Int, order: KotatsuCore.SortOrder?, filter: MangaListFilter?) async throws -> [Manga] { [] }

	func getDetails(manga: Manga) async throws -> Manga { manga }

	func getPages(chapter: MangaChapter) async throws -> [MangaPage] {
		let dir = FileManager.default.temporaryDirectory.appendingPathComponent("kotatsu-uitest-pages", isDirectory: true)
		try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
		return try (0..<3).map { idx in
			let fileURL = dir.appendingPathComponent("ch_\(chapter.id)_p\(idx).png")
			if !FileManager.default.fileExists(atPath: fileURL.path) {
				try Self.onePixelPNG.write(to: fileURL, options: .atomic)
			}
			return MangaPage(
				id: Int64(chapter.id * 10 + Int64(idx)),
				url: fileURL.absoluteString,
				preview: nil,
				sourceName: source.name
			)
		}
	}

	func getFilterOptions() async throws -> MangaListFilterOptions { MangaListFilterOptions() }
}

import SwiftUI
import KotatsuCore
import KotatsuFeatures

@main
struct KotatsuApp: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
	@State private var container: AppContainer?
	@State private var initError: Error?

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
					let fixtureChapter = MangaChapter(
						id: 888_002,
						title: "Chapter 1: Awakening",
						number: 1,
						url: "/fixture/c1",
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
						chapters: [fixtureChapter],
						sourceName: "FIXTURE_LOCAL"
					)
					try await initialized.mangaStore.upsertMangaWithTags(fixtureManga)
					try await initialized.chaptersStore.replaceDomainChapters(mangaId: fixtureManga.id, chapters: [fixtureChapter])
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
			container = initialized
		} catch {
			initError = error
		}
	}
}

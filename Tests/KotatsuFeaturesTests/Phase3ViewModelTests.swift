import XCTest
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuNetwork
@testable import KotatsuParsers
@testable import KotatsuFeatures

@MainActor
final class Phase3ViewModelTests: XCTestCase {
	func testSearchViewModelDebounceAndCancellation() async throws {
		let container = try AppContainer(
			userDefaults: UserDefaults(suiteName: "test.p3.\(UUID().uuidString)")!,
			inMemoryDatabase: true
		)
		let vm = SearchViewModel(
			searchService: container.crossSourceSearchService,
			sourcesRepository: container.sourcesRepository,
			mangaStore: container.mangaStore
		)

		vm.onQueryChanged("one")
		vm.onQueryChanged("two")
		vm.onQueryChanged("")
		XCTAssertFalse(vm.isSearching)
		XCTAssertTrue(vm.sections.isEmpty)
	}

	func testMangaDetailsViewModelFavouriteAndBookmarkPersistence() async throws {
		let container = try AppContainer(
			userDefaults: UserDefaults(suiteName: "test.p3.det.\(UUID().uuidString)")!,
			inMemoryDatabase: true
		)
		let manga = Manga(
			id: 777,
			title: "Persisted Manga",
			url: "/777",
			publicUrl: "https://example.org/777",
			sourceName: "TEST"
		)
		try await container.mangaStore.upsertMangaWithTags(manga)

		let vm = MangaDetailsViewModel(
			mangaId: 777,
			detailsService: container.mangaDetailsService,
			mangaStore: container.mangaStore,
			favouritesStore: container.favouritesStore,
			bookmarksStore: container.bookmarksStore
		)
		await vm.load()
		await vm.quickToggleFavourite()
		XCTAssertFalse(vm.snapshot?.favouriteCategoryIds.isEmpty ?? true)

		await vm.toggleMangaBookmark()
		XCTAssertTrue(vm.snapshot?.isBookmarked ?? false)
	}
}

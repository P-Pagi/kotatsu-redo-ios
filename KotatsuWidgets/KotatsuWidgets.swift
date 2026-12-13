import WidgetKit
import SwiftUI
import KotatsuCore
import KotatsuDatabase

struct KotatsuWidgetEntry: TimelineEntry {
	let date: Date
	let items: [HistoryEntry]
}

struct KotatsuWidgetProvider: TimelineProvider {
	func placeholder(in context: Context) -> KotatsuWidgetEntry {
		KotatsuWidgetEntry(date: .now, items: [])
	}

	func getSnapshot(in context: Context, completion: @escaping (KotatsuWidgetEntry) -> Void) {
		Task {
			let items = await Self.loadRecentItems(limit: 3)
			completion(KotatsuWidgetEntry(date: .now, items: items))
		}
	}

	func getTimeline(in context: Context, completion: @escaping (Timeline<KotatsuWidgetEntry>) -> Void) {
		Task {
			let items = await Self.loadRecentItems(limit: 3)
			let entry = KotatsuWidgetEntry(date: .now, items: items)
			let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: .now) ?? .now.addingTimeInterval(1800)
			completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
		}
	}

	private static func loadRecentItems(limit: Int) async -> [HistoryEntry] {
		let config = AppConfiguration()
		let dbURL = config.mangaDatabaseURL
		guard FileManager.default.fileExists(atPath: dbURL.path) else {
			return []
		}
		do {
			let database = try MangaDatabase(storageMode: .file(dbURL))
			let store = GRDBHistoryStore(database: database)
			return try await store.listRecentEntries(limit: limit)
		} catch {
			return []
		}
	}
}

struct KotatsuRecentWidgetView: View {
	@Environment(\.widgetFamily) private var family
	let entry: KotatsuWidgetEntry

	var body: some View {
		Group {
			if entry.items.isEmpty {
				VStack(alignment: .leading, spacing: 4) {
					Label("Kotatsu", systemImage: "book.closed")
						.font(.headline)
					Text("No recent manga")
						.font(.caption)
						.foregroundStyle(.secondary)
					Text("Open Kotatsu to start reading.")
						.font(.caption2)
						.foregroundStyle(.tertiary)
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
			} else if family == .systemSmall, let first = entry.items.first {
				VStack(alignment: .leading, spacing: 6) {
					Text("Continue Reading")
						.font(.caption2.weight(.semibold))
						.foregroundStyle(.secondary)
					Text(first.mangaTitle)
						.font(.subheadline.weight(.semibold))
						.lineLimit(2)
					Spacer()
					HStack {
						Text(first.chapterLabel ?? "Page \(first.page + 1)")
							.font(.caption)
							.foregroundStyle(.secondary)
						Spacer()
						Text("\(Int((first.percent * 100).rounded()))%")
							.font(.caption2.monospacedDigit())
							.foregroundStyle(.secondary)
					}
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
				.widgetURL(URL(string: "kotatsu://manga/\(first.mangaId)"))
			} else {
				VStack(alignment: .leading, spacing: 6) {
					Text("Continue Reading")
						.font(.caption.weight(.semibold))
						.foregroundStyle(.secondary)
					ForEach(entry.items.prefix(3)) { item in
						if let url = URL(string: "kotatsu://manga/\(item.mangaId)") {
							Link(destination: url) {
								HStack {
									Text(item.mangaTitle)
										.font(.caption.weight(.medium))
										.lineLimit(1)
									Spacer()
									Text(item.chapterLabel ?? "Page \(item.page + 1)")
										.font(.caption2)
										.foregroundStyle(.secondary)
									Text("\(Int((item.percent * 100).rounded()))%")
										.font(.caption2.monospacedDigit())
										.foregroundStyle(.tertiary)
								}
							}
						}
					}
					Spacer(minLength: 0)
				}
				.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
			}
		}
		.containerBackground(.background, for: .widget)
	}
}

@main
struct KotatsuWidgets: WidgetBundle {
	var body: some Widget {
		RecentMangaWidget()
	}
}

struct RecentMangaWidget: Widget {
	let kind = "RecentMangaWidget"

	var body: some WidgetConfiguration {
		StaticConfiguration(kind: kind, provider: KotatsuWidgetProvider()) { entry in
			KotatsuRecentWidgetView(entry: entry)
		}
		.configurationDisplayName("Recent Manga")
		.description("Quickly resume your recently read manga.")
		.supportedFamilies([.systemSmall, .systemMedium])
	}
}

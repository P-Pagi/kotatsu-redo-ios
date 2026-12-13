import WidgetKit
import SwiftUI
import KotatsuCore
import KotatsuDatabase

struct KotatsuWidgetEntry: TimelineEntry {
	let date: Date
}

struct KotatsuWidgetProvider: TimelineProvider {
	func placeholder(in context: Context) -> KotatsuWidgetEntry {
		KotatsuWidgetEntry(date: .now)
	}

	func getSnapshot(in context: Context, completion: @escaping (KotatsuWidgetEntry) -> Void) {
		completion(KotatsuWidgetEntry(date: .now))
	}

	func getTimeline(in context: Context, completion: @escaping (Timeline<KotatsuWidgetEntry>) -> Void) {
		let entry = KotatsuWidgetEntry(date: .now)
		completion(Timeline(entries: [entry], policy: .never))
	}
}

struct KotatsuRecentWidgetView: View {
	let entry: KotatsuWidgetEntry

	var body: some View {
		VStack(alignment: .leading, spacing: 4) {
			Text("Kotatsu")
				.font(.headline)
			Text("Recent & Shelf widgets ready for Phase 9.")
				.font(.caption)
				.foregroundStyle(.secondary)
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

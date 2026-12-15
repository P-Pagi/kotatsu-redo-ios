import SwiftUI
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork

public struct LibraryGridView: View {
	private let entries: [LibraryMangaEntry]
	private let newChaptersByManga: [Int64: Int]
	private let imageLoader: any ImageLoading
	private let onOpenDetails: (Int64) -> Void
	private let onContinueReading: (Int64) -> Void
	private let onRemove: (Int64) -> Void

	public init(
		entries: [LibraryMangaEntry],
		newChaptersByManga: [Int64: Int] = [:],
		imageLoader: any ImageLoading,
		onOpenDetails: @escaping (Int64) -> Void,
		onContinueReading: @escaping (Int64) -> Void,
		onRemove: @escaping (Int64) -> Void
	) {
		self.entries = entries
		self.newChaptersByManga = newChaptersByManga
		self.imageLoader = imageLoader
		self.onOpenDetails = onOpenDetails
		self.onContinueReading = onContinueReading
		self.onRemove = onRemove
	}

	public var body: some View {
		ScrollView {
			LazyVGrid(
				columns: [GridItem(.adaptive(minimum: 105), spacing: AppSpacing.sm)],
				spacing: AppSpacing.md
			) {
				ForEach(entries) { entry in
					Button {
						onOpenDetails(entry.manga.id)
					} label: {
						VStack(alignment: .leading, spacing: 6) {
							ZStack(alignment: .bottomLeading) {
								MangaCoverImageView(
									urlString: entry.manga.coverUrl,
									sourceName: entry.manga.sourceName,
									imageLoader: imageLoader
								)

								if let newCount = newChaptersByManga[entry.manga.id], newCount > 0 {
									VStack {
										HStack {
											Spacer()
											Text("+\(newCount)")
												.font(AppTypography.micro)
												.fontWeight(.semibold)
												.padding(.horizontal, 6)
												.padding(.vertical, 2)
												.foregroundStyle(.white)
												.background(Color.blue)
												.clipShape(RoundedRectangle(cornerRadius: 4))
												.padding(5)
										}
										Spacer()
									}
								}

								if entry.downloadedChaptersCount > 0 {
									Text("\(entry.downloadedChaptersCount) DL")
										.font(AppTypography.micro)
										.padding(.horizontal, 5)
										.padding(.vertical, 2)
										.foregroundStyle(AppTheme.accentInkForeground)
										.background(AppTheme.accentInk.opacity(0.85))
										.clipShape(RoundedRectangle(cornerRadius: 3))
										.padding(5)
								}
							}

							Text(entry.manga.title)
								.font(AppTypography.caption)
								.foregroundStyle(AppTheme.textPrimary)
								.lineLimit(2, reservesSpace: true)
								.multilineTextAlignment(.leading)
								.frame(maxWidth: .infinity, alignment: .topLeading)

							if entry.readingPercent > 0 {
								ProgressView(value: Double(entry.readingPercent))
									.tint(AppTheme.textPrimary)
							}
						}
					}
					.buttonStyle(.plain)
					.accessibilityIdentifier("library.item.\(entry.manga.id)")
					.contextMenu {
						Button("Continue Reading", systemImage: "book.pages") {
							onContinueReading(entry.manga.id)
						}
						Button("Remove from Library", systemImage: "trash", role: .destructive) {
							onRemove(entry.manga.id)
						}
					}
				}
			}
			.padding(AppSpacing.md)
		}
	}
}

public struct LibraryListView: View {
	private let entries: [LibraryMangaEntry]
	private let newChaptersByManga: [Int64: Int]
	private let imageLoader: any ImageLoading
	private let onOpenDetails: (Int64) -> Void
	private let onContinueReading: (Int64) -> Void
	private let onRemove: (Int64) -> Void

	public init(
		entries: [LibraryMangaEntry],
		newChaptersByManga: [Int64: Int] = [:],
		imageLoader: any ImageLoading,
		onOpenDetails: @escaping (Int64) -> Void,
		onContinueReading: @escaping (Int64) -> Void,
		onRemove: @escaping (Int64) -> Void
	) {
		self.entries = entries
		self.newChaptersByManga = newChaptersByManga
		self.imageLoader = imageLoader
		self.onOpenDetails = onOpenDetails
		self.onContinueReading = onContinueReading
		self.onRemove = onRemove
	}

	public var body: some View {
		List {
			ForEach(entries) { entry in
				Button {
					onOpenDetails(entry.manga.id)
				} label: {
					HStack(spacing: AppSpacing.sm) {
						MangaCoverImageView(
							urlString: entry.manga.coverUrl,
							sourceName: entry.manga.sourceName,
							imageLoader: imageLoader
						)
						.frame(width: 56)

						VStack(alignment: .leading, spacing: 4) {
							Text(entry.manga.title)
								.font(AppTypography.bodyMedium)
								.foregroundStyle(AppTheme.textPrimary)
								.lineLimit(2)

							if let latest = entry.latestChapterTitle {
								Text(latest)
									.font(AppTypography.caption)
									.foregroundStyle(AppTheme.textSecondary)
									.lineLimit(1)
							}

							HStack(spacing: AppSpacing.xs) {
								Text("\(Int(entry.readingPercent * 100))% read")
									.font(AppTypography.micro)
									.foregroundStyle(AppTheme.textTertiary)
								if entry.downloadedChaptersCount > 0 {
									Text("\(entry.downloadedChaptersCount) downloaded")
										.font(AppTypography.micro)
										.foregroundStyle(AppTheme.textSecondary)
								}
							}
						}
						Spacer()
					}
				}
				.buttonStyle(.plain)
				.swipeActions(edge: .trailing) {
					Button("Remove", role: .destructive) {
						onRemove(entry.manga.id)
					}
				}
				.swipeActions(edge: .leading) {
					Button("Read") {
						onContinueReading(entry.manga.id)
					}
				}
			}
		}
		.listStyle(.plain)
	}
}

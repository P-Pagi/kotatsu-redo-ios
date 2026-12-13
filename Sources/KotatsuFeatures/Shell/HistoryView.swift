import SwiftUI
import KotatsuCore
import KotatsuDatabase
import KotatsuNetwork

public struct HistoryView: View {
	@Bindable private var appState: AppState
	private let historyStore: any HistoryStoreProtocol
	private let imageLoader: any ImageLoading
	private let router: AppRouter

	@State private var entries: [HistoryEntry] = []
	@State private var isLoading = false
	@State private var errorMessage: String?
	@State private var showClearConfirm = false

	public init(
		appState: AppState,
		historyStore: any HistoryStoreProtocol,
		imageLoader: any ImageLoading,
		router: AppRouter
	) {
		self.appState = appState
		self.historyStore = historyStore
		self.imageLoader = imageLoader
		self.router = router
	}

	public var body: some View {
		VStack(spacing: 0) {
			AppNavigationBar(
				title: "History",
				subtitle: appState.isIncognitoActive ? "Incognito Mode Active" : "\(entries.count) Titles"
			) {
				HStack(spacing: AppSpacing.sm) {
					if !entries.isEmpty {
						Button {
							showClearConfirm = true
						} label: {
							Image(systemName: "trash")
								.font(.system(size: 15, weight: .medium))
								.foregroundStyle(AppTheme.textPrimary)
						}
						.buttonStyle(.plain)
						.accessibilityIdentifier("history.clearButton")
					}

					Button {
						appState.toggleIncognito()
					} label: {
						Image(systemName: appState.isIncognitoActive ? "eye.slash.fill" : "eye")
							.font(.system(size: 16, weight: .medium))
							.foregroundStyle(AppTheme.textPrimary)
					}
					.buttonStyle(.plain)
					.accessibilityIdentifier("history.incognitoButton")
				}
			}

			if isLoading && entries.isEmpty {
				LoadingView(message: "Loading reading history...")
			} else if let errorMessage, entries.isEmpty {
				ErrorStateView(message: errorMessage) {
					Task { await load() }
				}
			} else if entries.isEmpty {
				EmptyStateView(
					systemImage: "clock",
					title: "No Reading History",
					message: "Manga you open and read will be recorded here unless incognito mode is enabled."
				)
			} else {
				List {
					ForEach(entries) { entry in
						HStack(spacing: AppSpacing.sm) {
							Button {
								router.push(.reader(mangaId: entry.mangaId, chapterId: entry.chapterId, page: entry.page))
							} label: {
								HStack(spacing: AppSpacing.sm) {
									MangaCoverImageView(
										urlString: entry.coverUrl,
										sourceName: entry.sourceName,
										imageLoader: imageLoader
									)
									.frame(width: 48, height: 68)
									.clipShape(RoundedRectangle(cornerRadius: AppSpacing.cornerRadiusSmall))

									VStack(alignment: .leading, spacing: 3) {
										Text(entry.mangaTitle)
											.font(AppTypography.bodyMedium)
											.foregroundStyle(AppTheme.textPrimary)
											.lineLimit(1)
										Text("\(entry.chapterLabel ?? "Page \(entry.page + 1)") • Page \(entry.page + 1)")
											.font(AppTypography.caption)
											.foregroundStyle(AppTheme.textSecondary)
											.lineLimit(1)
										Text("\(Int((entry.percent * 100).rounded()))% complete")
											.font(AppTypography.micro)
											.foregroundStyle(AppTheme.textTertiary)
									}
									Spacer()
								}
							}
							.buttonStyle(.plain)

							Button {
								router.push(.mangaDetails(mangaId: entry.mangaId))
							} label: {
								Image(systemName: "info.circle")
									.font(.system(size: 16))
									.foregroundStyle(AppTheme.textSecondary)
							}
							.buttonStyle(.plain)
						}
						.listRowBackground(AppTheme.backgroundPrimary)
						.swipeActions(edge: .trailing, allowsFullSwipe: true) {
							Button(role: .destructive) {
								Task {
									try? await historyStore.softDelete(mangaId: entry.mangaId)
									await load()
								}
							} label: {
								Label("Remove", systemImage: "trash")
							}
						}
					}
				}
				.listStyle(.plain)
				.refreshable {
					await load()
				}
			}
		}
		.background(AppTheme.backgroundPrimary)
		.task {
			await load()
		}
		.onChange(of: router.presentedReader) { _, newValue in
			if newValue == nil {
				Task { await load() }
			}
		}
		.alert("Clear Reading History?", isPresented: $showClearConfirm) {
			Button("Cancel", role: .cancel) {}
			Button("Clear All", role: .destructive) {
				Task {
					try? await historyStore.clearAll()
					await load()
				}
			}
		} message: {
			Text("All recorded reading history entries will be removed.")
		}
	}

	@MainActor
	private func load() async {
		isLoading = true
		errorMessage = nil
		do {
			entries = try await historyStore.listRecentEntries(limit: 100)
		} catch {
			errorMessage = error.localizedDescription
		}
		isLoading = false
	}
}

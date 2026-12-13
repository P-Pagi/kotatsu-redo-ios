import SwiftUI
import KotatsuReader

public struct NovelReaderView: View {
	@State private var viewModel: NovelReaderViewModel
	@State private var showTOCSheet = false
	@State private var showSettingsSheet = false
	@State private var showTTSSettingsSheet = false
	private let onClose: () -> Void

	public init(viewModel: NovelReaderViewModel, onClose: @escaping () -> Void) {
		self._viewModel = State(initialValue: viewModel)
		self.onClose = onClose
	}

	public var body: some View {
		ZStack {
			Color(uiColor: viewModel.novelPreferences.theme.backgroundUIColor)
				.ignoresSafeArea()

			if viewModel.isLoading && viewModel.currentContent == nil {
				LoadingView(message: "Loading book...")
			} else if let error = viewModel.errorMessage, viewModel.currentContent == nil {
				ErrorStateView(message: error) {
					Task { await viewModel.start() }
				}
			} else if let content = viewModel.currentContent {
				if content.blocks.isEmpty {
					EmptyStateView(
						systemImage: "doc.text",
						title: "Empty Chapter",
						message: "This section contains no readable text."
					)
				} else {
					NovelTextKitView(
						content: content,
						images: viewModel.loadedImages,
						highlights: viewModel.highlights,
						ttsHighlightRange: viewModel.speechEngine.activeRange,
						autoScrollToTTS: viewModel.ttsPreferences.autoScroll,
						preferences: viewModel.novelPreferences,
						restoreCharacterOffset: viewModel.pendingRestoreCharacterOffset,
						scrollToAnchor: viewModel.pendingScrollToAnchor,
						onTapSurface: { viewModel.toggleToolbar() },
						onInternalLink: { href in
							Task { await viewModel.handleInternalLink(href) }
						},
						onScrollChanged: { offset, total, fraction in
							viewModel.onScrollChanged(
								characterOffset: offset,
								totalCharacters: total,
								scrollFraction: fraction
							)
						},
						onSelectionChanged: { selection in
							viewModel.activeSelection = selection
						},
						onLayoutBlockRanges: { ranges, totalChars in
							viewModel.updateBlockCharacterRanges(ranges, totalCharacters: totalChars)
						}
					)
				}
			}

			if viewModel.activeSelection != nil {
				VStack {
					Spacer()
					HStack(spacing: AppSpacing.md) {
						Button("Highlight") {
							Task { await viewModel.addHighlightFromSelection() }
						}
						.font(AppTypography.bodyMedium)
						.foregroundStyle(AppTheme.textPrimary)

						Button("Cancel") {
							viewModel.activeSelection = nil
						}
						.font(AppTypography.caption)
						.foregroundStyle(AppTheme.textSecondary)
					}
					.padding(.horizontal, AppSpacing.md)
					.padding(.vertical, AppSpacing.xs)
					.background(AppTheme.backgroundPrimary.opacity(0.95))
					.clipShape(RoundedRectangle(cornerRadius: 8))
					.overlay(RoundedRectangle(cornerRadius: 8).stroke(AppTheme.separator, lineWidth: AppSpacing.hairline))
					.padding(.bottom, viewModel.isToolbarVisible ? 72 : AppSpacing.md)
				}
			}

			if viewModel.isToolbarVisible {
				VStack {
					NovelReaderToolbar(
						title: viewModel.document?.metadata.title ?? viewModel.manga?.title ?? "Book",
						chapterTitle: viewModel.currentChapterTitle,
						onClose: {
							Task {
								await viewModel.closeReader()
								onClose()
							}
						},
						onToggleTTS: { viewModel.toggleTTS() },
						onShowTOC: { showTOCSheet = true },
						onShowSettings: { showSettingsSheet = true }
					)
					Spacer()
					if viewModel.isTTSControlsVisible || viewModel.speechEngine.state.isActive {
						NovelSpeechMiniPlayer(
							engine: viewModel.speechEngine,
							onPreviousChapter: { Task { await viewModel.goToPreviousChapter() } },
							onNextChapter: { Task { await viewModel.goToNextChapter() } },
							onOpenSettings: { showTTSSettingsSheet = true },
							onDismiss: { viewModel.isTTSControlsVisible = false }
						)
					} else {
						NovelReadingProgressView(
							chapterIndex: viewModel.currentChapterIndex,
							totalChapters: viewModel.spineItems.count,
							chapterProgress: viewModel.currentScrollFraction,
							bookProgress: viewModel.overallBookProgress,
							hasPreviousChapter: viewModel.hasPreviousChapter,
							hasNextChapter: viewModel.hasNextChapter,
							onPreviousChapter: { Task { await viewModel.goToPreviousChapter() } },
							onNextChapter: { Task { await viewModel.goToNextChapter() } }
						)
					}
				}
			} else if viewModel.isTTSControlsVisible || viewModel.speechEngine.state.isActive {
				VStack {
					Spacer()
					NovelSpeechMiniPlayer(
						engine: viewModel.speechEngine,
						onPreviousChapter: { Task { await viewModel.goToPreviousChapter() } },
						onNextChapter: { Task { await viewModel.goToNextChapter() } },
						onOpenSettings: { showTTSSettingsSheet = true },
						onDismiss: { viewModel.isTTSControlsVisible = false }
					)
				}
			}
		}
		.task {
			await viewModel.start()
		}
		.onDisappear {
			Task { await viewModel.closeReader() }
		}
		.sheet(isPresented: $showTOCSheet) {
			NovelTableOfContentsView(
				toc: viewModel.toc,
				spineItems: viewModel.spineItems,
				currentChapterIndex: viewModel.currentChapterIndex,
				onSelectTOC: { entry in
					Task { await viewModel.navigateToTOCEntry(entry) }
				},
				onSelectSpineIndex: { idx in
					Task { await viewModel.openChapter(at: idx) }
				}
			)
		}
		.sheet(isPresented: $showSettingsSheet) {
			NovelReaderSettingsView(viewModel: viewModel)
		}
		.sheet(isPresented: $showTTSSettingsSheet) {
			NovelSpeechSettingsView(viewModel: viewModel)
		}
	}
}

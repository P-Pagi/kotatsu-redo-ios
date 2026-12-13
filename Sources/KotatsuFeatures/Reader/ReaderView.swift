import SwiftUI
import UIKit
import KotatsuCore
import KotatsuReader

public struct ReaderView: View {
	@State private var viewModel: ReaderViewModel
	@State private var showChaptersSheet = false
	@State private var showSettingsSheet = false
	private let onClose: () -> Void

	public init(viewModel: ReaderViewModel, onClose: @escaping () -> Void) {
		self._viewModel = State(initialValue: viewModel)
		self.onClose = onClose
	}

	public var body: some View {
		GeometryReader { geometry in
			ZStack {
				backgroundColor
					.ignoresSafeArea()

				if viewModel.isLoading && viewModel.pages.isEmpty {
					LoadingView(message: "Loading chapter...")
				} else if let error = viewModel.errorMessage, viewModel.pages.isEmpty {
					ErrorStateView(message: error) {
						if let ch = viewModel.currentChapter {
							Task { await viewModel.openChapter(ch, initialPageIndex: viewModel.currentPageIndex) }
						} else {
							Task { await viewModel.start() }
						}
					}
				} else if !viewModel.pages.isEmpty {
					readerSurface(size: geometry.size)
				}

				if viewModel.settingsSnapshot.showPageNumbers && !viewModel.isToolbarVisible && !viewModel.pages.isEmpty {
					VStack {
						Spacer()
						Button {
							viewModel.isToolbarVisible.toggle()
						} label: {
							Text("\(viewModel.currentPageIndex + 1) / \(viewModel.pages.count)")
								.font(AppTypography.micro)
								.monospacedDigit()
								.padding(.horizontal, 10)
								.padding(.vertical, 4)
								.foregroundStyle(AppTheme.textPrimary)
								.background(AppTheme.backgroundPrimary.opacity(0.85))
								.clipShape(RoundedRectangle(cornerRadius: 4))
								.padding(.bottom, AppSpacing.sm)
						}
						.buttonStyle(.plain)
						.accessibilityIdentifier("reader.pagePill")
					}
				}

				if viewModel.eraseMaskManager.isScribbleMode {
					VStack {
						ScribbleControlBar(
							manager: viewModel.eraseMaskManager,
							pageKey: viewModel.currentEraseKey
						)
						Spacer()
					}
				} else if viewModel.isToolbarVisible || (viewModel.errorMessage != nil && viewModel.pages.isEmpty) {
					VStack {
						ReaderToolbar(
							title: viewModel.manga?.title ?? "Reader",
							chapterTitle: viewModel.currentChapter?.title ?? "Chapter",
							onClose: {
								Task {
									await viewModel.closeReader()
									onClose()
								}
							},
							onShowChapters: { showChaptersSheet = true },
							onShowSettings: { showSettingsSheet = true },
							onZoomIn: { viewModel.sendZoomCommand(.zoomIn) },
							onZoomOut: { viewModel.sendZoomCommand(.zoomOut) },
							onResetZoom: { viewModel.sendZoomCommand(.reset) },
							isScribbleMode: viewModel.eraseMaskManager.isScribbleMode,
							onToggleScribble: { viewModel.toggleScribbleMode() }
						)
						Spacer()
						ReaderProgressSlider(
							currentPage: viewModel.currentPageIndex,
							totalPages: viewModel.pages.count,
							hasPreviousChapter: viewModel.hasPreviousChapter,
							hasNextChapter: viewModel.hasNextChapter,
							onPreviousChapter: { Task { await viewModel.goToPreviousChapter() } },
							onNextChapter: { Task { await viewModel.goToNextChapter() } },
							onSelectPage: { viewModel.onPageChanged(to: $0) }
						)
					}
				}
			}
			.onChange(of: geometry.size) { _, newSize in
				viewModel.updateLandscape(newSize.width > newSize.height)
			}
			.onAppear {
				viewModel.updateLandscape(geometry.size.width > geometry.size.height)
				UIApplication.shared.isIdleTimerDisabled = viewModel.settingsSnapshot.keepScreenAwake
			}
			.onChange(of: viewModel.settingsSnapshot.keepScreenAwake) { _, keepAwake in
				UIApplication.shared.isIdleTimerDisabled = keepAwake
			}
			.onDisappear {
				UIApplication.shared.isIdleTimerDisabled = false
				Task { await viewModel.closeReader() }
			}
		}
		.statusBarHidden(viewModel.settingsSnapshot.isFullscreen && !viewModel.isToolbarVisible)
		.task {
			await viewModel.start()
		}
		.sheet(isPresented: $showChaptersSheet) {
			ReaderChapterSelector(
				chapters: viewModel.chapters,
				currentChapterId: viewModel.currentChapter?.id
			) { chapter in
				Task { await viewModel.openChapter(chapter, initialPageIndex: 0) }
			}
		}
		.sheet(isPresented: $showSettingsSheet) {
			ReaderSettingsView(viewModel: viewModel)
		}
	}

	@ViewBuilder
	private func readerSurface(size: CGSize) -> some View {
		switch viewModel.settingsSnapshot.mode {
		case .webtoon:
			webtoonScrollReader()
		case .vertical:
			verticalPagedReader(size: size)
		case .standard:
			horizontalPagedReader(isRTL: false)
		case .reversed:
			horizontalPagedReader(isRTL: true)
		}
	}

	private func horizontalPagedReader(isRTL: Bool) -> some View {
		TabView(
			selection: Binding(
				get: { viewModel.currentSpreadIndex },
				set: { newIndex in
					guard !viewModel.eraseMaskManager.isScribbleMode else { return }
					viewModel.onSpreadChanged(to: newIndex)
				}
			)
		) {
			ForEach(Array(viewModel.spreads.enumerated()), id: \.element.id) { index, spread in
				HStack(spacing: viewModel.settingsSnapshot.pageGap) {
					ForEach(spread.pages) { page in
						let eraseKey = ErasePageKey(mangaId: viewModel.mangaId, chapterId: page.chapterId, pageIndex: page.index)
						ReaderPageCellView(
							page: page,
							zoomMode: viewModel.settingsSnapshot.zoomMode,
							maxZoomScale: CGFloat(viewModel.settingsSnapshot.maxZoomScale),
							doubleTapZoomScale: CGFloat(viewModel.settingsSnapshot.doubleTapZoomScale),
							resetZoomOnPageChange: viewModel.settingsSnapshot.resetZoomOnPageChange,
							isActivePage: index == viewModel.currentSpreadIndex,
							zoomCommand: index == viewModel.currentSpreadIndex ? viewModel.zoomCommand : nil,
							filterConfig: viewModel.settingsSnapshot.imageFilter,
							filterPipeline: viewModel.filterPipeline,
							eraseState: viewModel.eraseMaskManager.state(for: eraseKey),
							isScribbleMode: viewModel.eraseMaskManager.isScribbleMode,
							scribbleBrushSize: viewModel.eraseMaskManager.brushSize,
							scribbleColorMode: viewModel.eraseMaskManager.colorMode,
							readerBackground: viewModel.settingsSnapshot.background,
							onCommitStroke: { stroke in
								viewModel.eraseMaskManager.commitStroke(stroke, for: eraseKey)
							},
							onSingleTap: { normalizedPoint, isZoomed in
								viewModel.handleTap(atNormalizedPoint: normalizedPoint, isZoomed: isZoomed)
							},
							loadImage: { try await viewModel.loadImage(for: $0) }
						)
					}
				}
				.tag(index)
			}
		}
		.tabViewStyle(.page(indexDisplayMode: .never))
		.environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
	}

	private func verticalPagedReader(size: CGSize) -> some View {
		ScrollView(.vertical) {
			LazyVStack(spacing: 0) {
				ForEach(viewModel.pages) { page in
					let eraseKey = ErasePageKey(mangaId: viewModel.mangaId, chapterId: page.chapterId, pageIndex: page.index)
					ReaderPageCellView(
						page: page,
						zoomMode: viewModel.settingsSnapshot.zoomMode,
						maxZoomScale: CGFloat(viewModel.settingsSnapshot.maxZoomScale),
						doubleTapZoomScale: CGFloat(viewModel.settingsSnapshot.doubleTapZoomScale),
						resetZoomOnPageChange: viewModel.settingsSnapshot.resetZoomOnPageChange,
						isActivePage: page.index == viewModel.currentPageIndex,
						zoomCommand: page.index == viewModel.currentPageIndex ? viewModel.zoomCommand : nil,
						filterConfig: viewModel.settingsSnapshot.imageFilter,
						filterPipeline: viewModel.filterPipeline,
						eraseState: viewModel.eraseMaskManager.state(for: eraseKey),
						isScribbleMode: viewModel.eraseMaskManager.isScribbleMode,
						scribbleBrushSize: viewModel.eraseMaskManager.brushSize,
						scribbleColorMode: viewModel.eraseMaskManager.colorMode,
						readerBackground: viewModel.settingsSnapshot.background,
						onCommitStroke: { stroke in
							viewModel.eraseMaskManager.commitStroke(stroke, for: eraseKey)
						},
						onSingleTap: { normalizedPoint, isZoomed in
							viewModel.handleTap(atNormalizedPoint: normalizedPoint, isZoomed: isZoomed)
						},
						loadImage: { try await viewModel.loadImage(for: $0) }
					)
					.frame(width: size.width, height: size.height)
					.onAppear {
						viewModel.onPageChanged(to: page.index)
					}
				}
			}
			.scrollTargetLayout()
		}
		.scrollDisabled(viewModel.eraseMaskManager.isScribbleMode)
		.scrollTargetBehavior(.paging)
	}

	private func webtoonScrollReader() -> some View {
		ScrollView(.vertical) {
			LazyVStack(spacing: viewModel.settingsSnapshot.pageGap) {
				ForEach(viewModel.pages) { page in
					let eraseKey = ErasePageKey(mangaId: viewModel.mangaId, chapterId: page.chapterId, pageIndex: page.index)
					ReaderPageCellView(
						page: page,
						zoomMode: viewModel.settingsSnapshot.zoomMode,
						filterConfig: viewModel.settingsSnapshot.imageFilter,
						filterPipeline: viewModel.filterPipeline,
						eraseState: viewModel.eraseMaskManager.state(for: eraseKey),
						isScribbleMode: viewModel.eraseMaskManager.isScribbleMode,
						scribbleBrushSize: viewModel.eraseMaskManager.brushSize,
						scribbleColorMode: viewModel.eraseMaskManager.colorMode,
						readerBackground: viewModel.settingsSnapshot.background,
						onCommitStroke: { stroke in
							viewModel.eraseMaskManager.commitStroke(stroke, for: eraseKey)
						},
						fitWidthForWebtoon: true,
						loadImage: { try await viewModel.loadImage(for: $0) }
					)
					.onAppear {
						viewModel.onPageChanged(to: page.index)
					}
				}
			}
		}
		.scrollDisabled(viewModel.eraseMaskManager.isScribbleMode)
		.contentShape(Rectangle())
		.onTapGesture {
			guard !viewModel.eraseMaskManager.isScribbleMode else { return }
			viewModel.handleTap(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), isZoomed: false)
		}
	}

	private var backgroundColor: Color {
		switch viewModel.settingsSnapshot.background {
		case .systemDefault: return AppTheme.backgroundPrimary
		case .white: return .white
		case .black: return .black
		case .sepia: return Color(red: 0.96, green: 0.94, blue: 0.89)
		}
	}
}

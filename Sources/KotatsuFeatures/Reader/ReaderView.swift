import SwiftUI
import UIKit
import KotatsuCore
import KotatsuReader

public struct ReaderView: View {
	@State private var viewModel: ReaderViewModel
	@State private var showChaptersSheet = false
	@State private var showSettingsSheet = false
	@State private var webtoonZoomScale: CGFloat = 1.0
	@State private var webtoonLastZoomScale: CGFloat = 1.0
	@State private var restoredScrollChapterId: Int64?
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
							chapterTitle: viewModel.currentChapter?.shortDisplayTitle ?? "Chapter",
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
			webtoonScrollReader(size: size)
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

	private func webtoonScrollReader(size: CGSize) -> some View {
		ScrollViewReader { proxy in
			ScrollView(.vertical) {
				LazyVStack(spacing: 0) {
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
							containerWidth: size.width,
							loadImage: { try await viewModel.loadImage(for: $0) }
						)
						.id(page.id)
						.onAppear {
							viewModel.onPageChanged(to: page.index)
						}
					}

					if viewModel.hasNextChapter {
						if viewModel.autoNextChapter {
							HStack(spacing: AppSpacing.xs) {
								ProgressView()
								Text("Loading \(viewModel.nextChapterLabel ?? "Next Chapter")...")
									.font(AppTypography.caption)
									.foregroundStyle(AppTheme.textSecondary)
							}
							.frame(maxWidth: .infinity)
							.padding(.vertical, AppSpacing.lg)
							.task(id: viewModel.currentChapter?.id) {
								guard !viewModel.isLoading else { return }
								try? await Task.sleep(nanoseconds: 300_000_000)
								guard !Task.isCancelled, viewModel.autoNextChapter, viewModel.hasNextChapter else { return }
								await viewModel.goToNextChapter()
							}
						} else {
							VStack(spacing: AppSpacing.sm) {
								AppButton(
									"Continue to \(viewModel.nextChapterLabel ?? "Next Chapter")",
									systemImage: "arrow.right.circle.fill",
									variant: .primary
								) {
									Task { await viewModel.goToNextChapter() }
								}
							}
							.padding(.horizontal, AppSpacing.md)
							.padding(.vertical, AppSpacing.xl)
						}
					}
				}
				.scaleEffect(webtoonZoomScale, anchor: .center)
			}
			.scrollDisabled(viewModel.eraseMaskManager.isScribbleMode)
			.simultaneousGesture(
				MagnifyGesture()
					.onChanged { value in
						guard !viewModel.eraseMaskManager.isScribbleMode else { return }
						let maxScale = CGFloat(viewModel.settingsSnapshot.maxZoomScale)
						webtoonZoomScale = min(max(1.0, webtoonLastZoomScale * value.magnification), maxScale)
					}
					.onEnded { _ in
						webtoonLastZoomScale = webtoonZoomScale
					}
			)
			.contentShape(Rectangle())
			.onTapGesture(count: 2) {
				guard !viewModel.eraseMaskManager.isScribbleMode else { return }
				withAnimation(.easeInOut(duration: 0.2)) {
					if webtoonZoomScale > 1.05 {
						webtoonZoomScale = 1.0
						webtoonLastZoomScale = 1.0
					} else {
						let target = min(CGFloat(viewModel.settingsSnapshot.doubleTapZoomScale), CGFloat(viewModel.settingsSnapshot.maxZoomScale))
						webtoonZoomScale = max(1.5, target)
						webtoonLastZoomScale = webtoonZoomScale
					}
				}
			}
			.onTapGesture(count: 1) {
				guard !viewModel.eraseMaskManager.isScribbleMode else { return }
				viewModel.handleTap(atNormalizedPoint: CGPoint(x: 0.5, y: 0.5), isZoomed: webtoonZoomScale > 1.05)
			}
			.onAppear {
				restoreWebtoonScrollIfNeeded(proxy: proxy)
			}
			.onChange(of: viewModel.currentChapter?.id) { _, _ in
				restoredScrollChapterId = nil
				restoreWebtoonScrollIfNeeded(proxy: proxy)
			}
			.onChange(of: viewModel.pages.count) { _, _ in
				restoreWebtoonScrollIfNeeded(proxy: proxy)
			}
		}
	}

	private func restoreWebtoonScrollIfNeeded(proxy: ScrollViewProxy) {
		guard let chapterId = viewModel.currentChapter?.id,
		      restoredScrollChapterId != chapterId,
		      viewModel.pages.indices.contains(viewModel.currentPageIndex) else {
			return
		}
		restoredScrollChapterId = chapterId
		let targetId = viewModel.pages[viewModel.currentPageIndex].id
		DispatchQueue.main.async {
			proxy.scrollTo(targetId, anchor: .top)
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

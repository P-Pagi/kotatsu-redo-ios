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
	@State private var webtoonScrollViewRef = WebtoonScrollViewRef()
	@State private var showTapZoneHint = false
	@State private var isAutoScrolling = false
	@State private var autoScrollSpeed: Double = 1.0
	@State private var extraDimOpacity: Double = 0.0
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
					if extraDimOpacity > 0.01 {
						Color.black
							.opacity(extraDimOpacity)
							.ignoresSafeArea()
							.allowsHitTesting(false)
					}
					if viewModel.settingsSnapshot.isTapZonesEnabled,
					   !viewModel.eraseMaskManager.isScribbleMode,
					   (viewModel.isToolbarVisible || showTapZoneHint) {
						TapZoneGuideOverlay(
							mode: viewModel.settingsSnapshot.mode,
							edgeWidth: CGFloat(viewModel.settingsSnapshot.tapZoneEdgeWidth)
						)
						.allowsHitTesting(false)
						.transition(.opacity)
					}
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
							onToggleScribble: { viewModel.toggleScribbleMode() },
							isAutoScrolling: isAutoScrolling,
							onToggleAutoScroll: viewModel.settingsSnapshot.mode == .webtoon ? {
								isAutoScrolling.toggle()
								if isAutoScrolling {
									viewModel.isToolbarVisible = false
								}
							} : nil
						)
						Spacer()
						if viewModel.isToolbarVisible {
							HStack(spacing: AppSpacing.xs) {
								Image(systemName: "moon.fill")
									.font(.system(size: 12))
									.foregroundStyle(AppTheme.textSecondary)
								Text("Dim")
									.font(AppTypography.micro)
									.foregroundStyle(AppTheme.textSecondary)
								Slider(value: $extraDimOpacity, in: 0...0.7)
									.frame(width: 110)
									.tint(AppTheme.textPrimary)
							}
							.padding(.horizontal, AppSpacing.sm)
							.padding(.vertical, 6)
							.background(AppTheme.backgroundPrimary.opacity(0.92))
							.clipShape(Capsule())
							.padding(.bottom, AppSpacing.xs)
						}
						ReaderProgressSlider(
							currentPage: viewModel.currentPageIndex,
							totalPages: viewModel.pages.count,
							hasPreviousChapter: viewModel.hasPreviousChapter,
							hasNextChapter: viewModel.hasNextChapter,
							onPreviousChapter: { Task { await viewModel.goToPreviousChapter() } },
							onNextChapter: { Task { await viewModel.goToNextChapter() } },
							onSelectPage: { viewModel.jumpToPage($0) }
						)
					}
				}
			}
			.task(id: isAutoScrolling) {
				guard isAutoScrolling else { return }
				while !Task.isCancelled && isAutoScrolling {
					if !viewModel.isToolbarVisible && !viewModel.eraseMaskManager.isScribbleMode && viewModel.settingsSnapshot.mode == .webtoon {
						webtoonScrollViewRef.scrollAutoStep(points: CGFloat(autoScrollSpeed * 2.0))
					}
					try? await Task.sleep(nanoseconds: 33_000_000)
				}
			}
			.overlay(alignment: .bottomTrailing) {
				if isAutoScrolling && !viewModel.isToolbarVisible {
					HStack(spacing: 8) {
						Button {
							if autoScrollSpeed < 1.0 { autoScrollSpeed = 1.0 }
							else if autoScrollSpeed < 2.0 { autoScrollSpeed = 2.0 }
							else { autoScrollSpeed = 0.5 }
						} label: {
							Text(String(format: "%.1fx", autoScrollSpeed))
								.font(AppTypography.micro)
								.monospacedDigit()
						}
						.buttonStyle(.plain)

						Button {
							isAutoScrolling = false
						} label: {
							Image(systemName: "pause.fill")
								.font(.system(size: 12))
						}
						.buttonStyle(.plain)
					}
					.foregroundStyle(.white)
					.padding(.horizontal, 12)
					.padding(.vertical, 7)
					.background(Color.black.opacity(0.72))
					.clipShape(Capsule())
					.padding(.trailing, AppSpacing.md)
					.padding(.bottom, AppSpacing.lg)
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
		.task(id: viewModel.currentChapter?.id) {
			guard viewModel.settingsSnapshot.isTapZonesEnabled else { return }
			showTapZoneHint = true
			try? await Task.sleep(nanoseconds: 2_000_000_000)
			if !Task.isCancelled {
				withAnimation(.easeOut(duration: 0.35)) {
					showTapZoneHint = false
				}
			}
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
							loadImage: { try await viewModel.loadImage(for: $0) },
							loadImageWithProgress: { page, onProgress in
								try await viewModel.loadImage(for: page, onProgress: onProgress)
							}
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
		ScrollViewReader { proxy in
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
							loadImage: { try await viewModel.loadImage(for: $0) },
							loadImageWithProgress: { page, onProgress in
								try await viewModel.loadImage(for: page, onProgress: onProgress)
							}
						)
						.id(page.id)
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
			.onChange(of: viewModel.pageJumpRequest?.token) { _, _ in
				guard let req = viewModel.pageJumpRequest,
				      viewModel.pages.indices.contains(req.index) else { return }
				let targetId = viewModel.pages[req.index].id
				withAnimation(.easeInOut(duration: 0.2)) {
					proxy.scrollTo(targetId, anchor: .top)
				}
			}
		}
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
							loadImage: { try await viewModel.loadImage(for: $0) },
							loadImageWithProgress: { page, onProgress in
								try await viewModel.loadImage(for: page, onProgress: onProgress)
							}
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
				.background(WebtoonScrollViewBridge(ref: webtoonScrollViewRef))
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
			.onTapGesture(count: 1, coordinateSpace: .local) { location in
				guard !viewModel.eraseMaskManager.isScribbleMode else { return }
				let normalizedX = size.width > 0 ? min(max(0, location.x / size.width), 1) : 0.5
				let normalizedY = size.height > 0 ? min(max(0, location.y / size.height), 1) : 0.5
				let action = TapGridDispatcher.resolveWebtoonAction(
					normalizedPoint: CGPoint(x: normalizedX, y: normalizedY),
					isZoomed: webtoonZoomScale > 1.05,
					isTapZonesEnabled: viewModel.settingsSnapshot.isTapZonesEnabled,
					edgeWidth: CGFloat(viewModel.settingsSnapshot.tapZoneEdgeWidth),
					centerAction: viewModel.settingsSnapshot.tapZoneCenterAction
				)
				switch action {
				case .scrollUp:
					webtoonScrollViewRef.scrollStep(down: false)
				case .scrollDown:
					webtoonScrollViewRef.scrollStep(down: true)
				default:
					viewModel.executeTapAction(action)
				}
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
			.onChange(of: viewModel.pageJumpRequest?.token) { _, _ in
				guard let req = viewModel.pageJumpRequest,
				      viewModel.pages.indices.contains(req.index) else { return }
				let targetId = viewModel.pages[req.index].id
				withAnimation(.easeInOut(duration: 0.2)) {
					proxy.scrollTo(targetId, anchor: .top)
				}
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

@MainActor
private final class WebtoonScrollViewRef {
	weak var scrollView: UIScrollView?

	func scrollStep(down: Bool) {
		guard let scrollView else { return }
		let step = max(180, scrollView.bounds.height * 0.45)
		let minY = -scrollView.adjustedContentInset.top
		let maxY = max(minY, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
		let targetY = min(max(scrollView.contentOffset.y + (down ? step : -step), minY), maxY)
		scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: targetY), animated: true)
	}

	func scrollAutoStep(points: CGFloat) {
		guard let scrollView else { return }
		let minY = -scrollView.adjustedContentInset.top
		let maxY = max(minY, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
		let nextY = min(max(scrollView.contentOffset.y + points, minY), maxY)
		scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: nextY), animated: false)
	}
}

private struct WebtoonScrollViewBridge: UIViewRepresentable {
	let ref: WebtoonScrollViewRef

	func makeUIView(context: Context) -> UIView {
		let view = UIView(frame: .zero)
		view.isUserInteractionEnabled = false
		view.backgroundColor = .clear
		DispatchQueue.main.async {
			attachScrollView(from: view)
		}
		return view
	}

	func updateUIView(_ uiView: UIView, context: Context) {
		DispatchQueue.main.async {
			attachScrollView(from: uiView)
		}
	}

	private func attachScrollView(from view: UIView) {
		var current: UIView? = view.superview
		while let candidate = current {
			if let scrollView = candidate as? UIScrollView {
				ref.scrollView = scrollView
				return
			}
			current = candidate.superview
		}
	}
}

private struct TapZoneGuideOverlay: View {
	let mode: ReaderMode
	let edgeWidth: CGFloat

	var body: some View {
		let clampedEdge = min(0.4, max(0.1, edgeWidth))
		GeometryReader { geo in
			let sideWidth = geo.size.width * clampedEdge
			let centerWidth = max(0, geo.size.width - sideWidth * 2)
			HStack(spacing: 0) {
				zoneBlock(
					width: sideWidth,
					icon: leftIcon,
					label: leftLabel,
					tint: .blue
				)
				zoneBlock(
					width: centerWidth,
					icon: "slider.horizontal.3",
					label: "Controls",
					tint: .gray
				)
				zoneBlock(
					width: sideWidth,
					icon: rightIcon,
					label: rightLabel,
					tint: .green
				)
			}
		}
		.ignoresSafeArea()
	}

	private var leftIcon: String {
		switch mode {
		case .webtoon: return "chevron.up"
		case .reversed: return "chevron.right"
		case .standard, .vertical: return "chevron.left"
		}
	}

	private var rightIcon: String {
		switch mode {
		case .webtoon: return "chevron.down"
		case .reversed: return "chevron.left"
		case .standard, .vertical: return "chevron.right"
		}
	}

	private var leftLabel: String {
		switch mode {
		case .webtoon: return "Scroll Up"
		case .reversed: return "Next"
		case .standard, .vertical: return "Prev"
		}
	}

	private var rightLabel: String {
		switch mode {
		case .webtoon: return "Scroll Down"
		case .reversed: return "Prev"
		case .standard, .vertical: return "Next"
		}
	}

	private func zoneBlock(width: CGFloat, icon: String, label: String, tint: Color) -> some View {
		ZStack {
			tint.opacity(0.12)
			Rectangle()
				.strokeBorder(tint.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [6, 4]))
			VStack(spacing: 6) {
				Image(systemName: icon)
					.font(.system(size: 18, weight: .semibold))
				Text(label)
					.font(AppTypography.micro)
			}
			.foregroundStyle(.white)
			.padding(.horizontal, 8)
			.padding(.vertical, 6)
			.background(Color.black.opacity(0.55))
			.clipShape(RoundedRectangle(cornerRadius: 6))
		}
		.frame(width: width)
	}
}

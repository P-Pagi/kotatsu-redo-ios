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
	@State private var restoredScrollToken: UUID?
	@State private var webtoonScrollViewRef = WebtoonScrollViewRef()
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
							VStack(spacing: 6) {
								if viewModel.settingsSnapshot.mode == .webtoon {
									HStack(spacing: AppSpacing.xs) {
										Button {
											isAutoScrolling.toggle()
											if isAutoScrolling {
												viewModel.isToolbarVisible = false
											}
										} label: {
											Image(systemName: isAutoScrolling ? "pause.circle.fill" : "play.circle.fill")
												.font(.system(size: 16))
												.foregroundStyle(isAutoScrolling ? AppTheme.accentInk : AppTheme.textPrimary)
										}
										.buttonStyle(.plain)

										Text("Speed")
											.font(AppTypography.micro)
											.foregroundStyle(AppTheme.textSecondary)

										Slider(value: $autoScrollSpeed, in: 0.5...4.0, step: 0.25)
											.frame(width: 110)
											.tint(AppTheme.textPrimary)

										Text(String(format: "%.1fx", autoScrollSpeed))
											.font(AppTypography.micro)
											.monospacedDigit()
											.foregroundStyle(AppTheme.textPrimary)
											.frame(width: 32, alignment: .trailing)
									}
									.padding(.horizontal, AppSpacing.sm)
									.padding(.vertical, 6)
									.background(AppTheme.backgroundPrimary.opacity(0.92))
									.clipShape(Capsule())
								}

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
							}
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
						webtoonScrollViewRef.scrollAutoStep(points: CGFloat(autoScrollSpeed * 1.8))
					}
					try? await Task.sleep(nanoseconds: 16_000_000)
				}
			}
			.overlay(alignment: .bottomTrailing) {
				if isAutoScrolling && !viewModel.isToolbarVisible {
					HStack(spacing: 10) {
						Button {
							autoScrollSpeed = max(0.5, autoScrollSpeed - 0.5)
						} label: {
							Image(systemName: "minus")
								.font(.system(size: 11, weight: .bold))
								.frame(width: 22, height: 22)
						}
						.buttonStyle(.plain)

						Text(String(format: "%.1fx", autoScrollSpeed))
							.font(AppTypography.micro)
							.monospacedDigit()

						Button {
							autoScrollSpeed = min(4.0, autoScrollSpeed + 0.5)
						} label: {
							Image(systemName: "plus")
								.font(.system(size: 11, weight: .bold))
								.frame(width: 22, height: 22)
						}
						.buttonStyle(.plain)

						Button {
							isAutoScrolling = false
						} label: {
							Image(systemName: "pause.fill")
								.font(.system(size: 12))
								.frame(width: 22, height: 22)
						}
						.buttonStyle(.plain)
					}
					.foregroundStyle(.white)
					.padding(.horizontal, 12)
					.padding(.vertical, 7)
					.background(Color.black.opacity(0.75))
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
					let sections = viewModel.webtoonChapters.isEmpty
						? (viewModel.currentChapter.map { [WebtoonChapterSection(chapter: $0, pages: viewModel.pages)] } ?? [])
						: viewModel.webtoonChapters

					ForEach(Array(sections.enumerated()), id: \.element.id) { sectionIdx, section in
						if sectionIdx > 0 {
							HStack(spacing: AppSpacing.xs) {
								Rectangle()
									.fill(AppTheme.separator)
									.frame(height: AppSpacing.hairline)
								Text(section.chapter.shortDisplayTitle)
									.font(AppTypography.caption)
									.foregroundStyle(AppTheme.textSecondary)
									.fixedSize()
								Rectangle()
									.fill(AppTheme.separator)
									.frame(height: AppSpacing.hairline)
							}
							.padding(.horizontal, AppSpacing.md)
							.padding(.vertical, AppSpacing.md)
						}

						ForEach(section.pages) { page in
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
								viewModel.onWebtoonPageAppeared(page)
							}
						}
					}

					if viewModel.hasMoreWebtoonChapters {
						if viewModel.autoNextChapter {
							HStack(spacing: AppSpacing.xs) {
								ProgressView()
								Text("Loading \(viewModel.nextWebtoonChapterLabel ?? "Next Chapter")...")
									.font(AppTypography.caption)
									.foregroundStyle(AppTheme.textSecondary)
							}
							.frame(maxWidth: .infinity)
							.padding(.vertical, AppSpacing.lg)
							.onAppear {
								Task { await viewModel.appendNextChapterIfNeeded() }
							}
						} else {
							VStack(spacing: AppSpacing.sm) {
								AppButton(
									"Continue to \(viewModel.nextWebtoonChapterLabel ?? "Next Chapter")",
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
				.background(
					WebtoonScrollViewBridge(
						ref: webtoonScrollViewRef,
						isEnabled: !viewModel.eraseMaskManager.isScribbleMode,
						onSingleTapAtNormalizedX: { normalizedX in
							let action = TapGridDispatcher.resolveWebtoonAction(
								normalizedPoint: CGPoint(x: normalizedX, y: 0.5),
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
						},
						onDoubleTap: {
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
					)
				)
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
			.onAppear {
				restoreWebtoonScrollIfNeeded(proxy: proxy)
			}
			.onChange(of: viewModel.webtoonScrollRestoreToken) { _, _ in
				restoreWebtoonScrollIfNeeded(proxy: proxy)
			}
			.onChange(of: viewModel.pageJumpRequest?.token) { _, _ in
				guard let req = viewModel.pageJumpRequest,
				      viewModel.pages.indices.contains(req.index) else { return }
				let targetId = viewModel.pages[req.index].id
				proxy.scrollTo(targetId, anchor: .top)
			}
		}
	}

	private func restoreWebtoonScrollIfNeeded(proxy: ScrollViewProxy) {
		let token = viewModel.webtoonScrollRestoreToken
		guard restoredScrollToken != token,
		      viewModel.pages.indices.contains(viewModel.currentPageIndex) else {
			return
		}
		restoredScrollToken = token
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
		guard let scrollView, !scrollView.isDragging, !scrollView.isTracking else { return }
		let minY = -scrollView.adjustedContentInset.top
		let maxY = max(minY, scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom)
		let nextY = min(max(scrollView.contentOffset.y + points, minY), maxY)
		scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: nextY), animated: false)
	}
}

private struct WebtoonScrollViewBridge: UIViewRepresentable {
	let ref: WebtoonScrollViewRef
	let isEnabled: Bool
	let onSingleTapAtNormalizedX: (CGFloat) -> Void
	let onDoubleTap: () -> Void

	func makeCoordinator() -> Coordinator {
		Coordinator(
			ref: ref,
			onSingleTapAtNormalizedX: onSingleTapAtNormalizedX,
			onDoubleTap: onDoubleTap
		)
	}

	func makeUIView(context: Context) -> ScrollViewFinderUIView {
		let view = ScrollViewFinderUIView(frame: .zero)
		view.isUserInteractionEnabled = false
		view.backgroundColor = .clear
		view.onAttach = { [weak coordinator = context.coordinator] scrollView in
			coordinator?.attach(to: scrollView)
		}
		return view
	}

	func updateUIView(_ uiView: ScrollViewFinderUIView, context: Context) {
		context.coordinator.isEnabled = isEnabled
		context.coordinator.onSingleTapAtNormalizedX = onSingleTapAtNormalizedX
		context.coordinator.onDoubleTap = onDoubleTap
		uiView.onAttach = { [weak coordinator = context.coordinator] scrollView in
			coordinator?.attach(to: scrollView)
		}
		uiView.tryAttach()
	}

	@MainActor
	final class Coordinator: NSObject, UIGestureRecognizerDelegate {
		let ref: WebtoonScrollViewRef
		var isEnabled: Bool = true
		var onSingleTapAtNormalizedX: (CGFloat) -> Void
		var onDoubleTap: () -> Void
		private weak var attachedScrollView: UIScrollView?
		private var singleTap: UITapGestureRecognizer?
		private var doubleTap: UITapGestureRecognizer?

		init(
			ref: WebtoonScrollViewRef,
			onSingleTapAtNormalizedX: @escaping (CGFloat) -> Void,
			onDoubleTap: @escaping () -> Void
		) {
			self.ref = ref
			self.onSingleTapAtNormalizedX = onSingleTapAtNormalizedX
			self.onDoubleTap = onDoubleTap
		}

		func attach(to scrollView: UIScrollView) {
			ref.scrollView = scrollView
			guard attachedScrollView !== scrollView else { return }
			attachedScrollView = scrollView

			let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap))
			doubleTap.numberOfTapsRequired = 2
			doubleTap.cancelsTouchesInView = false
			doubleTap.delegate = self

			let singleTap = UITapGestureRecognizer(target: self, action: #selector(handleSingleTap(_:)))
			singleTap.numberOfTapsRequired = 1
			singleTap.cancelsTouchesInView = false
			singleTap.delegate = self
			singleTap.require(toFail: doubleTap)

			scrollView.addGestureRecognizer(doubleTap)
			scrollView.addGestureRecognizer(singleTap)
			self.doubleTap = doubleTap
			self.singleTap = singleTap
		}

		@objc private func handleSingleTap(_ recognizer: UITapGestureRecognizer) {
			guard isEnabled, let scrollView = attachedScrollView else { return }
			let loc = recognizer.location(in: scrollView)
			let width = scrollView.bounds.width
			let normalizedX = width > 0 ? min(max(0, loc.x / width), 1) : 0.5
			onSingleTapAtNormalizedX(normalizedX)
		}

		@objc private func handleDoubleTap() {
			guard isEnabled else { return }
			onDoubleTap()
		}

		func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
			if !isEnabled { return false }
			// Avoid intercepting taps on UIControl buttons (e.g. Retry, Continue Chapter)
			var view = touch.view
			while let current = view {
				if current is UIControl { return false }
				view = current.superview
			}
			return true
		}

		func gestureRecognizer(
			_ gestureRecognizer: UIGestureRecognizer,
			shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
		) -> Bool {
			true
		}
	}
}

private final class ScrollViewFinderUIView: UIView {
	var onAttach: ((UIScrollView) -> Void)?

	override func didMoveToWindow() {
		super.didMoveToWindow()
		tryAttach()
	}

	func tryAttach() {
		var current: UIView? = superview
		while let candidate = current {
			if let scrollView = candidate as? UIScrollView {
				onAttach?(scrollView)
				return
			}
			current = candidate.superview
		}
	}
}

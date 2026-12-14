import SwiftUI
import UIKit
import KotatsuCore
import KotatsuReader

public struct ReaderPageCellView: View {
	private let page: ReaderPageItem
	private let zoomMode: ZoomModePreference
	private let maxZoomScale: CGFloat
	private let doubleTapZoomScale: CGFloat
	private let resetZoomOnPageChange: Bool
	private let isActivePage: Bool
	private let zoomCommand: ZoomCommand?
	private let filterConfig: ImageFilterConfiguration
	private let filterPipeline: ImageFilterPipeline?
	private let eraseState: PageEraseMaskState
	private let isScribbleMode: Bool
	private let scribbleBrushSize: Double
	private let scribbleColorMode: EraseMaskColorMode
	private let readerBackground: ReaderBackgroundPreference
	private let onCommitStroke: ((EraseStroke) -> Void)?
	private let fitWidthForWebtoon: Bool
	private let containerWidth: CGFloat
	private let onSingleTap: ((CGPoint, Bool) -> Void)?
	private let loadImage: (ReaderPageItem) async throws -> UIImage
	private let loadImageWithProgress: ((ReaderPageItem, @escaping @Sendable (Double) -> Void) async throws -> UIImage)?

	@State private var sourceImage: UIImage?
	@State private var displayedImage: UIImage?
	@State private var errorMessage: String?
	@State private var loadProgress: Double = 0
	@State private var retryTrigger = UUID()

	public init(
		page: ReaderPageItem,
		zoomMode: ZoomModePreference,
		maxZoomScale: CGFloat = 5.0,
		doubleTapZoomScale: CGFloat = 2.5,
		resetZoomOnPageChange: Bool = true,
		isActivePage: Bool = true,
		zoomCommand: ZoomCommand? = nil,
		filterConfig: ImageFilterConfiguration = .default,
		filterPipeline: ImageFilterPipeline? = nil,
		eraseState: PageEraseMaskState = .empty,
		isScribbleMode: Bool = false,
		scribbleBrushSize: Double = 0.035,
		scribbleColorMode: EraseMaskColorMode = .backgroundMatch,
		readerBackground: ReaderBackgroundPreference = .systemDefault,
		onCommitStroke: ((EraseStroke) -> Void)? = nil,
		fitWidthForWebtoon: Bool = false,
		containerWidth: CGFloat = 0,
		onSingleTap: ((CGPoint, Bool) -> Void)? = nil,
		loadImage: @escaping (ReaderPageItem) async throws -> UIImage,
		loadImageWithProgress: ((ReaderPageItem, @escaping @Sendable (Double) -> Void) async throws -> UIImage)? = nil
	) {
		self.page = page
		self.zoomMode = zoomMode
		self.maxZoomScale = maxZoomScale
		self.doubleTapZoomScale = doubleTapZoomScale
		self.resetZoomOnPageChange = resetZoomOnPageChange
		self.isActivePage = isActivePage
		self.zoomCommand = zoomCommand
		self.filterConfig = filterConfig
		self.filterPipeline = filterPipeline
		self.eraseState = eraseState
		self.isScribbleMode = isScribbleMode
		self.scribbleBrushSize = scribbleBrushSize
		self.scribbleColorMode = scribbleColorMode
		self.readerBackground = readerBackground
		self.onCommitStroke = onCommitStroke
		self.fitWidthForWebtoon = fitWidthForWebtoon
		self.containerWidth = containerWidth
		self.onSingleTap = onSingleTap
		self.loadImage = loadImage
		self.loadImageWithProgress = loadImageWithProgress
	}

	public var body: some View {
		ZStack {
			if let image = displayedImage ?? sourceImage {
				if fitWidthForWebtoon {
					let aspectHeight: CGFloat? = (image.size.width > 0 && containerWidth > 0)
						? containerWidth * (image.size.height / image.size.width)
						: nil
					Image(uiImage: image)
						.resizable()
						.aspectRatio(image.size, contentMode: .fit)
						.frame(
							width: containerWidth > 0 ? containerWidth : nil,
							height: aspectHeight
						)
						.frame(maxWidth: .infinity)
						.overlay {
							EraseMaskCanvasOverlay(
								maskState: eraseState,
								isScribbleMode: isScribbleMode,
								brushSize: scribbleBrushSize,
								colorMode: scribbleColorMode,
								backgroundColor: swiftUIBackgroundColor(for: readerBackground),
								onCommitStroke: { stroke in
									onCommitStroke?(stroke)
								}
							)
						}
				} else {
					ZoomableImageScrollView(
						image: image,
						zoomMode: zoomMode,
						maxZoomScale: maxZoomScale,
						doubleTapZoomScale: doubleTapZoomScale,
						resetZoomOnPageChange: resetZoomOnPageChange,
						isActivePage: isActivePage,
						zoomCommand: zoomCommand,
						eraseState: eraseState,
						isScribbleMode: isScribbleMode,
						scribbleBrushSize: scribbleBrushSize,
						scribbleColorMode: scribbleColorMode,
						readerBackground: readerBackground,
						onCommitStroke: onCommitStroke,
						onSingleTap: onSingleTap
					)
				}
			} else if let errorMessage {
				VStack(spacing: AppSpacing.xs) {
					Image(systemName: "exclamationmark.triangle")
						.font(.system(size: 24, weight: .light))
						.foregroundStyle(AppTheme.destructive)
					Text(errorMessage)
						.font(AppTypography.caption)
						.foregroundStyle(AppTheme.textSecondary)
						.multilineTextAlignment(.center)
						.padding(.horizontal, AppSpacing.md)
					AppButton("Retry", systemImage: "arrow.clockwise", variant: .secondary) {
						retryTrigger = UUID()
					}
				}
				.frame(minHeight: fitWidthForWebtoon ? 280 : nil)
				.frame(maxWidth: .infinity, maxHeight: fitWidthForWebtoon ? nil : .infinity)
			} else {
				PageLoadingProgressView(
					progress: loadProgress,
					pageNumber: page.index + 1
				)
				.frame(minHeight: fitWidthForWebtoon ? 320 : nil)
				.frame(maxWidth: .infinity, maxHeight: fitWidthForWebtoon ? nil : .infinity)
			}
		}
		.task(id: "\(page.id)-\(retryTrigger.uuidString)") {
			await fetch()
		}
		.task(id: filterConfig) {
			await applyFilter()
		}
	}

	@MainActor
	private func fetch() async {
		sourceImage = nil
		displayedImage = nil
		errorMessage = nil
		loadProgress = 0
		do {
			let loaded: UIImage
			if let loadImageWithProgress {
				loaded = try await loadImageWithProgress(page) { fraction in
					Task { @MainActor in
						loadProgress = max(loadProgress, min(1.0, fraction))
					}
				}
			} else {
				loaded = try await loadImage(page)
				loadProgress = 1.0
			}
			if !Task.isCancelled {
				loadProgress = 1.0
				sourceImage = loaded
				await applyFilter()
			}
		} catch is CancellationError {
			return
		} catch AppError.cancelled {
			return
		} catch {
			if !Task.isCancelled {
				errorMessage = error.localizedDescription
			}
		}
	}

	@MainActor
	private func applyFilter() async {
		guard let sourceImage else { return }
		if filterConfig.isIdentity || filterPipeline == nil {
			displayedImage = sourceImage
			return
		}
		guard let filterPipeline else {
			displayedImage = sourceImage
			return
		}
		do {
			let filtered = try await filterPipeline.apply(filterConfig, to: sourceImage, pageId: page.id)
			if !Task.isCancelled {
				displayedImage = filtered
			}
		} catch is CancellationError {
			return
		} catch {
			if !Task.isCancelled {
				displayedImage = sourceImage
			}
		}
	}
	private func swiftUIBackgroundColor(for pref: ReaderBackgroundPreference) -> Color {
		switch pref {
		case .systemDefault: return AppTheme.backgroundPrimary
		case .white: return .white
		case .black: return .black
		case .sepia: return Color(red: 0.96, green: 0.94, blue: 0.89)
		}
	}
}

public final class ZoomContainerScrollView: UIScrollView {
	let imageView = UIImageView()
	let eraseOverlay = EraseOverlayUIView()
	weak var doubleTapRecognizer: UITapGestureRecognizer?
	weak var singleTapRecognizer: UITapGestureRecognizer?
	weak var scribblePanRecognizer: UIPanGestureRecognizer?
	private var lastLaidOutBounds: CGRect = .zero
	private var lastImageSize: CGSize = .zero

	override init(frame: CGRect) {
		super.init(frame: frame)
		imageView.contentMode = .scaleAspectFit
		imageView.isUserInteractionEnabled = true
		eraseOverlay.frame = imageView.bounds
		eraseOverlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
		imageView.addSubview(eraseOverlay)
		addSubview(imageView)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	public override func layoutSubviews() {
		super.layoutSubviews()
		let imageSize = imageView.image?.size ?? .zero
		if bounds.size != lastLaidOutBounds.size || imageSize != lastImageSize {
			lastLaidOutBounds = bounds
			lastImageSize = imageSize
			recalculateImageFrameAndInsets()
		}
	}

	func recalculateImageFrameAndInsets() {
		guard bounds.width > 0, bounds.height > 0,
		      let imageSize = imageView.image?.size,
		      imageSize.width > 0, imageSize.height > 0 else {
			return
		}

		let currentScale = zoomScale
		let unscaledRect = ImageCoordinateSystem.aspectFitRect(imageSize: imageSize, in: bounds.size)
		imageView.transform = .identity
		imageView.frame = unscaledRect
		contentSize = unscaledRect.size
		zoomScale = currentScale

		let scaledSize = CGSize(
			width: unscaledRect.width * zoomScale,
			height: unscaledRect.height * zoomScale
		)
		contentInset = ImageCoordinateSystem.centeredContentInset(viewportSize: bounds.size, contentSize: scaledSize)
		isScrollEnabled = zoomScale > 1.01
	}

	public func currentViewportState() -> ZoomViewportState {
		ZoomViewportState(
			viewportSize: bounds.size,
			imageSize: imageView.image?.size ?? .zero,
			zoomScale: zoomScale,
			contentOffset: contentOffset,
			contentInset: contentInset
		)
	}
}

public struct ZoomableImageScrollView: UIViewRepresentable {
	private let image: UIImage
	private let zoomMode: ZoomModePreference
	private let maxZoomScale: CGFloat
	private let doubleTapZoomScale: CGFloat
	private let resetZoomOnPageChange: Bool
	private let isActivePage: Bool
	private let zoomCommand: ZoomCommand?
	private let eraseState: PageEraseMaskState
	private let isScribbleMode: Bool
	private let scribbleBrushSize: Double
	private let scribbleColorMode: EraseMaskColorMode
	private let readerBackground: ReaderBackgroundPreference
	private let onCommitStroke: ((EraseStroke) -> Void)?
	private let onSingleTap: ((CGPoint, Bool) -> Void)?

	public init(
		image: UIImage,
		zoomMode: ZoomModePreference,
		maxZoomScale: CGFloat = 5.0,
		doubleTapZoomScale: CGFloat = 2.5,
		resetZoomOnPageChange: Bool = true,
		isActivePage: Bool = true,
		zoomCommand: ZoomCommand? = nil,
		eraseState: PageEraseMaskState = .empty,
		isScribbleMode: Bool = false,
		scribbleBrushSize: Double = 0.035,
		scribbleColorMode: EraseMaskColorMode = .backgroundMatch,
		readerBackground: ReaderBackgroundPreference = .systemDefault,
		onCommitStroke: ((EraseStroke) -> Void)? = nil,
		onSingleTap: ((CGPoint, Bool) -> Void)? = nil
	) {
		self.image = image
		self.zoomMode = zoomMode
		self.maxZoomScale = max(1.5, maxZoomScale)
		self.doubleTapZoomScale = min(max(1.5, doubleTapZoomScale), max(1.5, maxZoomScale))
		self.resetZoomOnPageChange = resetZoomOnPageChange
		self.isActivePage = isActivePage
		self.zoomCommand = zoomCommand
		self.eraseState = eraseState
		self.isScribbleMode = isScribbleMode
		self.scribbleBrushSize = scribbleBrushSize
		self.scribbleColorMode = scribbleColorMode
		self.readerBackground = readerBackground
		self.onCommitStroke = onCommitStroke
		self.onSingleTap = onSingleTap
	}

	public func makeCoordinator() -> Coordinator {
		Coordinator(
			doubleTapZoomScale: doubleTapZoomScale,
			scribbleBrushSize: scribbleBrushSize,
			scribbleColorMode: scribbleColorMode,
			onCommitStroke: onCommitStroke,
			onSingleTap: onSingleTap
		)
	}

	public func makeUIView(context: Context) -> ZoomContainerScrollView {
		makeConfiguredScrollView(coordinator: context.coordinator)
	}

	public func makeConfiguredScrollView(coordinator: Coordinator) -> ZoomContainerScrollView {
		let scrollView = ZoomContainerScrollView()
		scrollView.delegate = coordinator
		scrollView.minimumZoomScale = 1.0
		scrollView.maximumZoomScale = maxZoomScale
		scrollView.showsHorizontalScrollIndicator = false
		scrollView.showsVerticalScrollIndicator = false
		scrollView.bouncesZoom = true
		scrollView.decelerationRate = .fast
		scrollView.backgroundColor = .clear
		scrollView.isScrollEnabled = false
		scrollView.imageView.image = image
		scrollView.imageView.contentMode = contentMode(for: zoomMode)

		let doubleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
		doubleTap.numberOfTapsRequired = 2
		scrollView.addGestureRecognizer(doubleTap)

		let singleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
		singleTap.numberOfTapsRequired = 1
		singleTap.require(toFail: doubleTap)
		singleTap.require(toFail: scrollView.panGestureRecognizer)
		if let pinch = scrollView.pinchGestureRecognizer {
			singleTap.require(toFail: pinch)
		}
		scrollView.addGestureRecognizer(singleTap)

		let scribblePan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleScribblePan(_:)))
		scribblePan.maximumNumberOfTouches = 1
		scribblePan.cancelsTouchesInView = true
		scribblePan.delegate = coordinator
		scribblePan.isEnabled = isScribbleMode
		scrollView.addGestureRecognizer(scribblePan)

		scrollView.doubleTapRecognizer = doubleTap
		scrollView.singleTapRecognizer = singleTap
		scrollView.scribblePanRecognizer = scribblePan

		coordinator.scrollView = scrollView
		return scrollView
	}

	public func updateUIView(_ uiView: ZoomContainerScrollView, context: Context) {
		context.coordinator.doubleTapZoomScale = doubleTapZoomScale
		context.coordinator.scribbleBrushSize = scribbleBrushSize
		context.coordinator.scribbleColorMode = scribbleColorMode
		context.coordinator.onCommitStroke = onCommitStroke
		context.coordinator.onSingleTap = onSingleTap
		uiView.maximumZoomScale = maxZoomScale

		uiView.eraseOverlay.readerBackgroundColor = uiBackgroundColor(for: readerBackground)
		uiView.eraseOverlay.updateMaskState(eraseState)

		context.coordinator.setScribbleMode(isScribbleMode, on: uiView)

		if uiView.imageView.image !== image {
			let previousSize = uiView.imageView.image?.size
			uiView.imageView.image = image
			if previousSize != image.size {
				uiView.recalculateImageFrameAndInsets()
			}
		}
		uiView.imageView.contentMode = contentMode(for: zoomMode)

		if resetZoomOnPageChange && !isActivePage && uiView.zoomScale > 1.01 {
			uiView.setZoomScale(1.0, animated: false)
			uiView.recalculateImageFrameAndInsets()
		}

		if isActivePage, let zoomCommand, context.coordinator.lastHandledCommandId != zoomCommand.id {
			context.coordinator.lastHandledCommandId = zoomCommand.id
			context.coordinator.applyZoomCommand(zoomCommand.kind)
		}
	}

	public static func dismantleUIView(_ uiView: ZoomContainerScrollView, coordinator: Coordinator) {
		coordinator.restoreAncestorScrollViews()
	}

	private func contentMode(for mode: ZoomModePreference) -> UIView.ContentMode {
		switch mode {
		case .fitCenter, .fitWidth, .fitHeight:
			return .scaleAspectFit
		case .fitScreen:
			return .scaleAspectFill
		}
	}

	private func uiBackgroundColor(for pref: ReaderBackgroundPreference) -> UIColor {
		switch pref {
		case .systemDefault: return .systemBackground
		case .white: return .white
		case .black: return .black
		case .sepia: return UIColor(red: 0.96, green: 0.94, blue: 0.89, alpha: 1.0)
		}
	}

	private final class WeakScrollViewRef {
		weak var value: UIScrollView?
		init(_ value: UIScrollView) { self.value = value }
	}

	public final class Coordinator: NSObject, UIScrollViewDelegate, UIGestureRecognizerDelegate {
		weak var scrollView: ZoomContainerScrollView?
		var doubleTapZoomScale: CGFloat
		var scribbleBrushSize: Double
		var scribbleColorMode: EraseMaskColorMode
		var isScribbleMode: Bool = false
		var onCommitStroke: ((EraseStroke) -> Void)?
		var onSingleTap: ((CGPoint, Bool) -> Void)?
		var lastHandledCommandId: UUID?
		private var activeStrokePoints: [NormalizedPoint] = []
		private var disabledAncestorScrollViews: [WeakScrollViewRef] = []

		init(
			doubleTapZoomScale: CGFloat,
			scribbleBrushSize: Double,
			scribbleColorMode: EraseMaskColorMode,
			onCommitStroke: ((EraseStroke) -> Void)?,
			onSingleTap: ((CGPoint, Bool) -> Void)?
		) {
			self.doubleTapZoomScale = doubleTapZoomScale
			self.scribbleBrushSize = scribbleBrushSize
			self.scribbleColorMode = scribbleColorMode
			self.onCommitStroke = onCommitStroke
			self.onSingleTap = onSingleTap
		}

		func setScribbleMode(_ enabled: Bool, on container: ZoomContainerScrollView) {
			isScribbleMode = enabled
			container.scribblePanRecognizer?.isEnabled = enabled
			container.doubleTapRecognizer?.isEnabled = !enabled
			container.singleTapRecognizer?.isEnabled = !enabled
			container.pinchGestureRecognizer?.isEnabled = !enabled

			if enabled {
				container.isScrollEnabled = false
				var ancestor = container.superview
				while let current = ancestor {
					if let parentScroll = current as? UIScrollView, parentScroll !== container, parentScroll.isScrollEnabled {
						parentScroll.isScrollEnabled = false
						if !disabledAncestorScrollViews.contains(where: { $0.value === parentScroll }) {
							disabledAncestorScrollViews.append(WeakScrollViewRef(parentScroll))
						}
					}
					ancestor = current.superview
				}
			} else {
				container.isScrollEnabled = container.zoomScale > 1.01
				restoreAncestorScrollViews()
			}
		}

		func restoreAncestorScrollViews() {
			for ref in disabledAncestorScrollViews {
				ref.value?.isScrollEnabled = true
			}
			disabledAncestorScrollViews.removeAll()
		}

		public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
			if gestureRecognizer === scrollView?.scribblePanRecognizer {
				return isScribbleMode
			}
			return !isScribbleMode
		}

		public func gestureRecognizer(
			_ gestureRecognizer: UIGestureRecognizer,
			shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
		) -> Bool {
			if isScribbleMode {
				return false
			}
			return false
		}

		public func viewForZooming(in scrollView: UIScrollView) -> UIView? {
			(scrollView as? ZoomContainerScrollView)?.imageView
		}

		public func scrollViewDidZoom(_ scrollView: UIScrollView) {
			guard let container = scrollView as? ZoomContainerScrollView else { return }
			let scaledSize = CGSize(
				width: container.imageView.frame.width,
				height: container.imageView.frame.height
			)
			container.contentInset = ImageCoordinateSystem.centeredContentInset(
				viewportSize: container.bounds.size,
				contentSize: scaledSize
			)
			container.isScrollEnabled = container.zoomScale > 1.01
		}

		@objc func handleScribblePan(_ gesture: UIPanGestureRecognizer) {
			guard let container = scrollView else { return }
			let point = gesture.location(in: container.imageView)
			let rect = container.imageView.bounds
			switch gesture.state {
			case .began:
				activeStrokePoints.removeAll()
				if let normalized = ImageCoordinateSystem.imageSpaceToNormalized(point, unscaledImageRect: rect, clamp: true) {
					activeStrokePoints.append(NormalizedPoint(normalized))
					container.eraseOverlay.setLiveStroke(
						points: activeStrokePoints,
						brushWidth: scribbleBrushSize,
						colorMode: scribbleColorMode
					)
				}
			case .changed:
				if let normalized = ImageCoordinateSystem.imageSpaceToNormalized(point, unscaledImageRect: rect, clamp: true) {
					activeStrokePoints.append(NormalizedPoint(normalized))
					container.eraseOverlay.setLiveStroke(
						points: activeStrokePoints,
						brushWidth: scribbleBrushSize,
						colorMode: scribbleColorMode
					)
				}
			case .ended, .cancelled:
				container.eraseOverlay.setLiveStroke(points: [], brushWidth: scribbleBrushSize, colorMode: scribbleColorMode)
				guard !activeStrokePoints.isEmpty else { return }
				let stroke = EraseStroke(
					points: activeStrokePoints,
					normalizedBrushWidth: scribbleBrushSize,
					colorMode: scribbleColorMode
				)
				activeStrokePoints.removeAll()
				onCommitStroke?(stroke)
			default:
				break
			}
		}

		@objc func handleSingleTap(_ gesture: UITapGestureRecognizer) {
			guard let container = scrollView, container.bounds.width > 0, container.bounds.height > 0 else { return }
			let location = gesture.location(in: container)
			let normalized = CGPoint(
				x: min(1.0, max(0.0, location.x / container.bounds.width)),
				y: min(1.0, max(0.0, location.y / container.bounds.height))
			)
			let isZoomed = container.zoomScale > 1.01
			onSingleTap?(normalized, isZoomed)
		}

		@objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
			guard let container = scrollView else { return }
			if container.zoomScale > 1.01 {
				container.setZoomScale(1.0, animated: true)
			} else {
				let point = gesture.location(in: container.imageView)
				let rect = ImageCoordinateSystem.doubleTapTargetRect(
					at: point,
					viewportSize: container.bounds.size,
					targetScale: doubleTapZoomScale
				)
				container.zoom(to: rect, animated: true)
			}
		}

		func applyZoomCommand(_ kind: ZoomCommand.Kind) {
			guard let container = scrollView else { return }
			switch kind {
			case .zoomIn:
				let next = min(container.maximumZoomScale, container.zoomScale + 0.75)
				container.setZoomScale(next, animated: true)
			case .zoomOut:
				let next = max(container.minimumZoomScale, container.zoomScale - 0.75)
				container.setZoomScale(next, animated: true)
			case .reset:
				container.setZoomScale(1.0, animated: true)
			}
		}
	}
}

private struct PageLoadingProgressView: View {
	let progress: Double
	let pageNumber: Int

	@State private var isSpinning = false

	var body: some View {
		let clamped = min(max(0, progress), 1)
		let percent = Int((clamped * 100).rounded())
		VStack(spacing: AppSpacing.xs) {
			ZStack {
				Circle()
					.stroke(AppTheme.separator, lineWidth: 3.5)
					.frame(width: 52, height: 52)

				if clamped > 0.01 {
					Circle()
						.trim(from: 0, to: CGFloat(clamped))
						.stroke(
							AppTheme.accentInk,
							style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
						)
						.frame(width: 52, height: 52)
						.rotationEffect(.degrees(-90))
						.animation(.easeOut(duration: 0.15), value: clamped)
				} else {
					Circle()
						.trim(from: 0.1, to: 0.75)
						.stroke(
							AppTheme.accentInk,
							style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
						)
						.frame(width: 52, height: 52)
						.rotationEffect(.degrees(isSpinning ? 360 : 0))
						.animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: isSpinning)
						.onAppear { isSpinning = true }
				}

				Text("\(percent)%")
					.font(AppTypography.micro)
					.monospacedDigit()
					.foregroundStyle(AppTheme.textPrimary)
			}

			Text("Page \(pageNumber)")
				.font(AppTypography.micro)
				.foregroundStyle(AppTheme.textTertiary)
		}
	}
}

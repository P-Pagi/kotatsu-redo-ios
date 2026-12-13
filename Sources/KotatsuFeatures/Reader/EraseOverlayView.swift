import SwiftUI
import UIKit
import KotatsuCore
import KotatsuReader

public final class EraseOverlayUIView: UIView {
	private var maskState: PageEraseMaskState = .empty
	private var strokeLayers: [CAShapeLayer] = []
	private let liveStrokeLayer = CAShapeLayer()
	private let hiddenCoverView = UIView()
	private let hiddenLabel = UILabel()
	private var lastBoundsSize: CGSize = .zero
	public var readerBackgroundColor: UIColor = .systemBackground {
		didSet {
			if oldValue != readerBackgroundColor {
				rebuildMaskLayers()
			}
		}
	}

	override init(frame: CGRect) {
		super.init(frame: frame)
		isUserInteractionEnabled = false
		backgroundColor = .clear
		clipsToBounds = true

		liveStrokeLayer.fillColor = UIColor.clear.cgColor
		liveStrokeLayer.lineCap = .round
		liveStrokeLayer.lineJoin = .round
		layer.addSublayer(liveStrokeLayer)

		hiddenCoverView.isHidden = true
		hiddenLabel.text = "Page Hidden"
		hiddenLabel.font = .systemFont(ofSize: 13, weight: .medium)
		hiddenLabel.textColor = .secondaryLabel
		hiddenLabel.translatesAutoresizingMaskIntoConstraints = false
		hiddenCoverView.addSubview(hiddenLabel)
		NSLayoutConstraint.activate([
			hiddenLabel.centerXAnchor.constraint(equalTo: hiddenCoverView.centerXAnchor),
			hiddenLabel.centerYAnchor.constraint(equalTo: hiddenCoverView.centerYAnchor),
		])
		addSubview(hiddenCoverView)
	}

	@available(*, unavailable)
	required init?(coder: NSCoder) {
		fatalError("init(coder:) has not been implemented")
	}

	public override func didMoveToWindow() {
		super.didMoveToWindow()
		if window == nil {
			liveStrokeLayer.path = nil
		}
	}

	public override func layoutSubviews() {
		super.layoutSubviews()
		hiddenCoverView.frame = bounds
		if bounds.size != lastBoundsSize {
			lastBoundsSize = bounds.size
			rebuildMaskLayers()
		}
	}

	public func updateMaskState(_ state: PageEraseMaskState) {
		guard state != maskState else { return }
		maskState = state
		rebuildMaskLayers()
	}

	public func setLiveStroke(points: [NormalizedPoint], brushWidth: Double, colorMode: EraseMaskColorMode) {
		guard !points.isEmpty, bounds.width > 0, bounds.height > 0 else {
			liveStrokeLayer.path = nil
			return
		}
		liveStrokeLayer.strokeColor = uiColor(for: colorMode).cgColor
		liveStrokeLayer.lineWidth = CGFloat(brushWidth) * bounds.width
		liveStrokeLayer.path = makePath(for: points, in: bounds).cgPath
	}

	private func rebuildMaskLayers() {
		for layer in strokeLayers {
			layer.path = nil
			layer.removeFromSuperlayer()
		}
		strokeLayers.removeAll()

		guard maskState.isMaskVisible else {
			hiddenCoverView.isHidden = true
			return
		}

		hiddenCoverView.isHidden = !maskState.isPageHidden
		hiddenCoverView.backgroundColor = readerBackgroundColor

		guard bounds.width > 0, bounds.height > 0 else { return }

		for stroke in maskState.strokes where stroke.isVisible && !stroke.points.isEmpty {
			let shape = CAShapeLayer()
			shape.fillColor = UIColor.clear.cgColor
			shape.strokeColor = uiColor(for: stroke.colorMode).cgColor
			shape.lineCap = .round
			shape.lineJoin = .round
			shape.lineWidth = CGFloat(stroke.normalizedBrushWidth) * bounds.width
			shape.path = makePath(for: stroke.points, in: bounds).cgPath
			layer.insertSublayer(shape, below: liveStrokeLayer)
			strokeLayers.append(shape)
		}
	}

	private func makePath(for points: [NormalizedPoint], in rect: CGRect) -> UIBezierPath {
		let path = UIBezierPath()
		guard let first = points.first else { return path }
		let start = ImageCoordinateSystem.normalizedToImageSpace(first.cgPoint, unscaledImageRect: rect)
		path.move(to: start)
		if points.count == 1 {
			path.addLine(to: CGPoint(x: start.x + 0.5, y: start.y + 0.5))
		} else {
			for pt in points.dropFirst() {
				let mapped = ImageCoordinateSystem.normalizedToImageSpace(pt.cgPoint, unscaledImageRect: rect)
				path.addLine(to: mapped)
			}
		}
		return path
	}

	private func uiColor(for mode: EraseMaskColorMode) -> UIColor {
		switch mode {
		case .backgroundMatch: return readerBackgroundColor
		case .black: return .black
		case .white: return .white
		}
	}
}

public struct EraseMaskCanvasOverlay: View {
	let maskState: PageEraseMaskState
	let isScribbleMode: Bool
	let brushSize: Double
	let colorMode: EraseMaskColorMode
	let backgroundColor: Color
	let onCommitStroke: (EraseStroke) -> Void

	@State private var activePoints: [NormalizedPoint] = []

	public init(
		maskState: PageEraseMaskState,
		isScribbleMode: Bool,
		brushSize: Double,
		colorMode: EraseMaskColorMode,
		backgroundColor: Color,
		onCommitStroke: @escaping (EraseStroke) -> Void
	) {
		self.maskState = maskState
		self.isScribbleMode = isScribbleMode
		self.brushSize = brushSize
		self.colorMode = colorMode
		self.backgroundColor = backgroundColor
		self.onCommitStroke = onCommitStroke
	}

	public var body: some View {
		GeometryReader { geometry in
			ZStack {
				if maskState.isMaskVisible {
					if maskState.isPageHidden {
						ZStack {
							backgroundColor
							Text("Page Hidden")
								.font(AppTypography.caption)
								.foregroundStyle(AppTheme.textSecondary)
						}
					}

					Canvas { context, size in
						let rect = CGRect(origin: .zero, size: size)
						for stroke in maskState.strokes where stroke.isVisible && !stroke.points.isEmpty {
							drawStroke(stroke.points, width: stroke.normalizedBrushWidth * size.width, color: swiftUIColor(for: stroke.colorMode), in: rect, context: &context)
						}
						if !activePoints.isEmpty {
							drawStroke(activePoints, width: brushSize * size.width, color: swiftUIColor(for: colorMode), in: rect, context: &context)
						}
					}
					.allowsHitTesting(false)
				}
			}
			.contentShape(Rectangle())
			.gesture(
				DragGesture(minimumDistance: 0)
					.onChanged { value in
						guard isScribbleMode else { return }
						let rect = CGRect(origin: .zero, size: geometry.size)
						if let normalized = ImageCoordinateSystem.imageSpaceToNormalized(
							value.location,
							unscaledImageRect: rect,
							clamp: true
						) {
							activePoints.append(NormalizedPoint(normalized))
						}
					}
					.onEnded { _ in
						guard isScribbleMode, !activePoints.isEmpty else {
							activePoints.removeAll()
							return
						}
						let stroke = EraseStroke(
							points: activePoints,
							normalizedBrushWidth: brushSize,
							colorMode: colorMode
						)
						activePoints.removeAll()
						onCommitStroke(stroke)
					},
				including: isScribbleMode ? .all : .none
			)
		}
	}

	private func drawStroke(
		_ points: [NormalizedPoint],
		width: CGFloat,
		color: Color,
		in rect: CGRect,
		context: inout GraphicsContext
	) {
		var path = Path()
		guard let first = points.first else { return }
		let start = ImageCoordinateSystem.normalizedToImageSpace(first.cgPoint, unscaledImageRect: rect)
		path.move(to: start)
		if points.count == 1 {
			path.addLine(to: CGPoint(x: start.x + 0.5, y: start.y + 0.5))
		} else {
			for pt in points.dropFirst() {
				path.addLine(to: ImageCoordinateSystem.normalizedToImageSpace(pt.cgPoint, unscaledImageRect: rect))
			}
		}
		context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
	}

	private func swiftUIColor(for mode: EraseMaskColorMode) -> Color {
		switch mode {
		case .backgroundMatch: return backgroundColor
		case .black: return .black
		case .white: return .white
		}
	}
}

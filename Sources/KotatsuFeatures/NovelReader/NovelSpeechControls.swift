import SwiftUI
import KotatsuCore
import KotatsuReader

public struct NovelSpeechMiniPlayer: View {
	@Bindable private var engine: NovelSpeechEngine
	private let onPreviousChapter: () -> Void
	private let onNextChapter: () -> Void
	private let onOpenSettings: () -> Void
	private let onDismiss: () -> Void

	public init(
		engine: NovelSpeechEngine,
		onPreviousChapter: @escaping () -> Void,
		onNextChapter: @escaping () -> Void,
		onOpenSettings: @escaping () -> Void,
		onDismiss: @escaping () -> Void
	) {
		self.engine = engine
		self.onPreviousChapter = onPreviousChapter
		self.onNextChapter = onNextChapter
		self.onOpenSettings = onOpenSettings
		self.onDismiss = onDismiss
	}

	public var body: some View {
		VStack(spacing: AppSpacing.xs) {
			Rectangle()
				.fill(AppTheme.separator)
				.frame(height: AppSpacing.hairline)

			if case .error(let msg) = engine.state {
				Text(msg)
					.font(AppTypography.caption)
					.foregroundStyle(AppTheme.destructive)
			}

			HStack(spacing: AppSpacing.sm) {
				Button(action: onPreviousChapter) {
					Image(systemName: "backward.end")
						.frame(width: 28, height: 28)
				}
				.buttonStyle(.plain)

				Button {
					engine.previousSentence()
				} label: {
					Image(systemName: "gobackward")
						.frame(width: 28, height: 28)
				}
				.buttonStyle(.plain)

				Button {
					if engine.state == .playing {
						engine.pause()
					} else if engine.state == .paused {
						engine.resume()
					} else {
						engine.play()
					}
				} label: {
					Image(systemName: engine.state == .playing ? "pause.fill" : "play.fill")
						.font(.system(size: 18, weight: .semibold))
						.frame(width: 36, height: 32)
				}
				.buttonStyle(.plain)

				Button {
					engine.nextSentence()
				} label: {
					Image(systemName: "goforward")
						.frame(width: 28, height: 28)
				}
				.buttonStyle(.plain)

				Button(action: onNextChapter) {
					Image(systemName: "forward.end")
						.frame(width: 28, height: 28)
				}
				.buttonStyle(.plain)

				Spacer()

				Text("\(engine.segments.isEmpty ? 0 : engine.currentSegmentIndex + 1)/\(engine.segments.count)")
					.font(AppTypography.micro)
					.monospacedDigit()
					.foregroundStyle(AppTheme.textSecondary)

				Button(action: onOpenSettings) {
					Text(String(format: "%.1fx", engine.preferences.speakingRate * 2.0))
						.font(AppTypography.micro)
						.foregroundStyle(AppTheme.textPrimary)
						.padding(.horizontal, 6)
						.padding(.vertical, 3)
						.overlay(RoundedRectangle(cornerRadius: 4).stroke(AppTheme.separator, lineWidth: 1))
				}
				.buttonStyle(.plain)

				Button {
					engine.stop()
					onDismiss()
				} label: {
					Image(systemName: "xmark")
						.font(.system(size: 13, weight: .medium))
						.frame(width: 28, height: 28)
				}
				.buttonStyle(.plain)
			}
			.foregroundStyle(AppTheme.textPrimary)
			.padding(.horizontal, AppSpacing.md)
			.padding(.bottom, AppSpacing.xs)
		}
		.background(AppTheme.backgroundPrimary.opacity(0.96))
	}
}

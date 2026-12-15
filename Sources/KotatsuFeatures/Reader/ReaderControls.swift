import SwiftUI
import KotatsuCore
import KotatsuReader

public struct ReaderToolbar: View {
	private let title: String
	private let chapterTitle: String
	private let onClose: () -> Void
	private let onShowChapters: () -> Void
	private let onShowSettings: () -> Void
	private let onZoomIn: (() -> Void)?
	private let onZoomOut: (() -> Void)?
	private let onResetZoom: (() -> Void)?
	private let isScribbleMode: Bool
	private let onToggleScribble: (() -> Void)?
	private let isAutoScrolling: Bool
	private let onToggleAutoScroll: (() -> Void)?

	public init(
		title: String,
		chapterTitle: String,
		onClose: @escaping () -> Void,
		onShowChapters: @escaping () -> Void,
		onShowSettings: @escaping () -> Void,
		onZoomIn: (() -> Void)? = nil,
		onZoomOut: (() -> Void)? = nil,
		onResetZoom: (() -> Void)? = nil,
		isScribbleMode: Bool = false,
		onToggleScribble: (() -> Void)? = nil,
		isAutoScrolling: Bool = false,
		onToggleAutoScroll: (() -> Void)? = nil
	) {
		self.title = title
		self.chapterTitle = chapterTitle
		self.onClose = onClose
		self.onShowChapters = onShowChapters
		self.onShowSettings = onShowSettings
		self.onZoomIn = onZoomIn
		self.onZoomOut = onZoomOut
		self.onResetZoom = onResetZoom
		self.isScribbleMode = isScribbleMode
		self.onToggleScribble = onToggleScribble
		self.isAutoScrolling = isAutoScrolling
		self.onToggleAutoScroll = onToggleAutoScroll
	}

	public var body: some View {
		VStack(spacing: 0) {
			HStack(spacing: AppSpacing.sm) {
				Button(action: onClose) {
					Image(systemName: "xmark")
						.font(.system(size: 16, weight: .medium))
						.foregroundStyle(AppTheme.textPrimary)
						.frame(width: 36, height: 36)
				}
				.buttonStyle(.plain)
				.accessibilityIdentifier("reader.closeButton")

				VStack(alignment: .leading, spacing: 2) {
					Text(title)
						.font(AppTypography.bodyMedium)
						.foregroundStyle(AppTheme.textPrimary)
						.lineLimit(1)
					Text(chapterTitle)
						.font(AppTypography.caption)
						.foregroundStyle(AppTheme.textSecondary)
						.lineLimit(1)
				}

				Spacer()

				if let onZoomOut, let onResetZoom, let onZoomIn {
					Button(action: onZoomOut) {
						Image(systemName: "minus.magnifyingglass")
							.font(.system(size: 15, weight: .medium))
							.foregroundStyle(AppTheme.textPrimary)
							.frame(width: 32, height: 32)
					}
					.buttonStyle(.plain)

					Button(action: onResetZoom) {
						Text("1:1")
							.font(AppTypography.micro)
							.foregroundStyle(AppTheme.textPrimary)
							.frame(width: 28, height: 32)
					}
					.buttonStyle(.plain)

					Button(action: onZoomIn) {
						Image(systemName: "plus.magnifyingglass")
							.font(.system(size: 15, weight: .medium))
							.foregroundStyle(AppTheme.textPrimary)
							.frame(width: 32, height: 32)
					}
					.buttonStyle(.plain)
				}

				if let onToggleAutoScroll {
					Button(action: onToggleAutoScroll) {
						Image(systemName: isAutoScrolling ? "pause.circle.fill" : "play.circle")
							.font(.system(size: 16, weight: .medium))
							.foregroundStyle(isAutoScrolling ? AppTheme.accentInk : AppTheme.textPrimary)
							.frame(width: 34, height: 34)
					}
					.buttonStyle(.plain)
				}

				if let onToggleScribble {
					Button(action: onToggleScribble) {
						Image(systemName: isScribbleMode ? "eraser.fill" : "eraser")
							.font(.system(size: 16, weight: .medium))
							.foregroundStyle(isScribbleMode ? AppTheme.accentInk : AppTheme.textPrimary)
							.frame(width: 34, height: 34)
					}
					.buttonStyle(.plain)
				}

				Button(action: onShowChapters) {
					Image(systemName: "list.bullet")
						.font(.system(size: 16, weight: .medium))
						.foregroundStyle(AppTheme.textPrimary)
						.frame(width: 36, height: 36)
				}
				.buttonStyle(.plain)

				Button(action: onShowSettings) {
					Image(systemName: "slider.horizontal.3")
						.font(.system(size: 16, weight: .medium))
						.foregroundStyle(AppTheme.textPrimary)
						.frame(width: 36, height: 36)
				}
				.buttonStyle(.plain)
			}
			.padding(.horizontal, AppSpacing.sm)
			.padding(.vertical, AppSpacing.xs)
			.background(AppTheme.backgroundPrimary.opacity(0.95))

			Rectangle()
				.fill(AppTheme.separator)
				.frame(height: AppSpacing.hairline)
		}
	}
}

public struct ReaderProgressSlider: View {
	private let currentPage: Int
	private let totalPages: Int
	private let hasPreviousChapter: Bool
	private let hasNextChapter: Bool
	private let onPreviousChapter: () -> Void
	private let onNextChapter: () -> Void
	private let onSelectPage: (Int) -> Void

	@State private var sliderValue: Double = 0
	@State private var isDragging = false
	@State private var lastDispatchedPage: Int = -1

	public init(
		currentPage: Int,
		totalPages: Int,
		hasPreviousChapter: Bool,
		hasNextChapter: Bool,
		onPreviousChapter: @escaping () -> Void,
		onNextChapter: @escaping () -> Void,
		onSelectPage: @escaping (Int) -> Void
	) {
		self.currentPage = currentPage
		self.totalPages = totalPages
		self.hasPreviousChapter = hasPreviousChapter
		self.hasNextChapter = hasNextChapter
		self.onPreviousChapter = onPreviousChapter
		self.onNextChapter = onNextChapter
		self.onSelectPage = onSelectPage
	}

	public var body: some View {
		VStack(spacing: 0) {
			Rectangle()
				.fill(AppTheme.separator)
				.frame(height: AppSpacing.hairline)

			HStack(spacing: AppSpacing.sm) {
				Button(action: onPreviousChapter) {
					Image(systemName: "chevron.left")
						.font(.system(size: 15, weight: .medium))
						.foregroundStyle(hasPreviousChapter ? AppTheme.textPrimary : AppTheme.textTertiary)
						.frame(width: 32, height: 32)
				}
				.disabled(!hasPreviousChapter)
				.buttonStyle(.plain)

				if totalPages > 1 {
					Slider(
						value: Binding(
							get: { isDragging ? sliderValue : Double(currentPage) },
							set: { newValue in
								sliderValue = newValue
								let target = Int(newValue.rounded())
								if isDragging, target != lastDispatchedPage {
									lastDispatchedPage = target
									onSelectPage(target)
								}
							}
						),
						in: 0...Double(max(1, totalPages - 1)),
						onEditingChanged: { editing in
							if editing {
								sliderValue = Double(currentPage)
								lastDispatchedPage = currentPage
							}
							isDragging = editing
							if !editing {
								let target = Int(sliderValue.rounded())
								lastDispatchedPage = target
								onSelectPage(target)
							}
						}
					)
					.tint(AppTheme.textPrimary)
				} else {
					Spacer()
				}

				let displayedPage = isDragging ? Int(sliderValue.rounded()) : currentPage
				Text("\(min(displayedPage + 1, max(1, totalPages))) / \(max(1, totalPages))")
					.font(AppTypography.caption)
					.foregroundStyle(AppTheme.textSecondary)
					.monospacedDigit()
					.accessibilityIdentifier("reader.pageCounter")

				Button(action: onNextChapter) {
					Image(systemName: "chevron.right")
						.font(.system(size: 15, weight: .medium))
						.foregroundStyle(hasNextChapter ? AppTheme.textPrimary : AppTheme.textTertiary)
						.frame(width: 32, height: 32)
				}
				.disabled(!hasNextChapter)
				.buttonStyle(.plain)
				.accessibilityIdentifier("reader.nextChapterButton")
			}
			.padding(.horizontal, AppSpacing.md)
			.padding(.vertical, AppSpacing.sm)
			.background(AppTheme.backgroundPrimary.opacity(0.95))
		}
	}
}

public struct ReaderChapterSelector: View {
	@Environment(\.dismiss) private var dismiss
	private let chapters: [MangaChapter]
	private let currentChapterId: Int64?
	private let onSelect: (MangaChapter) -> Void

	public init(
		chapters: [MangaChapter],
		currentChapterId: Int64?,
		onSelect: @escaping (MangaChapter) -> Void
	) {
		self.chapters = chapters
		self.currentChapterId = currentChapterId
		self.onSelect = onSelect
	}

	public var body: some View {
		NavigationStack {
			List(chapters) { chapter in
				Button {
					onSelect(chapter)
					dismiss()
				} label: {
					HStack {
						Text(chapter.shortDisplayTitle)
							.font(AppTypography.bodyMedium)
							.foregroundStyle(AppTheme.textPrimary)
						Spacer()
						if chapter.id == currentChapterId {
							Image(systemName: "checkmark")
								.foregroundStyle(AppTheme.textPrimary)
						}
					}
				}
				.buttonStyle(.plain)
			}
			.navigationTitle("Chapters")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button("Close") { dismiss() }
				}
			}
		}
	}
}

public struct ReaderSettingsView: View {
	@Environment(\.dismiss) private var dismiss
	@Bindable private var viewModel: ReaderViewModel

	public init(viewModel: ReaderViewModel) {
		self.viewModel = viewModel
	}

	public var body: some View {
		NavigationStack {
			Form {
				Section {
					Picker("Apply Changes To", selection: $viewModel.preferenceEditScope) {
						ForEach(PreferenceEditScope.allCases, id: \.self) { scope in
							Text(scope.rawValue).tag(scope)
						}
					}
					.pickerStyle(.segmented)
				} footer: {
					Text(viewModel.preferenceEditScope == .perManga
						? "Edits override global defaults for this manga only."
						: "Edits update global defaults for manga without overrides.")
				}

				Section("1. Reading Mode & Direction") {
					preferenceRow(field: .readerMode) {
						Picker(
							"Mode",
							selection: Binding(
								get: { viewModel.settingsSnapshot.mode },
								set: { viewModel.updateMode($0) }
							)
						) {
							ForEach(ReaderMode.allCases, id: \.self) { mode in
								Text(mode.displayTitle).tag(mode)
							}
						}
					}

					preferenceRow(field: .doublePageOnLandscape) {
						Toggle(
							"Double Page in Landscape",
							isOn: Binding(
								get: { viewModel.settingsSnapshot.doublePageOnLandscape },
								set: { val in viewModel.updateSettings { $0.doublePageOnLandscape = val } }
							)
						)
					}

					Toggle(
						"Auto-Next Chapter",
						isOn: Binding(
							get: { viewModel.autoNextChapter },
							set: { viewModel.autoNextChapter = $0 }
						)
					)
				}

				Section("2. Page Display") {
					preferenceRow(field: .zoomMode) {
						Picker(
							"Page Scaling",
							selection: Binding(
								get: { viewModel.settingsSnapshot.zoomMode },
								set: { val in viewModel.updateSettings { $0.zoomMode = val } }
							)
						) {
							Text("Fit Center").tag(ZoomModePreference.fitCenter)
							Text("Fit Width").tag(ZoomModePreference.fitWidth)
							Text("Fit Height").tag(ZoomModePreference.fitHeight)
							Text("Fit Screen").tag(ZoomModePreference.fitScreen)
						}
					}

					preferenceRow(field: .background) {
						Picker(
							"Background",
							selection: Binding(
								get: { viewModel.settingsSnapshot.background },
								set: { val in viewModel.updateSettings { $0.background = val } }
							)
						) {
							Text("System Default").tag(ReaderBackgroundPreference.systemDefault)
							Text("White").tag(ReaderBackgroundPreference.white)
							Text("Black").tag(ReaderBackgroundPreference.black)
							Text("Warm Paper").tag(ReaderBackgroundPreference.sepia)
						}
					}

					preferenceRow(field: .pageGap) {
						Stepper(
							"Page Gap: \(Int(viewModel.settingsSnapshot.pageGap)) pt",
							value: Binding(
								get: { viewModel.settingsSnapshot.pageGap },
								set: { val in viewModel.updateSettings { $0.pageGap = val } }
							),
							in: 0...32,
							step: 4
						)
					}

					preferenceRow(field: .preloadCount) {
						Stepper(
							"Preload Pages: \(viewModel.settingsSnapshot.preloadCount)",
							value: Binding(
								get: { viewModel.settingsSnapshot.preloadCount },
								set: { val in viewModel.updateSettings { $0.preloadCount = val } }
							),
							in: 1...6
						)
					}

					preferenceRow(field: .showPageNumbers) {
						Toggle(
							"Show Page Numbers",
							isOn: Binding(
								get: { viewModel.settingsSnapshot.showPageNumbers },
								set: { val in viewModel.updateSettings { $0.showPageNumbers = val } }
							)
						)
					}

					preferenceRow(field: .keepScreenAwake) {
						Toggle(
							"Keep Screen Awake",
							isOn: Binding(
								get: { viewModel.settingsSnapshot.keepScreenAwake },
								set: { val in viewModel.updateSettings { $0.keepScreenAwake = val } }
							)
						)
					}

					preferenceRow(field: .isFullscreen) {
						Toggle(
							"Fullscreen",
							isOn: Binding(
								get: { viewModel.settingsSnapshot.isFullscreen },
								set: { val in viewModel.updateSettings { $0.isFullscreen = val } }
							)
						)
					}
				}

				Section("3. Zoom & Gestures") {
					preferenceRow(field: .maxZoomScale) {
						Stepper(
							"Max Zoom: \(String(format: "%.1fx", viewModel.settingsSnapshot.maxZoomScale))",
							value: Binding(
								get: { viewModel.settingsSnapshot.maxZoomScale },
								set: { val in viewModel.updateSettings { $0.maxZoomScale = val } }
							),
							in: 2.0...8.0,
							step: 0.5
						)
					}

					preferenceRow(field: .doubleTapZoomScale) {
						Stepper(
							"Double-Tap Zoom: \(String(format: "%.1fx", viewModel.settingsSnapshot.doubleTapZoomScale))",
							value: Binding(
								get: { viewModel.settingsSnapshot.doubleTapZoomScale },
								set: { val in viewModel.updateSettings { $0.doubleTapZoomScale = val } }
							),
							in: 1.5...5.0,
							step: 0.5
						)
					}

					preferenceRow(field: .resetZoomOnPageChange) {
						Toggle(
							"Reset Zoom on Page Change",
							isOn: Binding(
								get: { viewModel.settingsSnapshot.resetZoomOnPageChange },
								set: { val in viewModel.updateSettings { $0.resetZoomOnPageChange = val } }
							)
						)
					}

					preferenceRow(field: .isTapZonesEnabled) {
						Toggle(
							"Enable Tap Zones",
							isOn: Binding(
								get: { viewModel.settingsSnapshot.isTapZonesEnabled },
								set: { val in viewModel.updateSettings { $0.isTapZonesEnabled = val } }
							)
						)
					}

					if viewModel.settingsSnapshot.isTapZonesEnabled {
						preferenceRow(field: .tapZoneEdgeWidth) {
							Stepper(
								"Edge Width: \(Int((viewModel.settingsSnapshot.tapZoneEdgeWidth * 100).rounded()))%",
								value: Binding(
									get: { viewModel.settingsSnapshot.tapZoneEdgeWidth },
									set: { val in viewModel.updateSettings { $0.tapZoneEdgeWidth = val } }
								),
								in: 0.15...0.35,
								step: 0.05
							)
						}

						preferenceRow(field: .tapZoneCenterAction) {
							Picker(
								"Center Tap",
								selection: Binding(
									get: { viewModel.settingsSnapshot.tapZoneCenterAction },
									set: { val in viewModel.updateSettings { $0.tapZoneCenterAction = val } }
								)
							) {
								Text("Toggle Controls").tag(TapAction.toggleToolbar)
								Text("Next Page").tag(TapAction.nextPage)
								Text("Disabled").tag(TapAction.none)
							}
						}
					}
				}

				Section("4. Image Filters") {
					preferenceRow(field: .isFilterEnabled) {
						Toggle(
							"Enable Image Filters",
							isOn: Binding(
								get: { viewModel.settingsSnapshot.imageFilter.isEnabled },
								set: { val in viewModel.updateSettings { $0.imageFilter.isEnabled = val } }
							)
						)
					}

					if viewModel.settingsSnapshot.imageFilter.isEnabled {
						preferenceRow(field: .filterBrightness) {
							VStack(alignment: .leading, spacing: 2) {
								Text("Brightness: \(String(format: "%.2f", viewModel.settingsSnapshot.imageFilter.brightness))")
									.font(AppTypography.caption)
								Slider(
									value: Binding(
										get: { viewModel.settingsSnapshot.imageFilter.brightness },
										set: { val in viewModel.updateSettings { $0.imageFilter.brightness = val } }
									),
									in: -0.5...0.5,
									step: 0.05
								)
							}
						}

						preferenceRow(field: .filterContrast) {
							VStack(alignment: .leading, spacing: 2) {
								Text("Contrast: \(String(format: "%.2f", viewModel.settingsSnapshot.imageFilter.contrast))")
									.font(AppTypography.caption)
								Slider(
									value: Binding(
										get: { viewModel.settingsSnapshot.imageFilter.contrast },
										set: { val in viewModel.updateSettings { $0.imageFilter.contrast = val } }
									),
									in: 0.5...2.0,
									step: 0.05
								)
							}
						}

						preferenceRow(field: .filterSaturation) {
							VStack(alignment: .leading, spacing: 2) {
								Text("Saturation: \(String(format: "%.2f", viewModel.settingsSnapshot.imageFilter.saturation))")
									.font(AppTypography.caption)
								Slider(
									value: Binding(
										get: { viewModel.settingsSnapshot.imageFilter.saturation },
										set: { val in viewModel.updateSettings { $0.imageFilter.saturation = val } }
									),
									in: 0.0...2.0,
									step: 0.05
								)
							}
						}

						preferenceRow(field: .filterGrayscale) {
							Toggle(
								"Grayscale",
								isOn: Binding(
									get: { viewModel.settingsSnapshot.imageFilter.isGrayscale },
									set: { val in viewModel.updateSettings { $0.imageFilter.isGrayscale = val } }
								)
							)
						}

						preferenceRow(field: .filterSepia) {
							Toggle(
								"Sepia",
								isOn: Binding(
									get: { viewModel.settingsSnapshot.imageFilter.isSepia },
									set: { val in viewModel.updateSettings { $0.imageFilter.isSepia = val } }
								)
							)
						}

						preferenceRow(field: .filterInverted) {
							Toggle(
								"Invert Colors",
								isOn: Binding(
									get: { viewModel.settingsSnapshot.imageFilter.isInverted },
									set: { val in viewModel.updateSettings { $0.imageFilter.isInverted = val } }
								)
							)
						}

						Button("Reset Filters", role: .destructive) {
							viewModel.resetImageFilters()
						}
					}
				}

				Section("5. Scribble-to-Erase") {
					preferenceRow(field: .scribbleBrushSize) {
						VStack(alignment: .leading, spacing: 2) {
							Text("Default Brush Size: \(Int((viewModel.eraseMaskManager.brushSize * 1000).rounded()))")
								.font(AppTypography.caption)
							Slider(
								value: Binding(
									get: { viewModel.eraseMaskManager.brushSize },
									set: { val in viewModel.updateScribblePreferences(brushSize: val) }
								),
								in: 0.005...0.15
							)
						}
					}

					preferenceRow(field: .scribbleColorMode) {
						Picker(
							"Default Mask Color",
							selection: Binding(
								get: { viewModel.eraseMaskManager.colorMode },
								set: { val in viewModel.updateScribblePreferences(colorMode: val) }
							)
						) {
							ForEach(EraseMaskColorMode.allCases, id: \.self) { mode in
								Text(mode.displayTitle).tag(mode)
							}
						}
					}
				}

				Section("Reset Preferences") {
					if viewModel.resolvedPreferences.hasAnyOverride {
						Button("Reset All Manga Overrides", role: .destructive) {
							viewModel.resetAllMangaOverrides()
						}
					}

					Button("Reset Global Defaults", role: .destructive) {
						viewModel.resetGlobalDefaults()
					}
				}
			}
			.navigationTitle("Reader Settings")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button("Done") { dismiss() }
				}
			}
		}
	}

	@ViewBuilder
	private func preferenceRow<Content: View>(
		field: ReaderPreferenceField,
		@ViewBuilder content: () -> Content
	) -> some View {
		let isOverridden = viewModel.resolvedPreferences.isOverridden(field)
		VStack(alignment: .leading, spacing: 4) {
			content()
			HStack(spacing: AppSpacing.xs) {
				Text(isOverridden ? "Override" : "Global")
					.font(AppTypography.micro)
					.foregroundStyle(isOverridden ? AppTheme.textPrimary : AppTheme.textTertiary)
				if isOverridden {
					Button("Reset to Global") {
						viewModel.resetFieldToGlobal(field)
					}
					.font(AppTypography.micro)
					.buttonStyle(.borderless)
				}
			}
		}
	}
}

public struct ScribbleControlBar: View {
	@Bindable private var manager: EraseMaskManager
	private let pageKey: ErasePageKey?

	public init(manager: EraseMaskManager, pageKey: ErasePageKey?) {
		self.manager = manager
		self.pageKey = pageKey
	}

	public var body: some View {
		VStack(spacing: AppSpacing.xs) {
			HStack(spacing: AppSpacing.sm) {
				Text("Scribble Mode")
					.font(AppTypography.bodyMedium)
					.foregroundStyle(AppTheme.textPrimary)

				Spacer()

				if let pageKey {
					Button {
						manager.undo(for: pageKey)
					} label: {
						Image(systemName: "arrow.uturn.backward")
							.frame(width: 30, height: 30)
					}
					.disabled(!manager.canUndo(for: pageKey))

					Button {
						manager.redo(for: pageKey)
					} label: {
						Image(systemName: "arrow.uturn.forward")
							.frame(width: 30, height: 30)
					}
					.disabled(!manager.canRedo(for: pageKey))

					let pageState = manager.state(for: pageKey)
					Button {
						manager.toggleHidePage(for: pageKey)
					} label: {
						Image(systemName: pageState.isPageHidden ? "eye.slash.fill" : "eye.slash")
							.foregroundStyle(pageState.isPageHidden ? AppTheme.accentInk : AppTheme.textPrimary)
							.frame(width: 30, height: 30)
					}

					Button {
						manager.toggleMaskVisibility(for: pageKey)
					} label: {
						Image(systemName: pageState.isMaskVisible ? "eye" : "eye.trianglebadge.exclamationmark")
							.frame(width: 30, height: 30)
					}
					.disabled(pageState.isEmpty)

					Button(role: .destructive) {
						manager.clearMask(for: pageKey)
					} label: {
						Image(systemName: "trash")
							.frame(width: 30, height: 30)
					}
					.disabled(pageState.isEmpty)
				}

				Button("Done") {
					manager.isScribbleMode = false
				}
				.font(AppTypography.bodyMedium)
			}

			HStack(spacing: AppSpacing.sm) {
				Text("Brush")
					.font(AppTypography.caption)
					.foregroundStyle(AppTheme.textSecondary)

				Slider(value: $manager.brushSize, in: 0.005...0.15)

				Picker("Color", selection: $manager.colorMode) {
					ForEach(EraseMaskColorMode.allCases, id: \.self) { mode in
						Text(mode.displayTitle).tag(mode)
					}
				}
				.pickerStyle(.segmented)
				.frame(maxWidth: 160)
			}
		}
		.padding(.horizontal, AppSpacing.sm)
		.padding(.vertical, AppSpacing.xs)
		.background(AppTheme.backgroundPrimary.opacity(0.95))
		.overlay(alignment: .bottom) {
			Rectangle()
				.fill(AppTheme.separator)
				.frame(height: AppSpacing.hairline)
		}
	}
}

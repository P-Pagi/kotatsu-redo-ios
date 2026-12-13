import SwiftUI
import KotatsuCore
import KotatsuReader

public struct NovelReaderToolbar: View {
	private let title: String
	private let chapterTitle: String
	private let onClose: () -> Void
	private let onToggleTTS: (() -> Void)?
	private let onShowTOC: () -> Void
	private let onShowSettings: () -> Void

	public init(
		title: String,
		chapterTitle: String,
		onClose: @escaping () -> Void,
		onToggleTTS: (() -> Void)? = nil,
		onShowTOC: @escaping () -> Void,
		onShowSettings: @escaping () -> Void
	) {
		self.title = title
		self.chapterTitle = chapterTitle
		self.onClose = onClose
		self.onToggleTTS = onToggleTTS
		self.onShowTOC = onShowTOC
		self.onShowSettings = onShowSettings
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

				if let onToggleTTS {
					Button(action: onToggleTTS) {
						Image(systemName: "speaker.wave.2")
							.font(.system(size: 15, weight: .medium))
							.foregroundStyle(AppTheme.textPrimary)
							.frame(width: 36, height: 36)
					}
					.buttonStyle(.plain)
				}

				Button(action: onShowTOC) {
					Image(systemName: "list.bullet")
						.font(.system(size: 16, weight: .medium))
						.foregroundStyle(AppTheme.textPrimary)
						.frame(width: 36, height: 36)
				}
				.buttonStyle(.plain)

				Button(action: onShowSettings) {
					Image(systemName: "textformat.size")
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

public struct NovelReadingProgressView: View {
	private let chapterIndex: Int
	private let totalChapters: Int
	private let chapterProgress: Double
	private let bookProgress: Double
	private let hasPreviousChapter: Bool
	private let hasNextChapter: Bool
	private let onPreviousChapter: () -> Void
	private let onNextChapter: () -> Void

	public init(
		chapterIndex: Int,
		totalChapters: Int,
		chapterProgress: Double,
		bookProgress: Double,
		hasPreviousChapter: Bool,
		hasNextChapter: Bool,
		onPreviousChapter: @escaping () -> Void,
		onNextChapter: @escaping () -> Void
	) {
		self.chapterIndex = chapterIndex
		self.totalChapters = totalChapters
		self.chapterProgress = chapterProgress
		self.bookProgress = bookProgress
		self.hasPreviousChapter = hasPreviousChapter
		self.hasNextChapter = hasNextChapter
		self.onPreviousChapter = onPreviousChapter
		self.onNextChapter = onNextChapter
	}

	public var body: some View {
		VStack(spacing: 0) {
			Rectangle()
				.fill(AppTheme.separator)
				.frame(height: AppSpacing.hairline)

			HStack(spacing: AppSpacing.sm) {
				Button(action: onPreviousChapter) {
					Image(systemName: "chevron.left")
						.frame(width: 32, height: 32)
				}
				.disabled(!hasPreviousChapter)

				VStack(spacing: 4) {
					ProgressView(value: chapterProgress)
						.tint(AppTheme.textPrimary)
					HStack {
						Text("Chapter \(chapterIndex + 1) / \(max(1, totalChapters))")
						Spacer()
						Text("Book \(Int((bookProgress * 100).rounded()))%")
					}
					.font(AppTypography.micro)
					.monospacedDigit()
					.foregroundStyle(AppTheme.textSecondary)
				}

				Button(action: onNextChapter) {
					Image(systemName: "chevron.right")
						.frame(width: 32, height: 32)
				}
				.disabled(!hasNextChapter)
			}
			.padding(.horizontal, AppSpacing.md)
			.padding(.vertical, AppSpacing.sm)
			.background(AppTheme.backgroundPrimary.opacity(0.95))
		}
	}
}

public struct NovelTableOfContentsView: View {
	@Environment(\.dismiss) private var dismiss
	private let toc: [EPUBTOCEntry]
	private let spineItems: [EPUBManifestItem]
	private let currentChapterIndex: Int
	private let onSelectTOC: (EPUBTOCEntry) -> Void
	private let onSelectSpineIndex: (Int) -> Void

	public init(
		toc: [EPUBTOCEntry],
		spineItems: [EPUBManifestItem],
		currentChapterIndex: Int,
		onSelectTOC: @escaping (EPUBTOCEntry) -> Void,
		onSelectSpineIndex: @escaping (Int) -> Void
	) {
		self.toc = toc
		self.spineItems = spineItems
		self.currentChapterIndex = currentChapterIndex
		self.onSelectTOC = onSelectTOC
		self.onSelectSpineIndex = onSelectSpineIndex
	}

	public var body: some View {
		NavigationStack {
			List {
				if !toc.isEmpty {
					ForEach(flattenedTOC(toc)) { item in
						Button {
							onSelectTOC(item.entry)
							dismiss()
						} label: {
							Text(item.entry.title)
								.font(AppTypography.body)
								.foregroundStyle(AppTheme.textPrimary)
								.padding(.leading, CGFloat(item.depth) * 14)
						}
					}
				} else {
					ForEach(Array(spineItems.enumerated()), id: \.offset) { idx, item in
						Button {
							onSelectSpineIndex(idx)
							dismiss()
						} label: {
							HStack {
								Text("Section \(idx + 1)")
									.font(AppTypography.body)
									.foregroundStyle(AppTheme.textPrimary)
								Spacer()
								if idx == currentChapterIndex {
									Image(systemName: "checkmark")
										.foregroundStyle(AppTheme.textPrimary)
								}
							}
						}
					}
				}
			}
			.navigationTitle("Table of Contents")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .cancellationAction) {
					Button("Close") { dismiss() }
				}
			}
		}
	}

	private struct FlatTOCItem: Identifiable {
		let id: String
		let entry: EPUBTOCEntry
		let depth: Int
	}

	private func flattenedTOC(_ entries: [EPUBTOCEntry], depth: Int = 0) -> [FlatTOCItem] {
		var result: [FlatTOCItem] = []
		for entry in entries {
			result.append(FlatTOCItem(id: entry.id, entry: entry, depth: depth))
			result.append(contentsOf: flattenedTOC(entry.children, depth: depth + 1))
		}
		return result
	}
}

public struct NovelReaderSettingsView: View {
	@Environment(\.dismiss) private var dismiss
	@Bindable private var viewModel: NovelReaderViewModel

	public init(viewModel: NovelReaderViewModel) {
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
				}

				Section("Theme & Typography") {
					Picker(
						"Theme",
						selection: Binding(
							get: { viewModel.novelPreferences.theme },
							set: { val in viewModel.updateNovelPreferences { $0.theme = val } }
						)
					) {
						ForEach(NovelTheme.allCases, id: \.self) { theme in
							Text(theme.displayTitle).tag(theme)
						}
					}

					Picker(
						"Font Family",
						selection: Binding(
							get: { viewModel.novelPreferences.fontFamily },
							set: { val in viewModel.updateNovelPreferences { $0.fontFamily = val } }
						)
					) {
						ForEach(NovelFontFamily.allCases, id: \.self) { family in
							Text(family.displayTitle).tag(family)
						}
					}

					Stepper(
						"Font Size: \(Int(viewModel.novelPreferences.fontSize)) pt",
						value: Binding(
							get: { viewModel.novelPreferences.fontSize },
							set: { val in viewModel.updateNovelPreferences { $0.fontSize = val } }
						),
						in: 12...36,
						step: 1
					)
				}

				Section("Spacing & Layout") {
					Stepper(
						"Line Spacing: \(String(format: "%.2fx", viewModel.novelPreferences.lineSpacing))",
						value: Binding(
							get: { viewModel.novelPreferences.lineSpacing },
							set: { val in viewModel.updateNovelPreferences { $0.lineSpacing = val } }
						),
						in: 1.0...2.5,
						step: 0.1
					)

					Stepper(
						"Paragraph Spacing: \(Int(viewModel.novelPreferences.paragraphSpacing)) pt",
						value: Binding(
							get: { viewModel.novelPreferences.paragraphSpacing },
							set: { val in viewModel.updateNovelPreferences { $0.paragraphSpacing = val } }
						),
						in: 0...32,
						step: 2
					)

					Stepper(
						"Horizontal Margin: \(Int(viewModel.novelPreferences.horizontalMargin)) pt",
						value: Binding(
							get: { viewModel.novelPreferences.horizontalMargin },
							set: { val in viewModel.updateNovelPreferences { $0.horizontalMargin = val } }
						),
						in: 8...48,
						step: 4
					)

					Picker(
						"Text Alignment",
						selection: Binding(
							get: { viewModel.novelPreferences.textAlignment },
							set: { val in viewModel.updateNovelPreferences { $0.textAlignment = val } }
						)
					) {
						ForEach(NovelTextAlignment.allCases, id: \.self) { align in
							Text(align.displayTitle).tag(align)
						}
					}
				}

				Section("Reset") {
					if viewModel.resolvedPreferences.hasAnyOverride {
						Button("Reset Book Overrides", role: .destructive) {
							viewModel.resetAllMangaOverrides()
						}
					}
					Button("Reset Global Defaults", role: .destructive) {
						viewModel.resetGlobalDefaults()
					}
				}
			}
			.navigationTitle("Reading Settings")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button("Done") { dismiss() }
				}
			}
		}
	}
}

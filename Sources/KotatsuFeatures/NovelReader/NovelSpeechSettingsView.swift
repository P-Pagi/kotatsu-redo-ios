import SwiftUI
import KotatsuCore
import KotatsuReader

public struct NovelSpeechSettingsView: View {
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

				if !viewModel.speechEngine.isSelectedVoiceAvailable {
					Section {
						Text("Selected voice or language is not installed on this device. System fallback voice will be used.")
							.font(AppTypography.caption)
							.foregroundStyle(AppTheme.textSecondary)
					}
				}

				Section("Voice & Language") {
					Picker(
						"Language",
						selection: Binding(
							get: { viewModel.ttsPreferences.languageCode },
							set: { val in viewModel.updateTTSPreferences { $0.languageCode = val; $0.voiceIdentifier = nil } }
						)
					) {
						Text("English (en)").tag("en")
						Text("Indonesian (id)").tag("id")
						Text("Japanese (ja)").tag("ja")
					}

					let filteredVoices = viewModel.speechEngine.availableVoices.filter {
						$0.language.lowercased().hasPrefix(viewModel.ttsPreferences.languageCode.lowercased())
					}
					Picker(
						"Voice",
						selection: Binding(
							get: { viewModel.ttsPreferences.voiceIdentifier ?? "" },
							set: { val in viewModel.updateTTSPreferences { $0.voiceIdentifier = val.isEmpty ? nil : val } }
						)
					) {
						Text("System Default").tag("")
						ForEach(filteredVoices) { voice in
							Text("\(voice.name) (\(voice.qualityLabel))").tag(voice.id)
						}
					}
				}

				Section("Speech Parameters") {
					VStack(alignment: .leading, spacing: 2) {
						Text("Speaking Rate: \(String(format: "%.2f", viewModel.ttsPreferences.speakingRate))")
							.font(AppTypography.caption)
						Slider(
							value: Binding(
								get: { Double(viewModel.ttsPreferences.speakingRate) },
								set: { val in viewModel.updateTTSPreferences { $0.speakingRate = Float(val) } }
							),
							in: 0.1...1.0,
							step: 0.05
						)
					}

					VStack(alignment: .leading, spacing: 2) {
						Text("Pitch: \(String(format: "%.2f", viewModel.ttsPreferences.pitchMultiplier))")
							.font(AppTypography.caption)
						Slider(
							value: Binding(
								get: { Double(viewModel.ttsPreferences.pitchMultiplier) },
								set: { val in viewModel.updateTTSPreferences { $0.pitchMultiplier = Float(val) } }
							),
							in: 0.5...2.0,
							step: 0.05
						)
					}
				}

				Section("Playback Behavior") {
					Toggle(
						"Auto Next Chapter",
						isOn: Binding(
							get: { viewModel.ttsPreferences.autoNextChapter },
							set: { val in viewModel.updateTTSPreferences { $0.autoNextChapter = val } }
						)
					)

					Toggle(
						"Auto Scroll to Sentence",
						isOn: Binding(
							get: { viewModel.ttsPreferences.autoScroll },
							set: { val in viewModel.updateTTSPreferences { $0.autoScroll = val } }
						)
					)

					Toggle(
						"Highlight Spoken Sentence",
						isOn: Binding(
							get: { viewModel.ttsPreferences.sentenceHighlighting },
							set: { val in viewModel.updateTTSPreferences { $0.sentenceHighlighting = val } }
						)
					)
				}
			}
			.navigationTitle("Read Aloud Settings")
			.navigationBarTitleDisplayMode(.inline)
			.toolbar {
				ToolbarItem(placement: .confirmationAction) {
					Button("Done") { dismiss() }
				}
			}
		}
	}
}

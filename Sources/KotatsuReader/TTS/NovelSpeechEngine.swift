import AVFoundation
import Foundation
import MediaPlayer
import Observation

public enum TTSPlaybackState: Equatable, Sendable {
	case idle
	case playing
	case paused
	case finishedChapter
	case error(String)

	public var isActive: Bool {
		switch self {
		case .playing, .paused: return true
		case .idle, .finishedChapter, .error: return false
		}
	}
}

public struct TTSVoiceOption: Identifiable, Hashable, Sendable {
	public let id: String
	public let name: String
	public let language: String
	public let qualityLabel: String

	public init(id: String, name: String, language: String, qualityLabel: String) {
		self.id = id
		self.name = name
		self.language = language
		self.qualityLabel = qualityLabel
	}
}

@MainActor
public protocol SpeechSynthesizerDelegateProxy: AnyObject {
	func synthesizerWillSpeak(characterRange: NSRange, generation: UUID)
	func synthesizerDidFinishUtterance(generation: UUID)
	func synthesizerDidCancelUtterance(generation: UUID)
}

public protocol SpeechSynthesizing: AnyObject {
	var delegateProxy: (any SpeechSynthesizerDelegateProxy)? { get set }
	func speak(
		text: String,
		voiceIdentifier: String?,
		languageCode: String,
		rate: Float,
		pitch: Float,
		generation: UUID
	)
	func pause()
	func continueSpeaking()
	func stop()
	func availableVoices() -> [TTSVoiceOption]
	func isVoiceAvailable(identifier: String?, languageCode: String) -> Bool
}

public final class AVFoundationSpeechSynthesizerAdapter: NSObject, SpeechSynthesizing, AVSpeechSynthesizerDelegate {
	private let synthesizer = AVSpeechSynthesizer()
	private var activeGeneration: UUID = UUID()
	public weak var delegateProxy: (any SpeechSynthesizerDelegateProxy)?

	public override init() {
		super.init()
		synthesizer.delegate = self
	}

	public func speak(
		text: String,
		voiceIdentifier: String?,
		languageCode: String,
		rate: Float,
		pitch: Float,
		generation: UUID
	) {
		activeGeneration = generation
		if synthesizer.isSpeaking || synthesizer.isPaused {
			synthesizer.stopSpeaking(at: .immediate)
		}
		let utterance = AVSpeechUtterance(string: text)
		if let voiceIdentifier, let custom = AVSpeechSynthesisVoice(identifier: voiceIdentifier) {
			utterance.voice = custom
		} else if let langVoice = AVSpeechSynthesisVoice(language: languageCode) {
			utterance.voice = langVoice
		}
		utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate, max(AVSpeechUtteranceMinimumSpeechRate, rate))
		utterance.pitchMultiplier = min(2.0, max(0.5, pitch))
		synthesizer.speak(utterance)
	}

	public func pause() {
		if synthesizer.isSpeaking {
			synthesizer.pauseSpeaking(at: .word)
		}
	}

	public func continueSpeaking() {
		if synthesizer.isPaused {
			synthesizer.continueSpeaking()
		}
	}

	public func stop() {
		activeGeneration = UUID()
		if synthesizer.isSpeaking || synthesizer.isPaused {
			synthesizer.stopSpeaking(at: .immediate)
		}
	}

	public func availableVoices() -> [TTSVoiceOption] {
		AVSpeechSynthesisVoice.speechVoices().map { voice in
			let quality: String
			switch voice.quality {
			case .enhanced: quality = "Enhanced"
			case .premium: quality = "Premium"
			default: quality = "Default"
			}
			return TTSVoiceOption(
				id: voice.identifier,
				name: voice.name,
				language: voice.language,
				qualityLabel: quality
			)
		}
	}

	public func isVoiceAvailable(identifier: String?, languageCode: String) -> Bool {
		if let identifier, !identifier.isEmpty {
			return AVSpeechSynthesisVoice(identifier: identifier) != nil
		}
		return AVSpeechSynthesisVoice(language: languageCode) != nil
	}

	public func speechSynthesizer(
		_ synthesizer: AVSpeechSynthesizer,
		willSpeakRangeOfSpeechString characterRange: NSRange,
		utterance: AVSpeechUtterance
	) {
		let gen = activeGeneration
		Task { @MainActor [weak self] in
			self?.delegateProxy?.synthesizerWillSpeak(characterRange: characterRange, generation: gen)
		}
	}

	public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
		let gen = activeGeneration
		Task { @MainActor [weak self] in
			self?.delegateProxy?.synthesizerDidFinishUtterance(generation: gen)
		}
	}

	public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
		let gen = activeGeneration
		Task { @MainActor [weak self] in
			self?.delegateProxy?.synthesizerDidCancelUtterance(generation: gen)
		}
	}
}

@MainActor
public protocol TTSAudioSessionManaging: AnyObject {
	func activateAudioSession()
	func deactivateAudioSession()
	func updateNowPlaying(
		bookTitle: String,
		chapterTitle: String,
		segmentIndex: Int,
		totalSegments: Int,
		isPlaying: Bool
	)
	func clearNowPlaying()
	func bindRemoteCommands(
		onPlay: @escaping @MainActor () -> Void,
		onPause: @escaping @MainActor () -> Void,
		onNext: @escaping @MainActor () -> Void,
		onPrevious: @escaping @MainActor () -> Void
	)
	func clearRemoteCommands()
}

@MainActor
public final class SystemTTSAudioSessionManager: TTSAudioSessionManaging {
	private var interruptionObserver: NSObjectProtocol?
	private var routeObserver: NSObjectProtocol?
	private var onPauseHandler: (() -> Void)?
	private var onResumeHandler: ((Bool) -> Void)?
	private var commandTargets: [(MPRemoteCommand, Any)] = []

	public init() {}

	deinit {
		if let interruptionObserver {
			NotificationCenter.default.removeObserver(interruptionObserver)
		}
		if let routeObserver {
			NotificationCenter.default.removeObserver(routeObserver)
		}
	}

	public func setInterruptionHandlers(onPause: @escaping () -> Void, onResume: @escaping (Bool) -> Void) {
		self.onPauseHandler = onPause
		self.onResumeHandler = onResume
	}

	public func activateAudioSession() {
		let session = AVAudioSession.sharedInstance()
		try? session.setCategory(.playback, mode: .spokenAudio, options: [.allowBluetoothA2DP])
		try? session.setActive(true)
		registerNotifications()
	}

	public func deactivateAudioSession() {
		unregisterNotifications()
		try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
	}

	public func updateNowPlaying(
		bookTitle: String,
		chapterTitle: String,
		segmentIndex: Int,
		totalSegments: Int,
		isPlaying: Bool
	) {
		var info: [String: Any] = [
			MPMediaItemPropertyTitle: chapterTitle,
			MPMediaItemPropertyAlbumTitle: bookTitle,
			MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
			MPNowPlayingInfoPropertyElapsedPlaybackTime: Double(segmentIndex),
			MPMediaItemPropertyPlaybackDuration: Double(max(1, totalSegments)),
		]
		info[MPNowPlayingInfoPropertyMediaType] = MPNowPlayingInfoMediaType.audio.rawValue
		MPNowPlayingInfoCenter.default().nowPlayingInfo = info
	}

	public func clearNowPlaying() {
		MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
	}

	public func bindRemoteCommands(
		onPlay: @escaping @MainActor () -> Void,
		onPause: @escaping @MainActor () -> Void,
		onNext: @escaping @MainActor () -> Void,
		onPrevious: @escaping @MainActor () -> Void
	) {
		clearRemoteCommands()
		let center = MPRemoteCommandCenter.shared()
		center.playCommand.isEnabled = true
		center.pauseCommand.isEnabled = true
		center.nextTrackCommand.isEnabled = true
		center.previousTrackCommand.isEnabled = true

		commandTargets.append((center.playCommand, center.playCommand.addTarget { _ in
			Task { @MainActor in onPlay() }
			return .success
		}))
		commandTargets.append((center.pauseCommand, center.pauseCommand.addTarget { _ in
			Task { @MainActor in onPause() }
			return .success
		}))
		commandTargets.append((center.nextTrackCommand, center.nextTrackCommand.addTarget { _ in
			Task { @MainActor in onNext() }
			return .success
		}))
		commandTargets.append((center.previousTrackCommand, center.previousTrackCommand.addTarget { _ in
			Task { @MainActor in onPrevious() }
			return .success
		}))
	}

	public func clearRemoteCommands() {
		for (command, target) in commandTargets {
			command.removeTarget(target)
		}
		commandTargets.removeAll()
	}

	private func registerNotifications() {
		guard interruptionObserver == nil else { return }
		interruptionObserver = NotificationCenter.default.addObserver(
			forName: AVAudioSession.interruptionNotification,
			object: nil,
			queue: .main
		) { [weak self] note in
			guard let userInfo = note.userInfo,
			      let rawType = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
			      let type = AVAudioSession.InterruptionType(rawValue: rawType) else {
				return
			}
			Task { @MainActor [weak self] in
				switch type {
				case .began:
					self?.onPauseHandler?()
				case .ended:
					let rawOptions = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
					let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
					self?.onResumeHandler?(options.contains(.shouldResume))
				@unknown default:
					break
				}
			}
		}

		routeObserver = NotificationCenter.default.addObserver(
			forName: AVAudioSession.routeChangeNotification,
			object: nil,
			queue: .main
		) { [weak self] note in
			guard let userInfo = note.userInfo,
			      let rawReason = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
			      let reason = AVAudioSession.RouteChangeReason(rawValue: rawReason) else {
				return
			}
			if reason == .oldDeviceUnavailable {
				Task { @MainActor [weak self] in
					self?.onPauseHandler?()
				}
			}
		}
	}

	private func unregisterNotifications() {
		if let interruptionObserver {
			NotificationCenter.default.removeObserver(interruptionObserver)
			self.interruptionObserver = nil
		}
		if let routeObserver {
			NotificationCenter.default.removeObserver(routeObserver)
			self.routeObserver = nil
		}
	}
}

@Observable
@MainActor
public final class NovelSpeechEngine: SpeechSynthesizerDelegateProxy {
	public private(set) var state: TTSPlaybackState = .idle
	public private(set) var segments: [SpeechSegment] = []
	public private(set) var currentSegmentIndex: Int = 0
	public private(set) var activeRange: NSRange?
	public var preferences: NovelTTSPreferences

	public var onChapterFinished: (() async -> Void)?
	public var onNextChapterRequested: (() async -> Void)?
	public var onPreviousChapterRequested: (() async -> Void)?
	public var onSegmentProgress: ((SpeechSegment) -> Void)?

	private let synthesizer: any SpeechSynthesizing
	private let audioSession: (any TTSAudioSessionManaging)?
	private var currentGeneration: UUID = UUID()
	private var wasPlayingBeforeInterruption: Bool = false
	private var bookTitle: String = ""
	private var chapterTitle: String = ""

	public init(
		preferences: NovelTTSPreferences = NovelTTSPreferences(),
		synthesizer: (any SpeechSynthesizing)? = nil,
		audioSession: (any TTSAudioSessionManaging)? = nil
	) {
		self.preferences = preferences
		let synth = synthesizer ?? AVFoundationSpeechSynthesizerAdapter()
		self.synthesizer = synth
		if let audioSession {
			self.audioSession = audioSession
		} else {
			let sys = SystemTTSAudioSessionManager()
			self.audioSession = sys
		}
		synth.delegateProxy = self
		if let sys = self.audioSession as? SystemTTSAudioSessionManager {
			sys.setInterruptionHandlers(
				onPause: { [weak self] in self?.handleAudioInterruptionBegan() },
				onResume: { [weak self] shouldResume in self?.handleAudioInterruptionEnded(shouldResume: shouldResume) }
			)
		}
	}

	public func handleAudioInterruptionBegan() {
		guard state == .playing else { return }
		wasPlayingBeforeInterruption = true
		pause()
	}

	public func handleAudioInterruptionEnded(shouldResume: Bool) {
		let shouldRestore = wasPlayingBeforeInterruption && shouldResume && state == .paused
		wasPlayingBeforeInterruption = false
		if shouldRestore {
			resume()
		}
	}

	public var availableVoices: [TTSVoiceOption] {
		synthesizer.availableVoices()
	}

	public var isSelectedVoiceAvailable: Bool {
		synthesizer.isVoiceAvailable(
			identifier: preferences.voiceIdentifier,
			languageCode: preferences.languageCode
		)
	}

	public func load(
		segments: [SpeechSegment],
		bookTitle: String,
		chapterTitle: String,
		startAtCharacterOffset: Int = 0
	) {
		self.segments = segments
		self.bookTitle = bookTitle
		self.chapterTitle = chapterTitle
		if let matchIdx = segments.firstIndex(where: { $0.nsRange.location >= startAtCharacterOffset }) {
			self.currentSegmentIndex = matchIdx
		} else {
			self.currentSegmentIndex = 0
		}
		self.activeRange = nil
		if segments.isEmpty {
			self.state = .idle
		}
	}

	public func play(fromSegmentIndex index: Int? = nil) {
		guard !segments.isEmpty else {
			state = .error("No readable text in this chapter.")
			return
		}
		let target = min(max(0, index ?? currentSegmentIndex), segments.count - 1)
		currentSegmentIndex = target

		audioSession?.activateAudioSession()
		audioSession?.bindRemoteCommands(
			onPlay: { [weak self] in self?.resume() },
			onPause: { [weak self] in self?.pause() },
			onNext: { [weak self] in
				Task { await self?.onNextChapterRequested?() }
			},
			onPrevious: { [weak self] in
				Task { await self?.onPreviousChapterRequested?() }
			}
		)

		speakCurrentSegment()
	}

	public func pause() {
		guard state == .playing else { return }
		synthesizer.pause()
		state = .paused
		updateNowPlaying(isPlaying: false)
	}

	public func resume() {
		wasPlayingBeforeInterruption = false
		if state == .paused {
			synthesizer.continueSpeaking()
			state = .playing
			updateNowPlaying(isPlaying: true)
		} else if state == .idle || state == .finishedChapter {
			play()
		}
	}

	public func stop() {
		wasPlayingBeforeInterruption = false
		currentGeneration = UUID()
		synthesizer.stop()
		state = .idle
		activeRange = nil
		audioSession?.clearNowPlaying()
		audioSession?.clearRemoteCommands()
		audioSession?.deactivateAudioSession()
	}

	public func nextSentence() {
		guard !segments.isEmpty else { return }
		if currentSegmentIndex + 1 < segments.count {
			currentSegmentIndex += 1
			if state == .playing || state == .paused {
				speakCurrentSegment()
			}
		} else {
			Task { await onChapterFinished?() }
		}
	}

	public func previousSentence() {
		guard !segments.isEmpty else { return }
		currentSegmentIndex = max(0, currentSegmentIndex - 1)
		if state == .playing || state == .paused {
			speakCurrentSegment()
		}
	}

	public func skipForward(sentences count: Int = 3) {
		guard !segments.isEmpty else { return }
		currentSegmentIndex = min(segments.count - 1, currentSegmentIndex + count)
		if state == .playing || state == .paused {
			speakCurrentSegment()
		}
	}

	public func skipBackward(sentences count: Int = 3) {
		guard !segments.isEmpty else { return }
		currentSegmentIndex = max(0, currentSegmentIndex - count)
		if state == .playing || state == .paused {
			speakCurrentSegment()
		}
	}

	public func updatePreferences(_ newPrefs: NovelTTSPreferences) {
		let needsRestart = state == .playing && (
			newPrefs.speakingRate != preferences.speakingRate ||
			newPrefs.pitchMultiplier != preferences.pitchMultiplier ||
			newPrefs.voiceIdentifier != preferences.voiceIdentifier ||
			newPrefs.languageCode != preferences.languageCode
		)
		preferences = newPrefs
		if !newPrefs.sentenceHighlighting {
			activeRange = nil
		}
		if needsRestart {
			speakCurrentSegment()
		}
	}

	private func speakCurrentSegment() {
		guard segments.indices.contains(currentSegmentIndex) else { return }
		let segment = segments[currentSegmentIndex]
		let gen = UUID()
		currentGeneration = gen
		state = .playing
		activeRange = preferences.sentenceHighlighting ? segment.nsRange : nil
		onSegmentProgress?(segment)
		updateNowPlaying(isPlaying: true)

		synthesizer.speak(
			text: segment.text,
			voiceIdentifier: preferences.voiceIdentifier,
			languageCode: preferences.languageCode,
			rate: preferences.speakingRate,
			pitch: preferences.pitchMultiplier,
			generation: gen
		)
	}

	private func updateNowPlaying(isPlaying: Bool) {
		audioSession?.updateNowPlaying(
			bookTitle: bookTitle,
			chapterTitle: chapterTitle,
			segmentIndex: currentSegmentIndex,
			totalSegments: segments.count,
			isPlaying: isPlaying
		)
	}

	public func synthesizerWillSpeak(characterRange: NSRange, generation: UUID) {
		guard generation == currentGeneration, state == .playing else { return }
		guard preferences.sentenceHighlighting, segments.indices.contains(currentSegmentIndex) else { return }
		activeRange = segments[currentSegmentIndex].nsRange
	}

	public func synthesizerDidFinishUtterance(generation: UUID) {
		guard generation == currentGeneration, state == .playing else { return }
		if currentSegmentIndex + 1 < segments.count {
			currentSegmentIndex += 1
			speakCurrentSegment()
		} else {
			state = .finishedChapter
			activeRange = nil
			updateNowPlaying(isPlaying: false)
			Task { [weak self] in
				await self?.onChapterFinished?()
			}
		}
	}

	public func synthesizerDidCancelUtterance(generation: UUID) {
		guard generation == currentGeneration else { return }
	}
}

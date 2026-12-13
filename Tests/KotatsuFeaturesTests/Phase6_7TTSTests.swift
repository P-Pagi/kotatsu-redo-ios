import XCTest
@testable import KotatsuCore
@testable import KotatsuDatabase
@testable import KotatsuReader

private final class MockSpeechSynthesizer: SpeechSynthesizing {
	weak var delegateProxy: (any SpeechSynthesizerDelegateProxy)?
	var spokenTexts: [String] = []
	var lastRate: Float = 0
	var lastVoiceId: String?
	var lastGeneration: UUID = UUID()
	var isPausedState = false
	var stoppedCount = 0
	var simulatedAvailableVoiceIds: Set<String> = ["en-default", "id-default"]

	func speak(
		text: String,
		voiceIdentifier: String?,
		languageCode: String,
		rate: Float,
		pitch: Float,
		generation: UUID
	) {
		spokenTexts.append(text)
		lastRate = rate
		lastVoiceId = voiceIdentifier
		lastGeneration = generation
		isPausedState = false
	}

	func pause() {
		isPausedState = true
	}

	func continueSpeaking() {
		isPausedState = false
	}

	func stop() {
		stoppedCount += 1
		isPausedState = false
	}

	func availableVoices() -> [TTSVoiceOption] {
		[
			TTSVoiceOption(id: "en-default", name: "Samantha", language: "en-US", qualityLabel: "Default"),
			TTSVoiceOption(id: "id-default", name: "Damayanti", language: "id-ID", qualityLabel: "Default"),
		]
	}

	func isVoiceAvailable(identifier: String?, languageCode: String) -> Bool {
		if let identifier, !identifier.isEmpty {
			return simulatedAvailableVoiceIds.contains(identifier)
		}
		return languageCode == "en" || languageCode == "id"
	}
}

@MainActor
private final class MockTTSAudioSessionManager: TTSAudioSessionManaging {
	var activatedCount = 0
	var deactivatedCount = 0
	var nowPlayingUpdates = 0
	var bindRemoteCount = 0
	var clearRemoteCount = 0

	func activateAudioSession() { activatedCount += 1 }
	func deactivateAudioSession() { deactivatedCount += 1 }
	func updateNowPlaying(bookTitle: String, chapterTitle: String, segmentIndex: Int, totalSegments: Int, isPlaying: Bool) {
		nowPlayingUpdates += 1
	}
	func clearNowPlaying() {}
	func bindRemoteCommands(
		onPlay: @escaping @MainActor () -> Void,
		onPause: @escaping @MainActor () -> Void,
		onNext: @escaping @MainActor () -> Void,
		onPrevious: @escaping @MainActor () -> Void
	) {
		bindRemoteCount += 1
	}
	func clearRemoteCommands() {
		clearRemoteCount += 1
	}
}

final class Phase6_7TTSTests: XCTestCase {
	func testSentenceSegmentationAbbreviationsUnicodeAndLanguages() {
		// English with abbreviation
		let en = "Dr. Smith went to Chapter 2. There were 42 pages!"
		let enSegs = NovelSpeechSegmenter.segment(text: en)
		XCTAssertEqual(enSegs.count, 2)
		XCTAssertTrue(enSegs[0].text.contains("Dr. Smith"))

		// Indonesian
		let idText = "Pagi itu hujan turun deras. Namun, dia tetap berjalan ke sekolah."
		let idSegs = NovelSpeechSegmenter.segment(text: idText)
		XCTAssertEqual(idSegs.count, 2)

		// Japanese + Unicode
		let jaText = "今日はいい天気です。明日も晴れるでしょう。"
		let jaSegs = NovelSpeechSegmenter.segment(text: jaText)
		XCTAssertEqual(jaSegs.count, 2)

		// Empty & divider
		XCTAssertTrue(NovelSpeechSegmenter.segment(text: "   \n\t ").isEmpty)
		XCTAssertTrue(NovelSpeechSegmenter.segment(text: "———").isEmpty)
	}

	@MainActor
	func testEnginePlaybackCommandsStaleGenerationAndVoiceAvailability() {
		let mockSynth = MockSpeechSynthesizer()
		let mockAudio = MockTTSAudioSessionManager()
		let engine = NovelSpeechEngine(
			preferences: NovelTTSPreferences(voiceIdentifier: "en-default", languageCode: "en", speakingRate: 0.6),
			synthesizer: mockSynth,
			audioSession: mockAudio
		)

		let segments = NovelSpeechSegmenter.segment(text: "First sentence. Second sentence. Third sentence.")
		engine.load(segments: segments, bookTitle: "Test Book", chapterTitle: "Ch 1")

		engine.play()
		XCTAssertEqual(engine.state, .playing)
		XCTAssertEqual(engine.currentSegmentIndex, 0)
		XCTAssertEqual(engine.activeRange, segments[0].nsRange)
		XCTAssertEqual(mockAudio.activatedCount, 1)

		// Stale generation callback must be ignored
		let staleGen = UUID()
		engine.synthesizerDidFinishUtterance(generation: staleGen)
		XCTAssertEqual(engine.currentSegmentIndex, 0)

		// Current generation advances to next sentence
		engine.synthesizerDidFinishUtterance(generation: mockSynth.lastGeneration)
		XCTAssertEqual(engine.currentSegmentIndex, 1)
		XCTAssertEqual(engine.activeRange, segments[1].nsRange)

		engine.pause()
		XCTAssertEqual(engine.state, .paused)

		engine.resume()
		XCTAssertEqual(engine.state, .playing)

		engine.previousSentence()
		XCTAssertEqual(engine.currentSegmentIndex, 0)

		engine.nextSentence()
		XCTAssertEqual(engine.currentSegmentIndex, 1)

		engine.stop()
		XCTAssertEqual(engine.state, .idle)
		XCTAssertNil(engine.activeRange)
		XCTAssertEqual(mockAudio.deactivatedCount, 1)

		// Unavailable voice check
		engine.updatePreferences(NovelTTSPreferences(voiceIdentifier: "missing-voice", languageCode: "xx"))
		XCTAssertFalse(engine.isSelectedVoiceAvailable)
	}

	func testTTSPreferencesDatabaseMigrationAndResolver() async throws {
		let db = try MangaDatabase(storageMode: .inMemory(name: "tts-prefs-\(UUID().uuidString)"))
		try db.write { database in
			try database.execute(
				sql: """
				INSERT INTO manga (manga_id, title, url, public_url, rating, nsfw, cover_url, source, content_type)
				VALUES (50, 'Light Novel', '/ln/50', 'file:///ln/50.epub', 0.0, 0, '', 'LOCAL_EPUB', 'EPUB')
				"""
			)
		}

		let store = GRDBReaderMangaPrefsStore(database: db)
		let override = ReaderMangaPrefsRecord(
			mangaId: 50,
			ttsVoiceIdentifier: "id-default",
			ttsLanguageCode: "id",
			ttsSpeakingRate: 0.75,
			ttsPitchMultiplier: 1.1,
			ttsAutoNextChapter: false,
			ttsAutoScroll: false,
			ttsSentenceHighlighting: true
		)
		try await store.upsert(override)
		let loaded = try await store.find(mangaId: 50)

		let global = GlobalReaderPreferences()
		let resolved = ReaderPreferenceResolver.resolve(global: global, overrides: loaded)
		XCTAssertEqual(resolved.tts.voiceIdentifier, "id-default")
		XCTAssertEqual(resolved.tts.languageCode, "id")
		XCTAssertEqual(resolved.tts.speakingRate, 0.75, accuracy: 0.001)
		XCTAssertFalse(resolved.tts.autoNextChapter)
		XCTAssertFalse(resolved.tts.autoScroll)
		XCTAssertTrue(resolved.isOverridden(.ttsSpeakingRate))
		XCTAssertFalse(resolved.isOverridden(.readerMode))
	}

	@MainActor
	func testInterruptionDoesNotResumeAfterManualPauseOrStop() {
		let mockSynth = MockSpeechSynthesizer()
		let mockAudio = MockTTSAudioSessionManager()
		let engine = NovelSpeechEngine(
			preferences: NovelTTSPreferences(),
			synthesizer: mockSynth,
			audioSession: mockAudio
		)
		let segments = NovelSpeechSegmenter.segment(text: "One. Two. Three.")
		engine.load(segments: segments, bookTitle: "Book", chapterTitle: "Ch 1")

		// 1. Playing -> interrupted -> resumed
		engine.play()
		engine.handleAudioInterruptionBegan()
		XCTAssertEqual(engine.state, .paused)
		engine.handleAudioInterruptionEnded(shouldResume: true)
		XCTAssertEqual(engine.state, .playing)

		// 2. Manual pause -> interrupted -> must NOT auto-resume
		engine.pause()
		XCTAssertEqual(engine.state, .paused)
		engine.handleAudioInterruptionBegan()
		engine.handleAudioInterruptionEnded(shouldResume: true)
		XCTAssertEqual(engine.state, .paused)

		// 3. Stopped -> delayed interruption end -> must NOT auto-play
		engine.stop()
		XCTAssertEqual(engine.state, .idle)
		engine.handleAudioInterruptionEnded(shouldResume: true)
		XCTAssertEqual(engine.state, .idle)
		XCTAssertEqual(mockAudio.clearRemoteCount, 1)
		XCTAssertEqual(mockAudio.bindRemoteCount, 1)
	}

	func testSegmentationTrimmedNSRangeQuotesDatesAndNoPunctuation() {
		let text = "   \"Hello!\" she said on 12.05.2026   "
		let segs = NovelSpeechSegmenter.segment(text: text)
		XCTAssertFalse(segs.isEmpty)
		for seg in segs {
			let nsText = text as NSString
			XCTAssertLessThanOrEqual(seg.nsRange.location + seg.nsRange.length, nsText.length)
			let extracted = nsText.substring(with: seg.nsRange)
			XCTAssertEqual(extracted, seg.text)
		}

		let noPunct = "Text without ending punctuation"
		let noPunctSegs = NovelSpeechSegmenter.segment(text: noPunct)
		XCTAssertEqual(noPunctSegs.count, 1)
		XCTAssertEqual(noPunctSegs[0].text, noPunct)
	}
}

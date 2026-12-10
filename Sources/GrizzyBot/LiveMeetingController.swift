import AppKit
import AVFoundation
import CoreMedia
import Foundation
import GrizzyBotCore
import ScreenCaptureKit
import Speech

/// Opens a call on this Mac and turns what it plays, and what the microphone hears, into a transcript.
///
/// This is not a participant in the call. It records other people, so it asks first for every call, shows
/// that it is listening, recognises speech on the device where the system allows, and stops by itself
/// after `LiveMeetingPolicy.maxDuration`. The words are in `LiveTranscript` (rules and tests in Core);
/// this file is the audio plumbing, which needs a real call and the three permissions to try.
@MainActor
final class LiveMeetingController: LiveMeetingHandling {
    private unowned let store: AppStore
    private var transcript = LiveTranscript()
    private var active: (link: MeetingLink, botId: String, startedAt: Date)?
    private var mic: SpeechStream?
    private var others: SpeechStream?
    private var engine: AVAudioEngine?
    private var capture: SCStream?
    private var captureSink: AudioSink?
    private var limit: Task<Void, Never>?

    init(store: AppStore) { self.store = store }

    var isListening: Bool { active != nil }

    // MARK: - Commands

    func status() -> String {
        guard let active else { return "No call is being listened to." }
        let minutes = Int(Date().timeIntervalSince(active.startedAt) / 60)
        let tail = transcript.tail(400)
        return "Listening to a \(active.link.provider.label) call (\(minutes) min). `/meeting stop` ends it and writes the notes."
            + (tail.isEmpty ? "\n\nNothing transcribed yet." : "\n\nSo far:\n\(tail)")
    }

    func join(_ link: MeetingLink, botId: String) -> String {
        if let active { return "Already listening to a \(active.link.provider.label) call. `/meeting stop` first." }
        guard LiveMeetingPolicy.isOpenable(link) else { return "That link is not an https meeting link, so I won't open it." }

        let words = LiveMeetingPolicy.consentPrompt(provider: link.provider)
        let alert = NSAlert()
        alert.messageText = words.title
        alert.informativeText = words.detail
        alert.addButton(withTitle: "Open and listen")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return "Okay, I won't listen to that call." }

        transcript = LiveTranscript()
        active = (link, botId, Date())
        Task { await self.begin(link: link, botId: botId) }
        return "Opening the \(link.provider.label) call and listening. It may ask for Microphone, Speech Recognition and Screen & System Audio Recording access. `/meeting stop` ends it and writes the notes."
    }

    func stop(botId: String) -> String {
        guard let active else { return "No call is being listened to." }
        let provider = active.link.provider
        let botId = active.botId
        teardown()
        store.finishLiveMeeting(botId: botId, transcript: transcript, provider: provider)
        return transcript.isEmpty ? "Stopped. Nothing was transcribed." : "Stopped. Writing the notes from the transcript."
    }

    // MARK: - Capture

    private func begin(link: MeetingLink, botId: String) async {
        guard await Self.authorizeSpeech() else { return fail("Speech recognition was denied, so I can't transcribe the call.") }
        guard await Self.authorizeMic() else { return fail("Microphone access was denied.") }
        if !CGPreflightScreenCaptureAccess() { _ = CGRequestScreenCaptureAccess() }

        if let url = URL(string: link.url) { NSWorkspace.shared.open(url) }

        let micStream = SpeechStream(speaker: "You") { [weak self] speaker, text, final in
            Task { @MainActor in self?.transcript.update(speaker: speaker, text: text, isFinal: final) }
        }
        let othersStream = SpeechStream(speaker: "Others") { [weak self] speaker, text, final in
            Task { @MainActor in self?.transcript.update(speaker: speaker, text: text, isFinal: final) }
        }
        guard micStream.start() else { return fail("Speech recognition is not available right now.") }
        _ = othersStream.start()
        mic = micStream
        others = othersStream

        let engine = AVAudioEngine()
        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 2048, format: input.outputFormat(forBus: 0)) { @Sendable buffer, _ in micStream.append(buffer) }
        do { try engine.start() } catch { return fail("The microphone could not start: \(error.localizedDescription)") }
        self.engine = engine

        // The call's own audio. Without Screen & System Audio Recording access this fails and the
        // transcript is just the microphone, which is said out loud rather than hidden.
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first else { throw NSError(domain: "LiveMeeting", code: 1, userInfo: [NSLocalizedDescriptionKey: "no display"]) }
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.width = 2; config.height = 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
            let sink = AudioSink { buffer in othersStream.append(buffer) }
            let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: nil)
            try stream.addStreamOutput(sink, type: .audio, sampleHandlerQueue: DispatchQueue(label: "live-meeting-audio"))
            try await stream.startCapture()
            capture = stream
            captureSink = sink
        } catch {
            store.postLiveMeetingNote(botId: botId, "I can hear your microphone but not the call's audio (\(error.localizedDescription)). Allow GrizzyBot under System Settings → Privacy & Security → Screen & System Audio Recording to hear the other people.")
        }

        limit = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(LiveMeetingPolicy.maxDuration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            _ = self?.stop(botId: botId)
        }
    }

    private func fail(_ message: String) {
        guard let active else { return }
        store.postLiveMeetingNote(botId: active.botId, message)
        teardown()
    }

    private func teardown() {
        limit?.cancel(); limit = nil
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop(); engine = nil
        if let capture { Task { try? await capture.stopCapture() } }
        capture = nil; captureSink = nil
        mic?.finish(); others?.finish()
        mic = nil; others = nil
        active = nil
    }

    nonisolated private static func authorizeSpeech() async -> Bool {
        await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
    }

    nonisolated private static func authorizeMic() async -> Bool {
        await withCheckedContinuation { c in AVCaptureDevice.requestAccess(for: .audio) { c.resume(returning: $0) } }
    }
}

/// Receives the call's audio from ScreenCaptureKit and hands it on as PCM.
private final class AudioSink: NSObject, SCStreamOutput, @unchecked Sendable {
    private let handler: @Sendable (AVAudioPCMBuffer) -> Void
    init(_ handler: @escaping @Sendable (AVAudioPCMBuffer) -> Void) { self.handler = handler }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid, let description = sampleBuffer.formatDescription,
              var asbd = description.audioStreamBasicDescription,
              let format = AVAudioFormat(streamDescription: &asbd) else { return }
        let frames = AVAudioFrameCount(sampleBuffer.numSamples)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buffer.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sampleBuffer, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList)
        if status == noErr { handler(buffer) }
    }
}

/// One speaker's live recognition. The system ends a recognition request after about a minute, so a
/// finished or failed one is replaced and the audio keeps flowing into the next.
private final class SpeechStream: @unchecked Sendable {
    private let speaker: String
    private let report: @Sendable (String, String, Bool) -> Void
    private let recognizer = SFSpeechRecognizer()
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var stopped = false

    init(speaker: String, report: @escaping @Sendable (String, String, Bool) -> Void) {
        self.speaker = speaker
        self.report = report
    }

    func start() -> Bool {
        guard let recognizer, recognizer.isAvailable else { return false }
        restart()
        return true
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); let request = self.request; lock.unlock()
        request?.append(buffer)
    }

    func finish() {
        lock.lock(); stopped = true; let request = self.request; let task = self.task; self.request = nil; self.task = nil; lock.unlock()
        request?.endAudio()
        task?.finish()
    }

    private func restart() {
        guard let recognizer else { return }
        let next = SFSpeechAudioBufferRecognitionRequest()
        next.shouldReportPartialResults = true
        // Keep the audio on this Mac wherever the system can recognise speech without a server.
        if recognizer.supportsOnDeviceRecognition { next.requiresOnDeviceRecognition = true }
        lock.lock()
        if stopped { lock.unlock(); return }
        let old = self.task
        request = next
        lock.unlock()
        old?.cancel()
        let started = recognizer.recognitionTask(with: next) { [weak self] result, error in
            guard let self else { return }
            if let result { self.report(self.speaker, result.bestTranscription.formattedString, result.isFinal) }
            if result?.isFinal == true || error != nil { self.restart() }
        }
        lock.lock(); task = started; lock.unlock()
    }
}

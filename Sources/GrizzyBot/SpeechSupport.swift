import AppKit
import AVFoundation
import Foundation
import GrizzyBotCore
import Speech
import UserNotifications

@MainActor
enum ReplySpeaker {
    private static let synth = AVSpeechSynthesizer()
    private static var player: AVAudioPlayer?
    /// The ElevenLabs download that has not started playing yet.
    private static var pending: Task<Void, Never>?

    static func speak(_ text: String, voiceName: String? = nil, apiKey: String? = nil) {
        let cleaned = text
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "#", with: "")
        let clipped = String(cleaned.prefix(4000))
        let key = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        stop()
        if !key.isEmpty {
            pending = Task { await speakElevenLabs(clipped, apiKey: key, voiceName: voiceName) }
            return
        }
        speakMacOS(clipped, voiceName: voiceName)
    }

    private static func speakMacOS(_ text: String, voiceName: String?) {
        let utterance = AVSpeechUtterance(string: text)
        if let voiceName, !voiceName.isEmpty,
           let match = AVSpeechSynthesisVoice.speechVoices().first(where: {
               $0.name.localizedCaseInsensitiveContains(voiceName)
           }) {
            utterance.voice = match
        } else {
            utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        }
        utterance.rate = 0.47
        synth.speak(utterance)
    }

    private static func speakElevenLabs(_ text: String, apiKey: String, voiceName: String?) async {
        do {
            let request = try ElevenLabsTTS.request(text: text, apiKey: apiKey, voiceName: voiceName)
            let (data, response) = try await URLSession.shared.data(for: request)
            // Stopped or replaced while downloading: `pending` is no longer this task.
            guard !Task.isCancelled else { return }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                let body = String(data: data, encoding: .utf8) ?? ""
                throw ElevenLabsError.http(http.statusCode, body)
            }
            let audio = try AVAudioPlayer(data: data)
            player = audio
            audio.prepareToPlay()
            audio.play()
            pending = nil
        } catch {
            guard !Task.isCancelled else { return }
            speakMacOS(text, voiceName: voiceName)
            pending = nil
        }
    }

    /// True while a reply is being fetched or read out (macOS voice or ElevenLabs audio).
    static var isSpeaking: Bool { pending != nil || synth.isSpeaking || player?.isPlaying == true }

    static func stop() {
        pending?.cancel()
        pending = nil
        synth.stopSpeaking(at: .immediate)
        player?.stop()
    }
}

@MainActor
enum FinishNotifier {
    static let approvalCategory = "grizzybot.approval"

    static func requestAccess() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let actions = [
            UNNotificationAction(identifier: "allow", title: "Allow", options: []),
            UNNotificationAction(identifier: "always", title: "Always allow", options: []),
            UNNotificationAction(identifier: "deny", title: "Deny", options: [.destructive]),
        ]
        center.setNotificationCategories([
            UNNotificationCategory(identifier: approvalCategory, actions: actions, intentIdentifiers: [], options: [])
        ])
    }

    static func notify(bot: String, text: String) {
        let content = UNMutableNotificationContent()
        content.title = bot
        content.body = String(text.prefix(180))
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    /// An approval the bot is waiting on, with buttons that answer it without opening the app.
    static func notifyApproval(botId: String, bot: String, tool: String, detail: String) {
        let content = UNMutableNotificationContent()
        content.title = "\(bot) is waiting for you"
        content.body = "\(tool): \(String(detail.prefix(140)))"
        content.sound = .default
        content.categoryIdentifier = approvalCategory
        content.userInfo = ["botId": botId]
        content.interruptionLevel = .timeSensitive
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "approval-\(botId)", content: content, trigger: nil)
        )
    }
}

/// Turns a tap on a notification button into an answer in the store.
@MainActor
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    private let store: AppStore

    init(store: AppStore) {
        self.store = store
        super.init()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let action = response.actionIdentifier
        guard let botId = response.notification.request.content.userInfo["botId"] as? String else { return }
        await MainActor.run {
            switch action {
            case "allow": store.answerPendingApproval(botId: botId, decision: .allow)
            case "always": store.answerPendingApproval(botId: botId, decision: .alwaysAllow)
            case "deny": store.answerPendingApproval(botId: botId, decision: .deny)
            default:
                store.selectBot(botId)
                store.showChat()
                NSApplication.shared.activate(ignoringOtherApps: true)
            }
        }
    }

    /// Show approval banners even while the app is frontmost on another bot.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@MainActor
@Observable
final class DictationSession {
    var isListening = false
    var transcript = ""
    var error: String?
    /// Whisper is recording nothing live: the text arrives through `onText` after `stop()`.
    var isTranscribing = false
    /// Only the chat's dictation button opts in. Voice calls need Apple's live transcript.
    @ObservationIgnored var allowsWhisper = false
    @ObservationIgnored var onText: ((String) -> Void)?

    @ObservationIgnored private let whisper = WhisperRecorder()
    var isRecordingWhisper: Bool { whisper.isRecording }

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let recognizer = SFSpeechRecognizer()

    func start() {
        error = nil
        transcript = ""
        if allowsWhisper, WhisperPreferences.usesWhisper {
            Task {
                if let message = await whisper.start() {
                    error = message
                } else {
                    isListening = true
                }
            }
            return
        }
        Task {
            let speech = await Self.authorizeSpeech()
            guard speech else {
                error = "Speech recognition was denied."
                return
            }
            let mic = await Self.authorizeMic()
            guard mic else {
                error = "Microphone access was denied."
                return
            }
            begin()
        }
    }

    func stop() -> String {
        isListening = false
        if whisper.isRecording {
            isTranscribing = true
            Task {
                do {
                    let text = try await whisper.finish()
                    if !text.isEmpty { onText?(text) }
                } catch {
                    self.error = "Whisper could not transcribe that: \(error.localizedDescription)"
                }
                isTranscribing = false
            }
            return ""
        }
        engine.inputNode.removeTap(onBus: 0)
        if engine.isRunning { engine.stop() }
        request?.endAudio()
        task?.finish()
        task = nil
        request = nil
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        transcript = ""
        return text
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable else {
            error = "Speech recognition is not available."
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        // The system calls these handlers on background threads. Without `@Sendable` they inherit
        // this class's main-actor isolation and the runtime check traps.
        nonisolated(unsafe) let sink = request
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in
            sink.append(buffer)
        }
        do {
            try engine.start()
        } catch {
            self.error = error.localizedDescription
            return
        }
        isListening = true
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let failure = error?.localizedDescription
            Task { @MainActor in
                if let text {
                    self?.transcript = text
                }
                if let failure, self?.isListening == true {
                    self?.error = failure
                    _ = self?.stop()
                }
            }
        }
    }

    nonisolated private static func authorizeSpeech() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    nonisolated private static func authorizeMic() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}

import Foundation

/// Listening to a call as it happens, on this Mac.
///
/// GrizzyBot cannot sit in a call as a participant: it has no computer of its own to do that. What it
/// can do is open the call on this Mac and transcribe the audio this Mac plays and records, so the
/// notes are ready when the call ends. That is recording other people, so it only starts when the
/// person says so for this call, says so on screen, and keeps the audio on the device.
public enum LiveMeetingCommand: Equatable, Sendable {
    /// `/meeting join <link>`
    case join(MeetingLink)
    /// `/meeting stop`
    case stop
    /// `/meeting status`
    case status
    /// Anything else: a transcript or a path, handled as before.
    case notes(String)
    /// `/meeting join` with nothing usable after it.
    case joinNeedsLink

    public static func parse(_ argument: String) -> LiveMeetingCommand {
        let text = argument.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        if lower == "stop" || lower == "end" { return .stop }
        if lower == "status" { return .status }
        if lower == "join" || lower.hasPrefix("join ") || lower.hasPrefix("join\n") {
            let rest = String(text.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard let link = MeetingLink.detect(in: rest) else { return .joinNeedsLink }
            return .join(link)
        }
        return .notes(text)
    }
}

/// What a call said so far, as "Speaker: words" lines that `MeetingTranscript` and the notes tool
/// already understand. A recogniser sends the same sentence again and again as it firms up, so a
/// segment replaces the one before it until it is marked final.
public struct LiveTranscript: Sendable, Equatable {
    public struct Line: Sendable, Equatable {
        public var speaker: String
        public var text: String
        public var isFinal: Bool
    }

    public static let maxCharacters = 2_000_000
    public private(set) var lines: [Line] = []
    private var characters = 0

    public init() {}

    public var isEmpty: Bool { lines.isEmpty }

    /// Add what `speaker` is saying. While their last line is still open it is replaced; once final, the
    /// next segment starts a new line, or extends it if the same person goes on.
    public mutating func update(speaker: String, text: String, isFinal: Bool) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, characters < Self.maxCharacters else { return }
        if let last = lines.last, last.speaker == speaker, !last.isFinal {
            characters += cleaned.count - last.text.count
            lines[lines.count - 1] = Line(speaker: speaker, text: cleaned, isFinal: isFinal)
        } else {
            characters += cleaned.count
            lines.append(Line(speaker: speaker, text: cleaned, isFinal: isFinal))
        }
    }

    /// The transcript, with a speaker's consecutive lines joined into one.
    public func rendered() -> String {
        var merged: [(speaker: String, text: String)] = []
        for line in lines {
            if let last = merged.last, last.speaker == line.speaker {
                merged[merged.count - 1].text += " " + line.text
            } else {
                merged.append((line.speaker, line.text))
            }
        }
        return merged.map { "\($0.speaker): \($0.text)" }.joined(separator: "\n")
    }

    /// The last `count` characters, for a "so far" glance during the call.
    public func tail(_ count: Int = 600) -> String {
        let text = rendered()
        return text.count <= count ? text : "…" + String(text.suffix(count))
    }
}

/// The words the app shows before it listens, and the limits on how long it does.
public enum LiveMeetingPolicy {
    /// A call that runs past this is stopped, so a forgotten one does not record all night.
    public static let maxDuration: TimeInterval = 3 * 3600

    public static func consentPrompt(provider: MeetingProvider) -> (title: String, detail: String) {
        (
            "Listen to this \(provider.label) call?",
            "GrizzyBot will open the call on this Mac and transcribe the audio it plays and your microphone, "
                + "turning it into notes when you stop. The speech is recognised on this Mac where it can be and is not sent anywhere by this feature. "
                + "You are recording other people: tell the participants, and check that you are allowed to."
        )
    }

    /// Only a recognised meeting link is opened, and only over https.
    public static func isOpenable(_ link: MeetingLink) -> Bool {
        guard let url = URL(string: link.url), url.scheme?.lowercased() == "https" else { return false }
        return url.host?.isEmpty == false
    }
}

/// What the app layer does for `/meeting join`, `/meeting stop` and `/meeting status`. The store only
/// parses the command; opening a call, asking for permission and capturing audio belong to the app.
@MainActor
public protocol LiveMeetingHandling: AnyObject {
    /// Ask the person, open the call and start listening. Returns what to tell them.
    func join(_ link: MeetingLink, botId: String) -> String
    /// Stop listening. The transcript so far goes to `store.finishLiveMeeting`. Returns what to tell them.
    func stop(botId: String) -> String
    func status() -> String
}

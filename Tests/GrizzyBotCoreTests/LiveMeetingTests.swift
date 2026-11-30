import Foundation
import GrizzyBotCore
import Testing

@Suite("Live meeting")
struct LiveMeetingTests {
    @Test("/meeting join, stop and status are told apart from a transcript")
    func parsing() {
        guard case .join(let link) = LiveMeetingCommand.parse("join https://meet.google.com/abc-defg-hij?authuser=1") else { Issue.record("not a join"); return }
        #expect(link.provider == .googleMeet)
        #expect(LiveMeetingCommand.parse("stop") == .stop)
        #expect(LiveMeetingCommand.parse("  END ") == .stop)
        #expect(LiveMeetingCommand.parse("status") == .status)
        #expect(LiveMeetingCommand.parse("join") == .joinNeedsLink)
        #expect(LiveMeetingCommand.parse("join the call please") == .joinNeedsLink)
        #expect(LiveMeetingCommand.parse("Alice: hello\nBob: hi") == .notes("Alice: hello\nBob: hi"))
        #expect(LiveMeetingCommand.parse("meetings/transcript.txt") == .notes("meetings/transcript.txt"))
        // A transcript that merely starts with the word is still a transcript.
        #expect(LiveMeetingCommand.parse("joining late: Alice: hi") == .notes("joining late: Alice: hi"))
    }

    @Test("a recogniser's repeated partials replace each other until final")
    func partialsReplace() {
        var t = LiveTranscript()
        t.update(speaker: "Others", text: "let's", isFinal: false)
        t.update(speaker: "Others", text: "let's ship", isFinal: false)
        t.update(speaker: "Others", text: "let's ship it friday", isFinal: true)
        #expect(t.lines.count == 1)
        #expect(t.rendered() == "Others: let's ship it friday")
    }

    @Test("a final line is kept, the same speaker's next sentence joins it, and speakers alternate")
    func rendering() {
        var t = LiveTranscript()
        t.update(speaker: "You", text: "Morning everyone.", isFinal: true)
        t.update(speaker: "You", text: "Shall we start?", isFinal: true)
        t.update(speaker: "Others", text: "Yes please.", isFinal: true)
        t.update(speaker: "You", text: "Great.", isFinal: false)
        #expect(t.rendered() == "You: Morning everyone. Shall we start?\nOthers: Yes please.\nYou: Great.")
    }

    @Test("blank text is ignored and the transcript is bounded")
    func bounds() {
        var t = LiveTranscript()
        t.update(speaker: "You", text: "   ", isFinal: true)
        #expect(t.isEmpty)
        let big = String(repeating: "x", count: 500_000)
        for _ in 0..<10 { t.update(speaker: "Others", text: big, isFinal: true) }
        #expect(t.rendered().count < LiveTranscript.maxCharacters + 600_000)
        #expect(t.lines.count < 10, "stops growing once the cap is reached")
    }

    @Test("the rendered transcript is what the notes pipeline already reads")
    func readsAsAMeetingTranscript() {
        var t = LiveTranscript()
        t.update(speaker: "You", text: "We decided to ship.", isFinal: true)
        t.update(speaker: "Others", text: "I will write the notes.", isFinal: true)
        let cleaned = MeetingTranscript.clean(t.rendered())
        #expect(cleaned.contains("You: We decided to ship."))
        #expect(cleaned.contains("Others: I will write the notes."))
    }

    @Test("tail shows the end of a long call")
    func tail() {
        var t = LiveTranscript()
        t.update(speaker: "Others", text: String(repeating: "a", count: 2_000) + "THE END", isFinal: true)
        #expect(t.tail(50).hasSuffix("THE END"))
        #expect(t.tail(50).hasPrefix("…"))
    }

    @Test("only https meeting links are opened, and the prompt says it is recording people")
    func policy() throws {
        let https = try #require(MeetingLink.detect(in: "https://meet.jit.si/standup"))
        #expect(LiveMeetingPolicy.isOpenable(https))
        let plain = MeetingLink(provider: .jitsi, url: "http://meet.jit.si/standup")
        #expect(!LiveMeetingPolicy.isOpenable(plain))
        #expect(!LiveMeetingPolicy.isOpenable(MeetingLink(provider: .zoom, url: "javascript:alert(1)")))
        let prompt = LiveMeetingPolicy.consentPrompt(provider: .zoom)
        #expect(prompt.detail.lowercased().contains("recording other people"))
        #expect(LiveMeetingPolicy.maxDuration == 3 * 3600)
    }

    @Test("a link on its own now points at /meeting join")
    func explanation() throws {
        let link = try #require(MeetingLink.detect(in: "https://meet.google.com/abc-defg-hij"))
        #expect(link.explanation.contains("/meeting join"))
    }
}

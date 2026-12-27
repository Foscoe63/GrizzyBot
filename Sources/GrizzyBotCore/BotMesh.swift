import Foundation

// MARK: - Avatar critters

/// The bundled critter pictures a bot can wear, numbered from 1.
public enum BotCritter {
    public static let all = Array(1...16)

    public static func resourceName(_ number: Int) -> String { String(format: "critter%02d", number) }

    /// The bot's chosen critter, or one picked from its id that stays the same between launches.
    public static func resolve(_ chosen: Int?, botId: String) -> Int {
        if let chosen, all.contains(chosen) { return chosen }
        // Not `hashValue`: Swift seeds it afresh on every launch.
        let hash = botId.utf8.reduce(UInt64(5381)) { $0 &* 33 &+ UInt64($1) }
        return all[Int(hash % UInt64(all.count))]
    }
}

// MARK: - Bot Chat log

/// One bot-to-bot handoff made with `message_bot`, kept so the traffic between
/// bots is visible in one place instead of only in the receiving bot's thread.
public struct BotChatEntry: Codable, Sendable, Hashable, Identifiable {
    public enum Outcome: String, Codable, Sendable {
        case sent
        case answered
        case needsUser
        case failed
        /// Waiting for the other bot to be free; not yet sent.
        case queued
    }

    public var id: String
    public var fromBotId: String
    public var toBotId: String
    public var text: String
    public var reply: String?
    public var outcome: Outcome
    public var createdAt: Date
    /// Set once the sender has been told how this handoff ended (in-turn reply
    /// or a delivered report), so it is never reported twice.
    public var reportedAt: Date?

    public init(
        id: String = Ids.new(),
        fromBotId: String,
        toBotId: String,
        text: String,
        reply: String? = nil,
        outcome: Outcome = .sent,
        createdAt: Date = .now
    ) {
        self.id = id
        self.fromBotId = fromBotId
        self.toBotId = toBotId
        self.text = text
        self.reply = reply
        self.outcome = outcome
        self.createdAt = createdAt
    }

    /// The log is a convenience view, not a transcript; cap it so it can't grow
    /// without bound in the workspace file.
    public static let retentionLimit = 500
}

// MARK: - Room @mentions

public enum GroupMentions {
    /// Most bot turns a single user message may trigger in a room, counting
    /// bots pulled in by another bot's reply.
    public static let maxTurns = 6

    public struct Parsed: Sendable, Equatable {
        /// `@everyone` / `@all` appeared.
        public var everyone: Bool
        /// Member bot ids in order of first mention.
        public var botIds: [String]
    }

    /// True when a member's whole reply is the `[PASS]` marker: it has nothing to add, or the message
    /// was for someone else. Tolerates case, surrounding whitespace and a trailing full stop, but not
    /// extra words, so a real answer that merely mentions "[PASS]" is never swallowed.
    public static func isPass(_ reply: String) -> Bool {
        var t = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        // Room replies are stored as "**Name:** text"; the marker is what follows.
        if t.hasPrefix("**"), let close = t.range(of: ":**") {
            t = String(t[close.upperBound...])
        }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return t.caseInsensitiveCompare("[PASS]") == .orderedSame
    }

    /// Resolves `@name` handles against room members. A handle matches a bot's
    /// name case-insensitively, with or without spaces, hyphens and underscores
    /// (`@ResearchBot`, `@research-bot`); trailing punctuation is ignored.
    public static func parse(_ text: String, members: [Bot]) -> Parsed {
        var handles: [String: String] = [:]
        for bot in members {
            let name = bot.name.lowercased()
            for form in [name, collapse(name), name.split(separator: " ").first.map(String.init) ?? ""]
            where !form.isEmpty && handles[form] == nil {
                handles[form] = bot.id
            }
        }

        var everyone = false
        var ids: [String] = []
        for handle in extractHandles(text) {
            if handle == "everyone" || handle == "all" {
                everyone = true
            } else if let id = handles[handle] ?? handles[collapse(handle)], !ids.contains(id) {
                ids.append(id)
            }
        }
        return Parsed(everyone: everyone, botIds: ids)
    }

    /// Who answers a user message: everyone on `@everyone`, else the mentioned
    /// members, else nil so the caller applies the room's default responder.
    public static func responders(for text: String, members: [Bot]) -> [String]? {
        let parsed = parse(text, members: members)
        if parsed.everyone { return members.map(\.id) }
        return parsed.botIds.isEmpty ? nil : parsed.botIds
    }

    private static func collapse(_ s: String) -> String {
        s.filter { !" -_.".contains($0) }
    }

    private static func extractHandles(_ text: String) -> [String] {
        var handles: [String] = []
        var current: String?
        var previous: Character = " "
        for ch in text {
            if let h = current {
                if ch.isLetter || ch.isNumber || ch == "_" || ch == "-" || ch == "." {
                    current = h + String(ch).lowercased()
                    previous = ch
                    continue
                }
                handles.append(h.trimmingCharacters(in: CharacterSet(charactersIn: "._-")))
                current = nil
            }
            // An "@" starts a handle only at a word boundary, so emails don't match.
            if ch == "@", previous.isWhitespace || "([{\"'".contains(previous) {
                current = ""
            }
            previous = ch
        }
        if let h = current { handles.append(h.trimmingCharacters(in: CharacterSet(charactersIn: "._-"))) }
        return handles.filter { !$0.isEmpty }
    }
}

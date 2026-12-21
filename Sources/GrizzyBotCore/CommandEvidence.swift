import Foundation

/// Record of one tool/command run, used to tell "the model guessed" from "the command ran".
public struct CommandEvidence: Sendable, Equatable {
    public var tool: String
    public var cwd: String
    public var exitCode: Int
    public var output: String
    public var at: Date
    /// Set once a later file/shell mutation may have changed what this evidence observed.
    public var invalidated: Bool

    public init(tool: String, cwd: String, exitCode: Int, output: String, at: Date, invalidated: Bool = false) {
        self.tool = tool
        self.cwd = cwd
        self.exitCode = exitCode
        self.output = output
        self.at = at
        self.invalidated = invalidated
    }
}

public struct UserInterruptedError: Error {}

/// Latest evidence per tool. Mutating calls invalidate everything recorded before them.
public final class CommandEvidenceStore: @unchecked Sendable {
    public static let shared = CommandEvidenceStore()
    private let lock = NSLock()
    private var byTool: [String: CommandEvidence] = [:]

    public init() {}

    public static func isValid(_ evidence: CommandEvidence) -> Bool { !evidence.invalidated }

    public func record(_ evidence: CommandEvidence) {
        lock.lock(); defer { lock.unlock() }
        byTool[evidence.tool] = evidence
    }

    public func invalidate() {
        lock.lock(); defer { lock.unlock() }
        for key in byTool.keys { byTool[key]?.invalidated = true }
    }

    public func evidence(forTool tool: String) -> CommandEvidence? {
        lock.lock(); defer { lock.unlock() }
        return byTool[tool]
    }
}

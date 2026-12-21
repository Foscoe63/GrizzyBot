import Foundation
import Testing
@testable import GrizzyBotCore

@Suite("FileVersionGuard")
struct FileVersionGuardTests {
    private func tempFile(_ text: String) throws -> String {
        let path = NSTemporaryDirectory() + "fvg-\(UUID().uuidString).txt"
        try text.write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    @Test("write allowed when the file is unchanged since the read")
    func allowsUnchanged() throws {
        let path = try tempFile("a")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let guardian = FileVersionGuard()
        let v = FileVersionGuard.currentVersion(atPath: path)
        guardian.noteRead(path: path, version: v)
        #expect(guardian.canWrite(path: path, expectedVersion: guardian.readVersion(for: path)))
    }

    @Test("write refused when the file changed after the read")
    func refusesStale() throws {
        let path = try tempFile("a")
        defer { try? FileManager.default.removeItem(atPath: path) }
        let guardian = FileVersionGuard()
        guardian.noteRead(path: path, version: FileVersionGuard.currentVersion(atPath: path))
        try "b".write(toFile: path, atomically: true, encoding: .utf8)
        #expect(!guardian.canWrite(path: path, expectedVersion: guardian.readVersion(for: path)))
    }

    @Test("a file never read is not tracked; a read file is")
    func hasRead() {
        let guardian = FileVersionGuard()
        #expect(!guardian.hasRead(path: "bot|a.md"))
        guardian.noteRead(path: "bot|a.md", version: nil)
        #expect(guardian.hasRead(path: "bot|a.md"))
        #expect(guardian.readVersion(for: "bot|a.md") == nil)
    }
}

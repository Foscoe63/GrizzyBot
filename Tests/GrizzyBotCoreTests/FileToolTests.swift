import AppKit
import CoreText
import Foundation
@testable import GrizzyBotCore
import Testing

private func tempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("grizzy-filetools-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Suite("Targeted file edits")
struct TextReplacementTests {
    @Test("only the named passage changes")
    func exact() throws {
        let out = try TextReplacement.apply(to: "a\nTitle: Draft\nb\n", oldText: "Draft", newText: "Final")
        #expect(out.content == "a\nTitle: Final\nb\n")
        #expect(out.count == 1)
    }

    @Test("an ambiguous passage is refused unless replace_all is set")
    func ambiguous() throws {
        #expect(throws: BotHomeError.self) { try TextReplacement.apply(to: "x x", oldText: "x", newText: "y") }
        #expect(try TextReplacement.apply(to: "x x", oldText: "x", newText: "y", replaceAll: true).content == "y y")
    }

    @Test("wrong indentation still matches and the file's indentation is kept")
    func indentation() throws {
        let file = "struct A {\n    func f() {\n        one()\n    }\n}\n"
        let out = try TextReplacement.apply(
            to: file, oldText: "func f() {\n    one()\n}\n", newText: "func f() {\n    two()\n}\n")
        #expect(out.content == "struct A {\n    func f() {\n        two()\n    }\n}\n")
    }

    @Test("CRLF line endings survive")
    func crlf() throws {
        let out = try TextReplacement.apply(to: "a\r\nb\r\nc\r\n", oldText: "a\nb", newText: "a\nB")
        #expect(out.content == "a\r\nB\r\nc\r\n")
    }

    @Test("a passage that isn't there is an error")
    func missing() {
        #expect(throws: BotHomeError.self) { try TextReplacement.apply(to: "abc", oldText: "zzz", newText: "y") }
    }

    @Test("appending to a file that isn't text does not erase it")
    func appendBinary() throws {
        let root = try tempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("blob.bin")
        let bytes = Data([0xFF, 0xFE, 0x00, 0xC3])
        try bytes.write(to: file)
        #expect(throws: (any Error).self) {
            try BotHomeStore(root: root).editFlexible(botId: "bot-1", path: file.path, content: "x", mode: .append)
        }
        #expect(try Data(contentsOf: file) == bytes)
    }
}

@Suite("Document text")
struct DocumentTextTests {
    @Test("reads a Word document")
    func docx() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let text = NSAttributedString(string: "Quarterly figures\nRevenue rose.")
        let data = try text.data(
            from: NSRange(location: 0, length: text.length),
            documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
        let file = dir.appendingPathComponent("report.docx")
        try data.write(to: file)
        #expect(try DocumentText.extract(from: file).contains("Revenue rose."))
    }

    @Test("reads a PDF page by page")
    func pdf() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("memo.pdf")
        var box = CGRect(x: 0, y: 0, width: 300, height: 300)
        let context = try #require(CGContext(file as CFURL, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.textPosition = CGPoint(x: 20, y: 150)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "Hello from the memo")), context)
        context.endPDFPage()
        context.closePDF()
        let text = try DocumentText.extract(from: file)
        #expect(text.contains("[Page 1 of 1]"))
        #expect(text.contains("Hello from the memo"))
    }

    @Test("a damaged document is an error, not empty text")
    func damaged() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("bad.pdf")
        try Data("not a pdf".utf8).write(to: file)
        #expect(throws: DocumentText.Failure.unreadable) { try DocumentText.extract(from: file) }
    }
}

@Suite("Syntax check")
struct SyntaxCheckTests {
    private func problem(_ name: String, _ body: String) async throws -> String? {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent(name)
        try Data(body.utf8).write(to: file)
        return await SyntaxCheck.problem(in: file)
    }

    @Test("broken files are reported and good ones are silent", arguments: [
        ("a.json", "{\"a\": 1}", "{\"a\": }"),
        ("a.sh", "echo hi\n", "if true; then\n"),
        ("a.swift", "let a = 1\n", "func f( {\n"),
        ("a.py", "a = 1\n", "def f(:\n"),
    ])
    func languages(name: String, good: String, bad: String) async throws {
        #expect(try await problem(name, good) == nil)
        #expect(try await problem(name, bad) != nil)
    }

    @Test("TypeScript parse errors are reported; valid TypeScript Node can't strip is not")
    func typeScript() async throws {
        // The check needs Node 22.13 or later, which not every machine has.
        guard try await problem("probe.ts", "function f( {\n") != nil else { return }
        #expect(try await problem("a.ts", "const a: number = 1\nexport default a\n") == nil)
        #expect(try await problem("b.ts", "enum E { A }\nclass C { constructor(private y: string) {} }\n") == nil)
        #expect(try await problem("c.ts", "enum E { A }\nfunction f(a: number {\n") != nil)
    }

    @Test("unlisted types and JSON-with-comments files are skipped")
    func skipped() async throws {
        #expect(try await problem("a.txt", "{{{") == nil)
        #expect(try await problem("tsconfig.json", "// c\n{}") == nil)
    }
}

@Suite("File tools end to end")
@MainActor
struct FileToolStoreTests {
    private func run(_ store: AppStore, _ botId: String, _ name: String, _ args: [String: String]) async throws -> String {
        let json = String(decoding: try JSONEncoder().encode(args), as: UTF8.self)
        return await store.executeAgentTool(
            name: name, argumentsJSON: json, botId: botId, depth: 0,
            endpoint: ModelEndpoint(provider: "openai", model: "test", baseURL: "http://localhost", apiKey: "k"),
            client: QueueChatClient([])
        ).output
    }

    @Test("edit_file patches in place and never blanks a file")
    func edit() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = AppStore(dataDirectory: dir, delayScale: 0.01)
        #expect(store.signUp(name: "A", email: "ft@b.com", password: "password1") == nil)
        store.appConfig.enableFolderWatchers = false
        let botId = store.createBot(name: "Editor", title: "files").id

        _ = try await run(store, botId, "write_file", ["path": "notes/d.json", "content": "{\"title\": \"Draft\", \"n\": 1}"])
        _ = try await run(store, botId, "edit_file", ["path": "notes/d.json", "old_text": "Draft", "new_text": "Final"])
        #expect(try store.botHome.read(botId: botId, path: "notes/d.json") == "{\"title\": \"Final\", \"n\": 1}")

        let empty = try await run(store, botId, "edit_file", ["path": "notes/d.json"])
        #expect(empty.contains("Nothing changed"))
        #expect(try store.botHome.read(botId: botId, path: "notes/d.json").contains("Final"))

        let source = "    indented\n\ntrailing\n\n"
        _ = try await run(store, botId, "write_file", ["path": "notes/w.txt", "content": source])
        #expect(try store.botHome.read(botId: botId, path: "notes/w.txt") == source)
        let missing = try await run(store, botId, "write_file", ["path": "notes/w.txt"])
        #expect(missing.contains("Nothing written"))
        #expect(try store.botHome.read(botId: botId, path: "notes/w.txt") == source)

        _ = try await run(store, botId, "write_file", ["path": "notes/w.txt", "content": ""])
        #expect(try store.botHome.read(botId: botId, path: "notes/w.txt") == "")
        _ = try await run(store, botId, "write_file", ["path": "notes/new-empty.txt", "content": ""])
        #expect(try store.botHome.read(botId: botId, path: "notes/new-empty.txt") == "")

        let broken = try await run(store, botId, "edit_file", ["path": "notes/d.json", "old_text": "1}", "new_text": "}"])
        #expect(broken.contains("Syntax check failed"))
    }
}

import Foundation

/// Parses a file the bot just wrote, so a broken edit is reported in the same tool result.
///
/// Nothing is executed: every checker only parses. A language whose checker isn't installed is
/// skipped silently, as is any file type not listed here.
public enum SyntaxCheck {
    static let maxFileBytes = 1_048_576
    static let timeout: TimeInterval = 10

    /// A short description of what fails to parse, or nil when the file is fine or can't be checked.
    public static func problem(in url: URL) async -> String? {
        await Task.detached { check(url) }.value
    }

    private static func check(_ url: URL) -> String? {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size > 0, size <= maxFileBytes, let data = try? Data(contentsOf: url) else { return nil }
        let path = url.path
        switch url.pathExtension.lowercased() {
        case "json":
            // These are JSON with comments by convention, which the strict parser rejects.
            let name = url.lastPathComponent.lowercased()
            if name.hasPrefix("tsconfig") || name.hasPrefix("jsconfig") || path.contains("/.vscode/") { return nil }
            do { _ = try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed); return nil }
            catch { return (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String ?? error.localizedDescription }
        case "plist":
            do { _ = try PropertyListSerialization.propertyList(from: data, format: nil); return nil }
            catch { return (error as NSError).userInfo[NSDebugDescriptionErrorKey] as? String ?? error.localizedDescription }
        case "swift":
            return run(developerTool("swiftc"), ["-parse", path])
        case "py":
            let parse = "import sys; compile(open(sys.argv[1], 'rb').read(), sys.argv[1], 'exec')"
            return run(firstExecutable(homebrew("python3")) ?? developerTool("python3"), ["-I", "-c", parse, path])
        case "js", "mjs", "cjs":
            let output = run(firstExecutable(homebrew("node")), ["--check", path])
            // JSX and ES modules in a plain .js file are valid in a bundled project.
            let bundlerOnly = ["Unexpected token '<'", "Cannot use import statement", "Unexpected token 'export'"]
            if let output, url.pathExtension.lowercased() == "js", bundlerOnly.contains(where: output.contains) { return nil }
            return output
        case "ts", "mts", "cts":
            // Node's type stripper only parses. Bun's transpiler is not used: it runs macro imports.
            // Valid TypeScript that Node can't strip (enums, namespaces) has a different error code
            // and passes. `.tsx` is not supported by Node, so it isn't checked.
            let parse = """
            const { stripTypeScriptTypes } = require("node:module");
            const source = require("node:fs").readFileSync(process.argv[1], "utf8");
            try { stripTypeScriptTypes?.(source); } catch (error) {
              if (error.code === "ERR_INVALID_TYPESCRIPT_SYNTAX") { console.error(error.message); process.exit(1); }
            }
            """
            return run(firstExecutable(homebrew("node")), ["--no-warnings", "-e", parse, path])
        case "sh", "bash":
            // A zsh script named .sh would fail bash's parser for no fault of the edit.
            if String(decoding: data.prefix(80), as: UTF8.self).hasPrefix("#!") &&
                String(decoding: data.prefix(80), as: UTF8.self).components(separatedBy: "\n")[0].contains("zsh") {
                return run("/bin/zsh", ["-f", "-n", path])
            }
            return run("/bin/bash", ["-n", path])
        case "zsh":
            return run("/bin/zsh", ["-f", "-n", path])
        default:
            return nil
        }
    }

    private static func homebrew(_ name: String) -> [String] {
        ["/opt/homebrew/bin/\(name)", "/usr/local/bin/\(name)"]
    }

    /// The real binary inside Xcode or the command line tools. The `/usr/bin` stubs are avoided
    /// because on a Mac without the tools they open an install dialog.
    private static func developerTool(_ name: String) -> String? {
        let selected = try? FileManager.default.destinationOfSymbolicLink(atPath: "/var/db/xcode_select_link")
        let roots = [selected, "/Applications/Xcode.app/Contents/Developer", "/Library/Developer/CommandLineTools"]
        return firstExecutable(roots.compactMap { $0 }.flatMap {
            ["\($0)/Toolchains/XcodeDefault.xctoolchain/usr/bin/\(name)", "\($0)/usr/bin/\(name)"]
        })
    }

    private static func firstExecutable(_ paths: [String]) -> String? {
        paths.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func run(_ tool: String?, _ arguments: [String]) -> String? {
        guard let tool else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        // A bare environment, so NODE_OPTIONS and friends can't change what a parse does.
        process.environment = ["PATH": "/usr/bin:/bin", "TMPDIR": NSTemporaryDirectory()]
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        let pipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = pipe
        do { try process.run() } catch { return nil }
        let killer = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        killer.cancel()
        // A timeout or crash says nothing about the file.
        guard process.terminationReason == .exit, process.terminationStatus != 0 else { return nil }
        let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? nil : String(message.prefix(1_500))
    }
}

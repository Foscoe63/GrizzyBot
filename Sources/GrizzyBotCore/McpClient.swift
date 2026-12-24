import Foundation
import ImageIO

// MARK: - Errors

public enum McpError: Error, LocalizedError, Sendable {
    case invalidConfiguration(String)
    case launchFailed(String)
    case transport(String)
    case protocolError(String)
    case remote(code: Int, message: String)
    case timeout
    case noTools
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let s): return s
        case .launchFailed(let s): return "Failed to launch MCP server: \(s)"
        case .transport(let s): return s
        case .protocolError(let s): return s
        case .remote(let code, let message): return "MCP error \(code): \(message)"
        case .timeout: return "MCP request timed out"
        case .noTools: return "MCP server exposed no tools"
        case .cancelled: return "MCP call cancelled"
        }
    }
}

// MARK: - Wire types

public struct McpToolInfo: Sendable, Hashable {
    public var name: String
    public var description: String
    public var inputSchema: [String: AnyCodableMCP]
    /// `annotations.readOnlyHint` / `destructiveHint` from tools/list. Nil when the server didn't say.
    public var readOnlyHint: Bool?
    public var destructiveHint: Bool?

    public init(
        name: String,
        description: String = "",
        inputSchema: [String: AnyCodableMCP] = [:],
        readOnlyHint: Bool? = nil,
        destructiveHint: Bool? = nil
    ) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
        self.readOnlyHint = readOnlyHint
        self.destructiveHint = destructiveHint
    }
}

/// An image a tool returned, still base64 in the server's own format.
public struct McpImagePart: Sendable, Hashable {
    public var base64: String
    public var mimeType: String

    public init(base64: String, mimeType: String) {
        self.base64 = base64
        self.mimeType = mimeType
    }
}

/// A tools/call result with its content blocks sorted into text and media.
public struct McpToolOutput: Sendable {
    public var text: String
    public var isError: Bool
    public var images: [McpImagePart]

    public init(text: String, isError: Bool = false, images: [McpImagePart] = []) {
        self.text = text
        self.isError = isError
        self.images = images
    }
}

public struct McpCallResult: Sendable {
    public var toolName: String
    public var text: String
    public var isError: Bool
    public var listedTools: [McpToolInfo]
    public var images: [McpImagePart]

    public init(
        toolName: String,
        text: String,
        isError: Bool = false,
        listedTools: [McpToolInfo] = [],
        images: [McpImagePart] = []
    ) {
        self.toolName = toolName
        self.text = text
        self.isError = isError
        self.listedTools = listedTools
        self.images = images
    }
}

/// Minimal JSON-compatible box for MCP schemas/arguments.
// @unchecked Sendable: holds only immutable JSON values (nil, Bool, numbers, String, arrays, dictionaries) that are never mutated after decoding.
public struct AnyCodableMCP: Codable, @unchecked Sendable, Hashable {
    public let value: Any

    public init(_ value: Any) { self.value = value }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { value = NSNull(); return }
        if let b = try? c.decode(Bool.self) { value = b; return }
        if let i = try? c.decode(Int.self) { value = i; return }
        if let d = try? c.decode(Double.self) { value = d; return }
        if let s = try? c.decode(String.self) { value = s; return }
        if let a = try? c.decode([AnyCodableMCP].self) { value = a.map(\.value); return }
        if let o = try? c.decode([String: AnyCodableMCP].self) {
            value = o.mapValues(\.value)
            return
        }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported JSON")
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch value {
        case is NSNull: try c.encodeNil()
        case let b as Bool: try c.encode(b)
        case let i as Int: try c.encode(i)
        case let d as Double: try c.encode(d)
        case let s as String: try c.encode(s)
        case let a as [Any]: try c.encode(a.map(AnyCodableMCP.init))
        case let o as [String: Any]: try c.encode(o.mapValues(AnyCodableMCP.init))
        default:
            throw EncodingError.invalidValue(value, .init(codingPath: encoder.codingPath, debugDescription: "Unsupported"))
        }
    }

    public static func == (lhs: AnyCodableMCP, rhs: AnyCodableMCP) -> Bool {
        String(describing: lhs.value) == String(describing: rhs.value)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(String(describing: value))
    }
}

// MARK: - JSON-RPC

struct McpJSONRPCRequest: Encodable {
    var jsonrpc: String = "2.0"
    var id: Int
    var method: String
    var params: [String: AnyCodableMCP]?
}

struct McpJSONRPCNotification: Encodable {
    var jsonrpc: String = "2.0"
    var method: String
    var params: [String: AnyCodableMCP]?
}

struct McpJSONRPCResponse: Decodable {
    var jsonrpc: String?
    var id: Int?
    var result: AnyCodableMCP?
    var error: McpJSONRPCErrorBody?
}

struct McpJSONRPCErrorBody: Decodable {
    var code: Int
    var message: String
}

// @unchecked Sendable: wraps an immutable JSON value from `JSONSerialization` so it can cross a task boundary.
struct SendableJSON: @unchecked Sendable {
    let value: Any
    init(_ value: Any) { self.value = value }
}

// MARK: - Transport protocol

protocol McpSession: AnyObject, Sendable {
    func sendRequest(method: String, params: [String: Any]?) async throws -> Any
    func sendNotification(method: String, params: [String: Any]?) async throws
    func close() async
    /// False once the transport is gone, so a pooled session is not handed out after its
    /// process has exited.
    var isAlive: Bool { get }
    /// Pooled sessions outlive the call that opened them, and callers use different deadlines
    /// (45s for a tool call, 30s for a listing), so the deadline is set per use.
    func setRequestTimeout(_ seconds: TimeInterval)
}

// MARK: - Client

public enum McpClient {
    public static let protocolVersion = "2025-11-25"
    public static let clientName = "GrizzyBot"
    public static let clientVersion = "1.0.0"

    /// List tools, call the best matching one, return text.
    public static func invoke(
        server: McpServer,
        prompt: String,
        timeout: TimeInterval = 45
    ) async throws -> McpCallResult {
        try await tracked(server) { try await pooled(server: server, timeout: timeout) { session in
            let tools = try await toolsList(session: session)
            guard !tools.isEmpty else { throw McpError.noTools }
            let tool = selectTool(from: tools, prompt: prompt)
            // Cache the tool selection with the server's current revision
            McpGuards.cacheToolSelection(tool.name, revision: server.revision, for: server)
            // Validate that the cached selection matches the server's revision
            guard McpGuards.validateToolSelectionAgainstRevision(server: server, revision: server.revision, toolName: tool.name) else {
                throw McpError.protocolError("Stale tool selection for server \(server.name) (revision \(server.revision))")
            }
            let args = buildArguments(for: tool, prompt: prompt)
            let out = try await toolsCall(session: session, name: tool.name, arguments: args)
            return McpCallResult(
                toolName: tool.name, text: out.text, isError: out.isError, listedTools: tools, images: out.images
            )
        } }
    }

    /// Records the outcome of a call against the server's health.
    static func tracked<T: Sendable>(_ server: McpServer, _ body: () async throws -> T) async throws -> T {
        do {
            let value = try await body()
            McpHealthBook.shared.recordSuccess(serverId: server.id)
            return value
        } catch {
            if !(error is CancellationError), !isCancel(error) { McpHealthBook.shared.recordFailure(serverId: server.id, error: error) }
            throw error
        }
    }

    private static func isCancel(_ error: Error) -> Bool {
        if case McpError.cancelled = error { return true }
        return false
    }

    /// Call a named tool with explicit arguments.
    public static func call(
        server: McpServer,
        toolName: String,
        arguments: [String: JSONValue] = [:],
        timeout: TimeInterval = 45
    ) async throws -> McpCallResult {
        // Unwrapped inside the closure: `[String: Any]` is not Sendable, `[String: JSONValue` is.
        try await tracked(server) { try await pooled(server: server, timeout: timeout) { session in
            let out = try await toolsCall(
                session: session,
                name: toolName,
                arguments: arguments.mapValues(\.any)
            )
            return McpCallResult(toolName: toolName, text: out.text, isError: out.isError, images: out.images)
        } }
    }

    /// List tools only (useful for diagnostics).
    public static func listTools(server: McpServer, timeout: TimeInterval = 30) async throws -> [McpToolInfo] {
        try await pooled(server: server, timeout: timeout) { session in
            try await toolsList(session: session)
        }
    }

    /// Run `work` on a pooled, already-initialized session.
    ///
    /// A pooled session can die between calls — the process exits, the server restarts — and the
    /// caller only finds out when a request fails. Transport-level failures therefore discard the
    /// session and retry once on a fresh one; anything the server actually answered is returned
    /// as-is. Sessions are not closed on success: that is the entire point of pooling.
    static func pooled<T: Sendable>(
        server: McpServer,
        timeout: TimeInterval,
        _ work: @Sendable (any McpSession) async throws -> T
    ) async throws -> T {
        let session = try await McpSessionPool.shared.session(for: server, timeout: timeout)
        do {
            return try await work(session)
        } catch let error as McpError {
            if error.invalidatesSession {
                await McpSessionPool.shared.invalidate(server)
            }
            guard error.deservesFreshSessionRetry else { throw error }
            let fresh = try await McpSessionPool.shared.session(for: server, timeout: timeout)
            return try await work(fresh)
        }
    }

    static func openSession(server: McpServer, timeout: TimeInterval) async throws -> any McpSession {
        switch server.transport {
        case .stdio:
            return try await McpStdioSession.open(server: server, timeout: timeout)
        case .http:
            return try await McpHTTPSession.open(server: server, mode: .streamable, timeout: timeout)
        case .sse:
            return try await McpHTTPSession.open(server: server, mode: .legacySSE, timeout: timeout)
        }
    }

    static func runToolFlow(session: any McpSession, prompt: String) async throws -> McpCallResult {
        _ = try await initialize(session: session)
        let tools = try await toolsList(session: session)
        guard !tools.isEmpty else { throw McpError.noTools }
        let tool = selectTool(from: tools, prompt: prompt)
        let args = buildArguments(for: tool, prompt: prompt)
        let out = try await toolsCall(session: session, name: tool.name, arguments: args)
        return McpCallResult(
            toolName: tool.name, text: out.text, isError: out.isError, listedTools: tools, images: out.images
        )
    }

    static func initialize(session: any McpSession) async throws -> [String: Any] {
        let params: [String: Any] = [
            "protocolVersion": protocolVersion,
            "capabilities": McpElicitation.isEnabled
                ? ["roots": ["listChanged": false], "elicitation": [String: Any]()]
                : ["roots": ["listChanged": false]],
            "clientInfo": [
                "name": clientName,
                "version": clientVersion,
            ],
        ]
        let result = try await session.sendRequest(method: "initialize", params: params)
        try await session.sendNotification(method: "notifications/initialized", params: nil)
        return (result as? [String: Any]) ?? [:]
    }

    /// Pages through `tools/list` so servers that paginate don't look like they have few tools.
    static func toolsList(session: any McpSession) async throws -> [McpToolInfo] {
        var tools: [McpToolInfo] = []
        var cursor: String?
        var seen = Set<String>()
        for _ in 0..<50 {
            let params: [String: Any] = cursor.map { ["cursor": $0] } ?? [:]
            let raw = try await session.sendRequest(method: "tools/list", params: params)
            let obj = raw as? [String: Any] ?? [:]
            tools.append(contentsOf: parseToolList(obj))
            guard let next = obj["nextCursor"] as? String, !next.isEmpty, seen.insert(next).inserted else { break }
            cursor = next
        }
        return tools
    }

    public static func parseToolList(_ obj: [String: Any]) -> [McpToolInfo] {
        let list = obj["tools"] as? [[String: Any]] ?? []
        return list.compactMap { item in
            guard let name = item["name"] as? String, !name.isEmpty else { return nil }
            let description = item["description"] as? String ?? ""
            let schema = (item["inputSchema"] as? [String: Any]) ?? [:]
            let annotations = item["annotations"] as? [String: Any]
            return McpToolInfo(
                name: name,
                description: description,
                inputSchema: schema.mapValues(AnyCodableMCP.init),
                readOnlyHint: annotations?["readOnlyHint"] as? Bool,
                destructiveHint: annotations?["destructiveHint"] as? Bool
            )
        }
    }

    static func toolsCall(
        session: any McpSession,
        name: String,
        arguments: [String: Any]
    ) async throws -> McpToolOutput {
        let raw = try await session.sendRequest(
            method: "tools/call",
            params: [
                "name": name,
                "arguments": arguments,
            ]
        )
        return parseToolResult(raw as? [String: Any] ?? [:])
    }

    /// Sorts content blocks into text and media. Images are kept as images rather than pasted
    /// into the transcript as base64; other binary content is named, not dumped.
    public static func parseToolResult(_ obj: [String: Any]) -> McpToolOutput {
        let isError = (obj["isError"] as? Bool) ?? false
        let content = obj["content"] as? [[String: Any]] ?? []
        var texts: [String] = []
        var images: [McpImagePart] = []
        for block in content {
            switch block["type"] as? String ?? "" {
            case "image":
                if let data = block["data"] as? String, !data.isEmpty {
                    let mime = block["mimeType"] as? String ?? "image/png"
                    images.append(McpImagePart(base64: data, mimeType: mime))
                    texts.append("[image \(mime) returned]")
                }
            case "audio":
                texts.append("[audio \(block["mimeType"] as? String ?? "") returned; not playable here]")
            case "resource":
                let resource = block["resource"] as? [String: Any] ?? [:]
                let uri = resource["uri"] as? String ?? ""
                if let text = resource["text"] as? String {
                    texts.append(uri.isEmpty ? text : "[resource \(uri)]\n\(text)")
                } else {
                    texts.append("[binary resource \(uri) \(resource["mimeType"] as? String ?? "")]")
                }
            case "resource_link":
                let name = block["name"] as? String ?? ""
                let uri = block["uri"] as? String ?? ""
                texts.append("[resource link \(name) \(uri)]")
            default:
                if let t = block["text"] as? String { texts.append(t) }
            }
        }
        if !texts.isEmpty {
            return McpToolOutput(text: McpResponseLimit.clip(texts.joined(separator: "\n\n")), isError: isError, images: images)
        }
        if let structured = obj["structuredContent"] {
            return McpToolOutput(text: stringifyJSON(structured), isError: isError, images: images)
        }
        return McpToolOutput(text: stringifyJSON(obj), isError: isError, images: images)
    }

    public static func selectTool(from tools: [McpToolInfo], prompt: String) -> McpToolInfo {
        let lower = prompt.lowercased()
        if let exact = tools.first(where: { lower.contains($0.name.lowercased()) }) {
            return exact
        }
        // Prefer common names when prompt is generic.
        let preferred = ["search", "query", "run", "execute", "call", "echo", "write", "read"]
        for name in preferred {
            if let match = tools.first(where: { $0.name.lowercased().contains(name) }) {
                return match
            }
        }
        return tools[0]
    }

    public static func buildArguments(for tool: McpToolInfo, prompt: String) -> [String: Any] {
        let schema = tool.inputSchema.mapValues(\.value)
        let properties = (schema["properties"] as? [String: Any]) ?? [:]
        let required = (schema["required"] as? [String]) ?? []

        if properties.isEmpty {
            return ["prompt": prompt]
        }

        var args: [String: Any] = [:]
        let preferredKeys = [
            "prompt", "query", "text", "input", "message", "content", "q",
            "path", "expression", "question", "ask", "command",
        ]

        if let key = preferredKeys.first(where: { properties[$0] != nil }) {
            args[key] = prompt
        } else if let firstRequired = required.first, properties[firstRequired] != nil {
            args[firstRequired] = prompt
        } else if let firstKey = properties.keys.sorted().first {
            args[firstKey] = prompt
        }

        // Fill remaining required string-ish fields with empty / prompt as needed.
        for key in required where args[key] == nil {
            if let prop = properties[key] as? [String: Any],
               (prop["type"] as? String) == "string" {
                args[key] = prompt
            }
        }
        return args
    }

    static func stringifyJSON(_ value: Any) -> String {
        if let s = value as? String { return s }
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]),
              let s = String(data: data, encoding: .utf8)
        else {
            return String(describing: value)
        }
        return s
    }

    static func encodeJSONRPC(_ value: Encodable) throws -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return try enc.encode(value)
    }

    static func decodeJSONObject(_ data: Data) throws -> [String: Any] {
        let obj = try JSONSerialization.jsonObject(with: data)
        guard let dict = obj as? [String: Any] else {
            throw McpError.protocolError("Expected JSON object")
        }
        return dict
    }

    public static func parseSSEDataEvents(_ text: String) -> [Data] {
        var events: [Data] = []
        var dataLines: [String] = []
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if line.isEmpty {
                if !dataLines.isEmpty {
                    let joined = dataLines.joined(separator: "\n")
                    if let data = joined.data(using: .utf8) {
                        events.append(data)
                    }
                    dataLines = []
                }
                continue
            }
            if line.hasPrefix(":") { continue }
            if line.hasPrefix("data:") {
                var value = String(line.dropFirst(5))
                if value.hasPrefix(" ") { value = String(value.dropFirst()) }
                dataLines.append(value)
            }
        }
        if !dataLines.isEmpty, let data = dataLines.joined(separator: "\n").data(using: .utf8) {
            events.append(data)
        }
        return events
    }

    /// Directories a GUI-launched Mac app usually lacks on PATH (Homebrew, nvm, bun, …).
    public static func stdioPATH(
        existing: String,
        home: String,
        exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> String {
        var extras = [
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "\(home)/.local/bin",
            "\(home)/.bun/bin",
            "\(home)/.volta/bin",
            "\(home)/.cargo/bin",
            "\(home)/.asdf/shims",
            "\(home)/.fnm/aliases/default/bin",
            "\(home)/.local/share/fnm/aliases/default/bin",
        ]
        let nvmVersions = "\(home)/.nvm/versions/node"
        if exists(nvmVersions),
           let names = try? FileManager.default.contentsOfDirectory(atPath: nvmVersions) {
            for name in names.sorted().reversed() {
                extras.append("\(nvmVersions)/\(name)/bin")
            }
        }
        var parts = existing.split(separator: ":").map(String.init).filter { !$0.isEmpty }
        for dir in extras.reversed() where exists(dir) && !parts.contains(dir) {
            parts.insert(dir, at: 0)
        }
        return parts.joined(separator: ":")
    }

    public static func stdioEnvironment(
        userEnv: [String: String],
        processEnv: [String: String] = ProcessInfo.processInfo.environment,
        home: String = NSHomeDirectory()
    ) -> [String: String] {
        // Minimal environment: scrubbed to an allow-list; the MCP subprocess inherits nothing
        // else from this app's environment. `processEnv` stays in the signature but is unused.
        var env: [String: String] = [:]
        let resolvedHome = userEnv["HOME"] ?? home
        env["HOME"] = resolvedHome
        env["TMPDIR"] = NSTemporaryDirectory()
        env["LANG"] = "en_US.UTF-8"
        let basePath = userEnv["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = stdioPATH(existing: basePath, home: resolvedHome)
        // copy remaining userEnv entries (except "PATH") into env
        for (key, value) in userEnv where key != "PATH" {
            env[key] = value
        }
        // if userEnv["PATH"] exists, re-run stdioPATH on it and set env["PATH"] again
        if let userPath = userEnv["PATH"] {
            env["PATH"] = stdioPATH(existing: userPath, home: resolvedHome)
        }
        return env
    }

    public static func extractStdioMessages(from buffer: inout Data) -> [Data] {
        var messages: [Data] = []
        while let message = popStdioMessage(from: &buffer) {
            if !message.isEmpty {
                messages.append(message)
            }
        }
        return messages
    }

    private static func popStdioMessage(from buffer: inout Data) -> Data? {
        guard !buffer.isEmpty else { return nil }
        let crlf = Data("\r\n\r\n".utf8)
        if let headerEnd = buffer.range(of: crlf) {
            let headerData = buffer.subdata(in: buffer.startIndex..<headerEnd.lowerBound)
            let header = String(data: headerData, encoding: .utf8) ?? ""
            if let length = contentLength(in: header) {
                let start = headerEnd.upperBound
                let endOffset = buffer.distance(from: buffer.startIndex, to: start) + length
                guard buffer.count >= endOffset else { return nil }
                let end = buffer.index(buffer.startIndex, offsetBy: endOffset)
                let body = buffer.subdata(in: start..<end)
                buffer.removeSubrange(buffer.startIndex..<end)
                return body
            }
        }
        guard let newline = buffer.range(of: Data([0x0A])) else { return nil }
        let line = buffer.subdata(in: buffer.startIndex..<newline.lowerBound)
        buffer.removeSubrange(buffer.startIndex...newline.lowerBound)
        if line.isEmpty { return Data() }
        let trimmed = String(data: line, encoding: .utf8)?
            .trimmingCharacters(in: CharacterSet(charactersIn: "\r")) ?? ""
        if trimmed.lowercased().hasPrefix("content-length:") {
            return Data()
        }
        return line
    }

    private static func contentLength(in header: String) -> Int? {
        for raw in header.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            let lower = line.lowercased()
            guard lower.hasPrefix("content-length:") else { continue }
            let value = line.dropFirst("Content-Length:".count).trimmingCharacters(in: .whitespaces)
            return Int(value)
        }
        return nil
    }

    /// Same as the sync form, plus requests that need the person (elicitation).
    static func serverRequestResult(method: String, params: [String: Any]) async -> [String: Any]? {
        if method == "elicitation/create", McpElicitation.isEnabled {
            return await McpElicitation.respond(params: params)
        }
        return serverRequestResult(method: method)
    }

    /// Answers a request the server sent us. Nil means "method not found".
    public static func serverRequestResult(method: String) -> [String: Any]? {
        switch method {
        case "ping":
            return [:]
        case "roots/list":
            let roots = McpRoots.current.map { path -> [String: Any] in
                let url = URL(fileURLWithPath: path)
                return ["uri": url.absoluteString, "name": url.lastPathComponent]
            }
            return ["roots": roots]
        default:
            return nil
        }
    }

    static func jsonRPCId(_ object: [String: Any]) -> Int? {
        if let i = object["id"] as? Int { return i }
        if let n = object["id"] as? NSNumber { return n.intValue }
        if let d = object["id"] as? Double { return Int(d) }
        return nil
    }

    public static func formatToolList(_ tools: [McpToolInfo], serverName: String = "") -> String {
        if tools.isEmpty { return "No tools." }
        let gateway = tools.contains { McpGatewayCall.isMetaTool($0.name) }
        var lines: [String] = []
        if gateway {
            lines.append(contentsOf: [
                "Lazy MCP gateway: this list is meta-tools, not GitHub/Obsidian/etc.",
                "1. toolport_status once if you need server prefixes and tool counts.",
                "2. toolport_search_tools once (server: \"github\" with an empty query lists that server).",
                "3. mcp_call with tool=toolport_call_tool and arguments.name = the exact catalog name (not id). Passing github__search_repositories as mcp_call's tool is also fine — it is wrapped.",
                "4. Do not search again this turn. Do not curl or shell those APIs when a catalog tool exists.",
                "5. After you have titles or a dataset, summarize and write — do not toolport_fetch_result (cursors expire) or toolport_run_script.",
                "",
            ])
        } else if !serverName.isEmpty {
            lines.append(
                "Tools on \(serverName). Call first-class \(serverName)__<tool> names from your list, or mcp_call with server=\(serverName) and tool=<name below>. Do not call toolport_* unless Toolport is enabled."
            )
            lines.append("")
        }
        lines.append(contentsOf: tools.map { formatToolLine($0, compact: gateway) })
        return lines.joined(separator: "\n")
    }

    private static func formatToolLine(_ tool: McpToolInfo, compact: Bool) -> String {
        var line = "• \(tool.name)"
        if !tool.description.isEmpty {
            let description = compact
                ? String(tool.description.prefix(120)).replacingOccurrences(of: "\n", with: " ")
                : tool.description
            line += " — \(description)"
        }
        let schema = tool.inputSchema.mapValues(\.value)
        let properties = (schema["properties"] as? [String: Any]) ?? [:]
        if !properties.isEmpty {
            let keys = properties.keys.sorted().joined(separator: ", ")
            line += "\n  args: \(keys)"
            if let required = schema["required"] as? [String], !required.isEmpty {
                line += " (required: \(required.joined(separator: ", ")))"
            }
        }
        return line
    }
}

/// Flatten `mcp_call` arguments so path/content work whether nested or top-level.
public enum McpCallArguments {
    /// `name` is not reserved: Toolport's call_tool requires it, and `tool` already identifies the MCP tool.
    private static let reserved: Set<String> = ["server", "tool"]

    public static func resolve(_ args: [String: JSONValue]) -> [String: JSONValue] {
        var call = args["arguments"]?.objectValue() ?? [:]
        for (key, value) in args where !reserved.contains(key) && key != "arguments" {
            if call[key] == nil {
                call[key] = value
            }
        }
        if call.isEmpty {
            for key in ["prompt", "query", "text"] {
                if case .string(let text) = args[key] {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        call["prompt"] = .string(trimmed)
                        break
                    }
                }
            }
        }
        return applyAliases(call)
    }

    /// Fill required MCP/Toolport fields from common LLM aliases (`path` → `filepath`, etc.).
    public static func applyAliases(_ args: [String: JSONValue]) -> [String: JSONValue] {
        var out = args
        fill(&out, canonical: "filepath", aliases: [
            "path", "file", "filename", "file_path", "note_path", "relative_path", "vault_path",
        ])
        // Local REST API's vault_* tools take `path`, not `filepath`.
        fill(&out, canonical: "path", aliases: [
            "filepath", "file", "filename", "file_path", "note_path", "relative_path", "vault_path",
        ])
        fill(&out, canonical: "dirpath", aliases: [
            "dir", "directory", "folder", "folder_path", "path",
        ])
        fill(&out, canonical: "content", aliases: [
            "text", "body", "markdown", "data", "note", "value",
        ])
        fill(&out, canonical: "query", aliases: [
            "search", "q", "prompt", "term",
        ])
        fill(&out, canonical: "url", aliases: [
            "href", "link", "uri",
        ])
        return out
    }

    /// MacUse / Toolport defaults (e.g. `get_tool_definitions` → `names: ["*"]`).
    public static func applyToolDefaults(toolName: String, args: [String: JSONValue]) -> [String: JSONValue] {
        var out = applyAliases(args)
        let lower = toolName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isDefs = lower == "get_tool_definitions"
            || lower.hasSuffix("__get_tool_definitions")
            || lower.hasSuffix("/get_tool_definitions")
        guard isDefs else { return out }
        if out["names"] == nil || out["names"] == .string("") || out["names"] == .array([]) {
            out["names"] = .array([.string("*")])
        } else if case .string(let text) = out["names"] {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            out["names"] = .array([.string(trimmed.isEmpty ? "*" : trimmed)])
        }
        return out
    }

    private static func fill(
        _ out: inout [String: JSONValue],
        canonical: String,
        aliases: [String]
    ) {
        if out[canonical] != nil { return }
        for alias in aliases {
            guard let value = out[alias] else { continue }
            if case .string(let text) = value {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                out[canonical] = .string(trimmed)
                return
            }
            out[canonical] = value
            return
        }
    }
}

// MARK: - Stdio session

// @unchecked Sendable: mutable state (`nextId`, `buffer`, `stderrBytes`) is only touched on `queue`.
final class McpStdioSession: McpSession, @unchecked Sendable {
    private let process: Process
    private let stdin: FileHandle
    private let stdout: FileHandle
    private let stderr: FileHandle
    private let queue = DispatchQueue(label: "grizzybot.mcp.stdio")
    private var nextId = 1
    private var buffer = Data()
    private var stderrBytes = Data()
    private var pending: [Int: CheckedContinuation<SendableJSON, Error>] = [:]
    /// When each pending request gives up; progress notifications push these out.
    private var deadlines: [Int: Date] = [:]
    private var closed = false
    private var didFail = false
    private var lastError: Error?
    private var exitStatus: Int?
    /// Mutable: a pooled session serves callers with different deadlines.
    private var timeout: TimeInterval

    static func open(server: McpServer, timeout: TimeInterval) async throws -> McpStdioSession {
        let command = server.command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else {
            throw McpError.invalidConfiguration("Stdio MCP server needs a command")
        }

        let env = McpClient.stdioEnvironment(userEnv: server.env)
        let launchArgs = FastFilesystemMcpArgs.normalize(command: command, args: server.args)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.hasPrefix("/") ? command : "/usr/bin/env")
        if command.hasPrefix("/") {
            process.arguments = launchArgs
        } else {
            process.arguments = [command] + launchArgs
        }
        process.environment = env
        // cwd deliberately not set — MCP servers run from the default working directory, not the app home.

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            throw McpError.launchFailed(error.localizedDescription)
        }

        let session = McpStdioSession(
            process: process,
            stdin: inPipe.fileHandleForWriting,
            stdout: outPipe.fileHandleForReading,
            stderr: errPipe.fileHandleForReading,
            timeout: timeout
        )
        session.startReading()
        return session
    }

    private init(
        process: Process,
        stdin: FileHandle,
        stdout: FileHandle,
        stderr: FileHandle,
        timeout: TimeInterval
    ) {
        self.process = process
        self.stdin = stdin
        self.stdout = stdout
        self.stderr = stderr
        self.timeout = timeout
    }

    private func startReading() {
        stderr.readabilityHandler = { [weak self] _ in
            guard let self else { return }
            // Read and append in one step on `queue`. Reading here and appending later lets the
            // exit handler run in between, find the pipe empty and report no stderr.
            self.queue.sync { _ = self.readStderr() }
        }
        stdout.readabilityHandler = { [weak self] handle in
            let chunk = handle.availableData
            guard let self else { return }
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                self.queue.asyncAfter(deadline: .now() + 0.08) {
                    self.failRemaining()
                }
                return
            }
            self.queue.async { self.ingest(chunk) }
        }
        process.terminationHandler = { [weak self] proc in
            guard let session = self else { return }
            let status = Int(proc.terminationStatus)
            session.queue.async {
                session.exitStatus = status
                session.drainStderr()
                session.failRemaining()
            }
        }
    }

    private func drainStderr() {
        stderr.readabilityHandler = nil
        // Bounded: a surviving child process could keep writing to the pipe.
        var reads = 0
        while reads < 64, readStderr() { reads += 1 }
    }

    /// Appends whatever stderr has ready, without blocking. False when there was nothing to read.
    private func readStderr() -> Bool {
        var descriptor = pollfd(fd: stderr.fileDescriptor, events: Int16(POLLIN), revents: 0)
        guard poll(&descriptor, 1, 0) > 0 else { return false }
        let chunk = stderr.availableData
        if chunk.isEmpty {
            stderr.readabilityHandler = nil  // end of file
            return false
        }
        stderrBytes.append(chunk)
        return true
    }

    private func ingest(_ chunk: Data) {
        buffer.append(chunk)
        if buffer.count > McpLimits.maxResponseBytes {
            buffer.removeAll()
            failAll(McpError.transport("The server sent more than \(McpLimits.maxResponseBytes / 1_048_576) MB without finishing a message."))
            return
        }
        for message in McpClient.extractStdioMessages(from: &buffer) {
            if McpResponseLimit.exceeds(bytes: message.count) { continue }
            handleLine(message)
        }
        if McpResponseLimit.exceeds(bytes: buffer.count) {
            buffer.removeAll()
            failAll(McpError.transport(McpResponseLimit.tooLargeMessage))
        }
    }

    private func handleLine(_ line: Data) {
        do {
            let obj = try McpClient.decodeJSONObject(line)
            // A message carrying `method` is the server talking to us (ping, roots/list,
            // progress), not a reply. Its id lives in the server's id space and must not be
            // matched against our pending requests.
            if let method = obj["method"] as? String {
                handleServerMessage(method: method, id: obj["id"], params: obj["params"] as? [String: Any] ?? [:])
                return
            }
            guard let id = McpClient.jsonRPCId(obj) else { return }
            if let error = obj["error"] as? [String: Any] {
                let code = error["code"] as? Int ?? -1
                let message = error["message"] as? String ?? "unknown"
                deadlines.removeValue(forKey: id)
                pending.removeValue(forKey: id)?.resume(throwing: McpError.remote(code: code, message: message))
            } else if let result = obj["result"] {
                deadlines.removeValue(forKey: id)
                pending.removeValue(forKey: id)?.resume(returning: SendableJSON(result))
            } else {
                pending.removeValue(forKey: id)?.resume(returning: SendableJSON([String: Any]()))
            }
        } catch {
            // Skip malformed / log lines.
        }
    }

    /// Fires at the request's deadline; if progress moved it, waits for the new one.
    private func armDeadline(for id: Int) {
        guard let due = deadlines[id] else { return }
        queue.asyncAfter(deadline: .now() + max(0.01, due.timeIntervalSinceNow)) { [weak self] in
            guard let self, let current = self.deadlines[id] else { return }
            if current > Date().addingTimeInterval(0.005) {
                self.armDeadline(for: id)
                return
            }
            self.deadlines.removeValue(forKey: id)
            self.pending.removeValue(forKey: id)?.resume(throwing: McpError.timeout)
        }
    }

    private func handleServerMessage(method: String, id: Any?, params: [String: Any]) {
        if method == "notifications/progress" {
            // Long tools report progress; treat it as liveness and push the deadlines out.
            let renewed = Date().addingTimeInterval(timeout)
            for key in pending.keys { deadlines[key] = renewed }
            return
        }
        guard let id else { return }  // other notifications need no answer
        var reply: [String: Any] = ["jsonrpc": "2.0", "id": id]
        if method == "elicitation/create", McpElicitation.isEnabled {
            let sendableParams = SendableJSON(params)
            let sendableId = SendableJSON(id)
            Task { [weak self] in
                let result = await McpElicitation.respond(params: sendableParams.value as? [String: Any] ?? [:])
                self?.queue.async {
                    guard let self else { return }
                    let body: [String: Any] = ["jsonrpc": "2.0", "id": sendableId.value, "result": result]
                    if let data = try? JSONSerialization.data(withJSONObject: body) {
                        try? self.stdin.write(contentsOf: data + Data([0x0A]))
                    }
                }
            }
            return
        }
        if let result = McpClient.serverRequestResult(method: method) {
            reply["result"] = result
        } else {
            reply["error"] = ["code": -32601, "message": "Method not found: \(method)"]
        }
        if let data = try? JSONSerialization.data(withJSONObject: reply) {
            try? stdin.write(contentsOf: data + Data([0x0A]))
        }
    }

    private func failRemaining() {
        guard !didFail else { return }
        let err = String(data: stderrBytes, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let message: String
        if let status = exitStatus {
            message = err.isEmpty
                ? "MCP server exited (\(status))"
                : "MCP server exited (\(status)): \(String(err.suffix(800)))"
        } else if !err.isEmpty {
            message = "MCP server closed stdout: \(String(err.suffix(800)))"
        } else if pending.isEmpty {
            return
        } else {
            message = "MCP server closed stdout"
        }
        failAll(McpError.transport(message))
    }

    func sendRequest(method: String, params: [String: Any]?) async throws -> Any {
        let id: Int = queue.sync {
            let current = nextId
            nextId += 1
            return current
        }
        let encodableParams = params?.mapValues(AnyCodableMCP.init)
        let req = McpJSONRPCRequest(id: id, method: method, params: encodableParams)
        let data = try McpClient.encodeJSONRPC(req) + Data([0x0A])

        // The deadline resumes the pending continuation itself rather than racing it in a task
        // group. A group waits for every child before it returns, and cancelling a task suspended
        // on a CheckedContinuation does not resume it — so a group-based timeout blocked until the
        // server happened to answer or die, turning a 2s timeout into an unbounded hang.
        //
        // Every exit path goes through `pending.removeValue(forKey:)` on `queue`, so the
        // continuation is resumed exactly once: by a reply, by `failAll`, or by this deadline.
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<SendableJSON, Error>) in
            self.queue.async {
                if self.didFail {
                    cont.resume(throwing: self.lastError ?? McpError.cancelled)
                    return
                }
                if self.closed {
                    cont.resume(throwing: McpError.cancelled)
                    return
                }
                self.pending[id] = cont
                self.deadlines[id] = Date().addingTimeInterval(self.timeout)
                self.armDeadline(for: id)

                do {
                    try self.stdin.write(contentsOf: data)
                } catch {
                    self.queue.asyncAfter(deadline: .now() + 0.12) {
                        guard !self.didFail, let failed = self.pending.removeValue(forKey: id) else { return }
                        let err = String(data: self.stderrBytes, encoding: .utf8)?
                            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        if !err.isEmpty {
                            failed.resume(throwing: McpError.transport(err))
                        } else {
                            failed.resume(throwing: McpError.transport(error.localizedDescription))
                        }
                    }
                }
            }
        }.value
    }

    func sendNotification(method: String, params: [String: Any]?) async throws {
        let encodableParams = params?.mapValues(AnyCodableMCP.init)
        let note = McpJSONRPCNotification(method: method, params: encodableParams)
        let data = try McpClient.encodeJSONRPC(note) + Data([0x0A])
        try queue.sync {
            try stdin.write(contentsOf: data)
        }
    }

    var isAlive: Bool {
        queue.sync { !closed && !didFail && process.isRunning }
    }

    func setRequestTimeout(_ seconds: TimeInterval) {
        queue.sync { timeout = seconds }
    }

    func close() async {
        queue.sync {
            closed = true
            failAll(McpError.cancelled)
        }
        stdout.readabilityHandler = nil
        stderr.readabilityHandler = nil
        try? stdin.close()
        if process.isRunning {
            process.terminate()
        }
    }

    private func failAll(_ error: Error) {
        guard !didFail else { return }
        didFail = true
        lastError = error
        let waiting = pending
        pending.removeAll()
        for (_, cont) in waiting {
            cont.resume(throwing: error)
        }
    }
}

// MARK: - HTTP / SSE session

enum McpHTTPMode {
    case streamable
    case legacySSE
}

// @unchecked Sendable: mutable state (`nextId`, `mcpSessionId`) is guarded by `lock`.
final class McpHTTPSession: McpSession, @unchecked Sendable {
    private let endpoint: URL
    private let headers: [String: String]
    private let mode: McpHTTPMode
    private let timeout: TimeInterval
    private let session: URLSession
    private let lock = NSLock()
    private var nextId = 1
    private var mcpSessionId: String?
    private var negotiatedVersion = McpClient.protocolVersion
    /// Legacy SSE: POST messages here after reading `endpoint` event.
    private var messageURL: URL?
    private var forceLegacy = false
    private var invalidated = false

    static func open(server: McpServer, mode: McpHTTPMode, timeout: TimeInterval) async throws -> McpHTTPSession {
        let raw = server.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), url.scheme == "http" || url.scheme == "https" else {
            throw McpError.invalidConfiguration("HTTP/SSE MCP server needs a valid http(s) URL")
        }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        let urlSession = URLSession(configuration: config)
        let client = McpHTTPSession(
            endpoint: url,
            headers: server.headers,
            mode: mode,
            timeout: timeout,
            session: urlSession
        )
        if mode == .legacySSE {
            try await client.bootstrapLegacySSE()
            client.forceLegacy = true
        }
        return client
    }

    private init(
        endpoint: URL,
        headers: [String: String],
        mode: McpHTTPMode,
        timeout: TimeInterval,
        session: URLSession
    ) {
        self.endpoint = endpoint
        self.headers = headers
        self.mode = mode
        self.timeout = timeout
        self.session = session
    }

    private func bootstrapLegacySSE() async throws {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        applyUserHeaders(to: &request)

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw McpError.transport("Legacy SSE GET failed")
        }

        var dataBuffer = ""
        for try await line in bytes.lines {
            if line.isEmpty {
                if let endpointPath = parseEndpointEvent(dataBuffer) {
                    messageURL = resolveURL(endpointPath)
                    return
                }
                dataBuffer = ""
                continue
            }
            if line.hasPrefix("event:") {
                // track if needed
            } else if line.hasPrefix("data:") {
                var value = String(line.dropFirst(5))
                if value.hasPrefix(" ") { value = String(value.dropFirst()) }
                if !dataBuffer.isEmpty { dataBuffer += "\n" }
                dataBuffer += value
            }
            // Safety: some servers send endpoint without blank line quickly
            if let endpointPath = parseEndpointEvent(dataBuffer), messageURL == nil {
                messageURL = resolveURL(endpointPath)
                return
            }
        }
        guard messageURL != nil else {
            throw McpError.transport("Legacy SSE did not send an endpoint event")
        }
    }

    private func parseEndpointEvent(_ data: String) -> String? {
        let trimmed = data.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") || trimmed.hasPrefix("/") {
            return trimmed
        }
        if let obj = try? JSONSerialization.jsonObject(with: Data(trimmed.utf8)) as? [String: Any],
           let ep = obj["endpoint"] as? String {
            return ep
        }
        return nil
    }

    private func resolveURL(_ pathOrURL: String) -> URL? {
        if let absolute = URL(string: pathOrURL), absolute.scheme != nil {
            return absolute
        }
        return URL(string: pathOrURL, relativeTo: endpoint)?.absoluteURL
    }

    func sendRequest(method: String, params: [String: Any]?) async throws -> Any {
        let id: Int = {
            lock.lock()
            defer { lock.unlock() }
            let current = nextId
            nextId += 1
            return current
        }()

        let body: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
            "params": params ?? [:],
        ]
        let data = try JSONSerialization.data(withJSONObject: body)

        if mode == .streamable && !forceLegacy {
            do {
                return try await postStreamable(data: data, method: method, nameHint: params?["name"] as? String)
            } catch {
                // Auto-fallback to legacy SSE when streamable init is rejected.
                if error is McpAuthFailed { throw error }
                if method == "initialize" {
                    try await bootstrapLegacySSE()
                    forceLegacy = true
                    return try await postLegacy(data: data)
                }
                throw error
            }
        } else {
            return try await postLegacy(data: data)
        }
    }

    func sendNotification(method: String, params: [String: Any]?) async throws {
        let body: [String: Any] = [
            "jsonrpc": "2.0",
            "method": method,
            "params": params ?? [:],
        ]
        let data = try JSONSerialization.data(withJSONObject: body)
        if mode == .streamable && !forceLegacy {
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.httpBody = data
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
            request.setValue(negotiatedVersion, forHTTPHeaderField: "MCP-Protocol-Version")
            if let mcpSessionId {
                request.setValue(mcpSessionId, forHTTPHeaderField: "MCP-Session-Id")
            }
            applyUserHeaders(to: &request)
            let (_, response) = try await session.data(for: request)
            _ = response
        } else {
            _ = try? await postLegacy(data: data, expectResult: false)
        }
    }

    private func postStreamable(data: Data, method: String, nameHint: String?, retriedAuth: Bool = false) async throws -> Any {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue(negotiatedVersion, forHTTPHeaderField: "MCP-Protocol-Version")
        request.setValue(method, forHTTPHeaderField: "Mcp-Method")
        if let nameHint {
            request.setValue(nameHint, forHTTPHeaderField: "Mcp-Name")
        }
        if let mcpSessionId {
            request.setValue(mcpSessionId, forHTTPHeaderField: "MCP-Session-Id")
        }
        applyUserHeaders(to: &request)
        await applyOAuth(to: &request)

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw McpError.transport("Invalid HTTP response")
        }
        if let sid = http.value(forHTTPHeaderField: "MCP-Session-Id"), !sid.isEmpty {
            mcpSessionId = sid
        }

        if http.statusCode == 401, !retriedAuth, !hasUserAuthorization {
            do {
                try await McpOAuthManager.shared.authorize(
                    endpoint: endpoint,
                    wwwAuthenticate: http.value(forHTTPHeaderField: "WWW-Authenticate")
                )
            } catch {
                throw McpAuthFailed(message: error.localizedDescription)
            }
            return try await postStreamable(data: data, method: method, nameHint: nameHint, retriedAuth: true)
        }
        if http.statusCode == 400 || http.statusCode == 404 || http.statusCode == 405 {
            throw McpError.transport("Streamable HTTP rejected (\(http.statusCode))")
        }
        let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        if (200..<300).contains(http.statusCode), contentType.contains("text/event-stream") {
            return try await readEventStream(bytes)
        }
        var responseData = Data()
        for try await byte in bytes {
            responseData.append(byte)
            if McpResponseLimit.exceeds(bytes: responseData.count) {
                throw McpError.transport(McpResponseLimit.tooLargeMessage)
            }
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: responseData, encoding: .utf8) ?? ""
            throw McpError.transport("HTTP \(http.statusCode): \(body.prefix(200))")
        }
        return try extractResult(fromJSON: responseData)
    }

    /// Reads a POST reply as it arrives so server requests sent mid-call (elicitation) can be
    /// answered while the server is still waiting on us. Returns at the JSON-RPC response.
    private func readEventStream(_ bytes: URLSession.AsyncBytes) async throws -> Any {
        var pendingData = ""
        var total = 0
        for try await line in bytes.lines {
            total += line.utf8.count + 1
            if McpResponseLimit.exceeds(bytes: total) {
                throw McpError.transport(McpResponseLimit.tooLargeMessage)
            }
            guard line.hasPrefix("data:") else { continue }
            var value = String(line.dropFirst(5))
            if value.hasPrefix(" ") { value = String(value.dropFirst()) }
            pendingData += pendingData.isEmpty ? value : "\n" + value
            guard let event = pendingData.data(using: .utf8),
                  let obj = try? McpClient.decodeJSONObject(event) else { continue }
            pendingData = ""
            if let method = obj["method"] as? String {
                if let id = obj["id"] {
                    await answerServerRequest(method: method, id: id, params: obj["params"] as? [String: Any] ?? [:])
                }
                continue
            }
            if obj["result"] != nil || obj["error"] != nil {
                return try extractResult(fromJSON: event)
            }
        }
        throw McpError.protocolError("SSE stream had no JSON-RPC response")
    }

    private func answerServerRequest(method: String, id: Any, params: [String: Any]) async {
        var reply: [String: Any] = ["jsonrpc": "2.0", "id": id]
        if let result = await McpClient.serverRequestResult(method: method, params: params) {
            reply["result"] = result
        } else {
            reply["error"] = ["code": -32601, "message": "Method not found: \(method)"]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: reply) else { return }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue(negotiatedVersion, forHTTPHeaderField: "MCP-Protocol-Version")
        if let mcpSessionId { request.setValue(mcpSessionId, forHTTPHeaderField: "MCP-Session-Id") }
        applyUserHeaders(to: &request)
        await applyOAuth(to: &request)
        _ = try? await session.data(for: request)
    }

    private func postLegacy(data: Data, expectResult: Bool = true) async throws -> Any {
        guard let url = messageURL ?? (mode == .legacySSE ? nil : endpoint) else {
            throw McpError.transport("Legacy SSE message endpoint missing")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        applyUserHeaders(to: &request)

        let (responseData, response) = try await session.data(for: request)
        if McpResponseLimit.exceeds(bytes: responseData.count) {
            throw McpError.transport(McpResponseLimit.tooLargeMessage)
        }
        guard let http = response as? HTTPURLResponse else {
            throw McpError.transport("Invalid HTTP response")
        }
        if !expectResult {
            return [String: Any]()
        }
        guard (200..<300).contains(http.statusCode) else {
            throw McpError.transport("HTTP \(http.statusCode)")
        }
        let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        if contentType.contains("text/event-stream") {
            return try extractResult(fromSSE: String(data: responseData, encoding: .utf8) ?? "")
        }
        if responseData.isEmpty {
            return [String: Any]()
        }
        return try extractResult(fromJSON: responseData)
    }

    private func extractResult(fromJSON data: Data) throws -> Any {
        let obj = try McpClient.decodeJSONObject(data)
        if let error = obj["error"] as? [String: Any] {
            throw McpError.remote(
                code: error["code"] as? Int ?? -1,
                message: error["message"] as? String ?? "unknown"
            )
        }
        if let result = obj["result"] {
            if let dict = result as? [String: Any],
               let version = dict["protocolVersion"] as? String {
                negotiatedVersion = version
            }
            return result
        }
        return obj
    }

    private func extractResult(fromSSE text: String) throws -> Any {
        let events = McpClient.parseSSEDataEvents(text)
        for event in events.reversed() {
            if let obj = try? McpClient.decodeJSONObject(event) {
                if obj["result"] != nil || obj["error"] != nil {
                    return try extractResult(fromJSON: event)
                }
            }
        }
        throw McpError.protocolError("SSE stream had no JSON-RPC response")
    }

    private var hasUserAuthorization: Bool {
        headers.keys.contains { $0.lowercased() == "authorization" }
    }

    /// Adds the stored OAuth bearer token unless the user configured their own Authorization header.
    private func applyOAuth(to request: inout URLRequest) async {
        guard !hasUserAuthorization, let token = await McpOAuthManager.shared.currentToken(for: endpoint) else { return }
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    }

    private func applyUserHeaders(to request: inout URLRequest) {
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
    }

    var isAlive: Bool {
        lock.lock(); defer { lock.unlock() }
        return !invalidated
    }

    /// No-op: URLSession fixes its timeouts at construction, and HTTP has no process to
    /// wedge the way stdio does, so the open-time value stands.
    func setRequestTimeout(_ seconds: TimeInterval) {}

    private func markInvalidated() {
        lock.lock()
        invalidated = true
        lock.unlock()
    }

    func close() async {
        markInvalidated()
        session.invalidateAndCancel()
        if let mcpSessionId {
            var request = URLRequest(url: endpoint)
            request.httpMethod = "DELETE"
            request.setValue(mcpSessionId, forHTTPHeaderField: "MCP-Session-Id")
            applyUserHeaders(to: &request)
            _ = try? await URLSession.shared.data(for: request)
        }
    }
}

/// Folders offered to MCP servers through `roots/list` (the bot's working and granted folders).
/// Sign-in was needed and did not complete. Not a transport problem, so no legacy fallback.
struct McpAuthFailed: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

public enum McpRoots {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var paths: [String] = []

    public static var current: [String] {
        lock.lock(); defer { lock.unlock() }
        return paths
    }

    public static func set(_ newPaths: [String]) {
        lock.lock(); defer { lock.unlock() }
        paths = newPaths
    }
}

public enum McpImageConversion {
    /// The agent loop sends screenshots as JPEG, so re-encode other formats.
    public static func jpegBase64(_ image: McpImagePart) -> String? {
        if image.mimeType.lowercased().contains("jpeg") || image.mimeType.lowercased().contains("jpg") {
            return image.base64
        }
        guard let data = Data(base64Encoded: image.base64),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return (out as Data).base64EncodedString()
    }
}

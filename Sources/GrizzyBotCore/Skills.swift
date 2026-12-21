import Foundation

public enum SkillSource: String, Codable, Sendable {
    case bundled
    case user
    case mcp
}

/// Agent skill (holaOS / SKILL.md): short catalog line plus a full body loaded on demand.
public struct AgentSkill: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var description: String
    public var body: String
    public var source: SkillSource
    public var allowedTools: [String]
    /// Discovery keywords (SKILL.md `keywords`); kept out of the body index.
    public var keywords: [String]
    public var manualOnly: Bool
    public var modelDisabled: Bool
    public var mcpPromptsAsSkills: Bool

    public init(
        id: String,
        name: String,
        description: String,
        body: String,
        source: SkillSource = .bundled,
        allowedTools: [String] = [],
        keywords: [String] = [],
        manualOnly: Bool = false,
        modelDisabled: Bool = false,
        mcpPromptsAsSkills: Bool = false
    ) {
        self.id = id
        // Source-qualified IDs: MCP skills must use the mcp__ reservation prefix.
        if source == .mcp {
            precondition(id.hasPrefix("mcp__"), "MCP skill ids must be prefixed with mcp__")
        } else {
            precondition(!id.hasPrefix("mcp__"), "Non-MCP skill ids must not use the mcp__ prefix")
        }
        self.name = name
        self.description = description
        self.body = body
        self.source = source
        self.allowedTools = allowedTools
        self.keywords = keywords
        self.manualOnly = manualOnly
        self.modelDisabled = modelDisabled
        self.mcpPromptsAsSkills = mcpPromptsAsSkills
    }

    public var catalogLine: String {
        "- \(id): \(description)"
    }

    /// Whether the model may invoke this skill (manualOnly/modelDisabled excluded).
    public var isEnabledForModel: Bool {
        !manualOnly && !modelDisabled
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, body, source, allowedTools, keywords, manualOnly, modelDisabled, mcpPromptsAsSkills
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        description = try c.decode(String.self, forKey: .description)
        body = try c.decode(String.self, forKey: .body)
        source = try c.decodeIfPresent(SkillSource.self, forKey: .source) ?? .user
        allowedTools = try c.decodeIfPresent([String].self, forKey: .allowedTools) ?? []
        keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
        manualOnly = try c.decodeIfPresent(Bool.self, forKey: .manualOnly) ?? false
        modelDisabled = try c.decodeIfPresent(Bool.self, forKey: .modelDisabled) ?? false
        mcpPromptsAsSkills = try c.decodeIfPresent(Bool.self, forKey: .mcpPromptsAsSkills) ?? false
    }
}

public enum SkillParseError: Error, LocalizedError, Sendable, Equatable {
    case missingFrontmatter
    case missingDescription

    public var errorDescription: String? {
        switch self {
        case .missingFrontmatter:
            return "SKILL.md must start with YAML frontmatter (--- ... ---)"
        case .missingDescription:
            return "SKILL.md frontmatter must include a non-empty description"
        }
    }
}

public enum SkillMarkdown {
    public static func parse(_ raw: String, fallbackId: String, source: SkillSource) throws -> AgentSkill {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard normalized.hasPrefix("---") else {
            throw SkillParseError.missingFrontmatter
        }
        let afterOpen = normalized.dropFirst(3)
        guard let end = afterOpen.range(of: "\n---") else {
            throw SkillParseError.missingFrontmatter
        }
        let yaml = String(afterOpen[..<end.lowerBound])
        var body = String(afterOpen[end.upperBound...])
        if body.hasPrefix("\n") { body.removeFirst() }
        let fields = parseSimpleYAML(yaml)
        let id = slug(fields["name"] ?? fallbackId)
        let description = (fields["description"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !description.isEmpty else { throw SkillParseError.missingDescription }
        let name = fields["name"] ?? id
        let tools = parseList(fields["allowed-tools"] ?? fields["allowed_tools"] ?? "")
        let keywords = parseList(fields["keywords"] ?? "")
        return AgentSkill(
            id: id.isEmpty ? fallbackId : id,
            name: name,
            description: description,
            body: body.trimmingCharacters(in: .whitespacesAndNewlines),
            source: source,
            allowedTools: tools,
            keywords: keywords
        )
    }

    public static func render(_ skill: AgentSkill) -> String {
        var lines = [
            "---",
            "name: \(skill.id)",
            "description: \(skill.description)",
        ]
        if !skill.allowedTools.isEmpty {
            lines.append("allowed-tools: [\(skill.allowedTools.joined(separator: ", "))]")
        }
        if !skill.keywords.isEmpty {
            lines.append("keywords: [\(skill.keywords.joined(separator: ", "))]")
        }
        lines.append("---")
        lines.append("")
        lines.append(skill.body)
        lines.append("")
        return lines.joined(separator: "\n")
    }

    public static func catalogPrompt(from skills: [AgentSkill], injected: [AgentSkill] = []) -> String {
        guard !skills.isEmpty else { return "" }
        var parts: [String] = []
        if !injected.isEmpty {
            parts.append("Matched skills for this turn (already loaded — follow them):")
            for skill in injected {
                parts.append("## \(skill.id)\n\(skill.description)\n\n\(skill.body)")
            }
        }
        let remaining = skills.filter { skill in !injected.contains(where: { $0.id == skill.id }) }
        if !remaining.isEmpty {
            let lines = remaining.map(\.catalogLine).joined(separator: "\n")
            parts.append(
                """
                Other skills (call read_skill with the id, then follow that skill):
                \(lines)
                """
            )
        }
        return parts.joined(separator: "\n\n")
    }

    /// Rank skills whose id, name, description, or keywords overlap the user prompt.
    public static func matching(_ skills: [AgentSkill], prompt: String, limit: Int = 2) -> [AgentSkill] {
        let modelEnabledSkills = skills.filter { $0.isEnabledForModel }
        let entries = CapabilitySearch.entries(skills: modelEnabledSkills, builtins: [], mcpAdvertised: [:], promotedMcp: [])
        let hits = CapabilitySearch.search(prompt, in: entries, topK: limit, kinds: [.skill])
        if !hits.isEmpty {
            // Duplicate ids should not reach here (SkillLibrary.load dedupes), but a
            // trapping init would abort the run. Keep the entry CapabilitySearch indexed.
            let byId = Dictionary(skills.map { ($0.id, $0) }) { first, _ in first }
            return hits.compactMap { byId[$0.entry.id] }
        }
        let tokens = Set(MemoryIndex.tokenize(prompt))
        guard !tokens.isEmpty else { return [] }
        let ranked: [(AgentSkill, Int)] = modelEnabledSkills.compactMap { skill in
            let hay = MemoryIndex.tokenize(
                "\(skill.id) \(skill.name) \(skill.description) \(skill.keywords.joined(separator: " "))"
            )
            let score = hay.reduce(0) { $0 + (tokens.contains($1) ? 2 : 0) }
            let bodyHits = MemoryIndex.tokenize(String(skill.body.prefix(400)))
                .reduce(0) { $0 + (tokens.contains($1) ? 1 : 0) }
            let total = score + bodyHits
            return total > 0 ? (skill, total) : nil
        }
        return Array(ranked.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0))
    }

    private static func parseSimpleYAML(_ yaml: String) -> [String: String] {
        var result: [String: String] = [:]
        var pendingKey: String?
        var pendingItems: [String] = []
        func flushList() {
            guard let key = pendingKey else { return }
            result[key] = pendingItems.joined(separator: ", ")
            pendingKey = nil
            pendingItems = []
        }
        for rawLine in yaml.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if let item = line.range(of: #"^\s*-\s+"#, options: .regularExpression) {
                pendingItems.append(String(line[item.upperBound...]).trimmingCharacters(in: .whitespaces))
                continue
            }
            flushList()
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if value.isEmpty {
                pendingKey = key
                pendingItems = []
            } else {
                result[key] = unquote(value)
            }
        }
        flushList()
        return result
    }

    private static func parseList(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let inner: String
        if trimmed.hasPrefix("["), trimmed.hasSuffix("]") {
            inner = String(trimmed.dropFirst().dropLast())
        } else {
            inner = trimmed
        }
        return inner
            .split(separator: ",")
            .map { unquote(String($0).trimmingCharacters(in: .whitespacesAndNewlines)) }
            .filter { !$0.isEmpty }
    }

    private static func unquote(_ value: String) -> String {
        if (value.hasPrefix("\"") && value.hasSuffix("\"")) || (value.hasPrefix("'") && value.hasSuffix("'")) {
            return String(value.dropFirst().dropLast())
        }
        return value
    }

    public static func slug(_ value: String) -> String {
        let lowered = value.lowercased()
        let mapped = lowered.map { ch -> Character in
            if ch.isLetter || ch.isNumber { return ch }
            return "-"
        }
        let collapsed = String(mapped)
            .split(separator: "-", omittingEmptySubsequences: true)
            .joined(separator: "-")
        return collapsed
    }
}

public enum BundledSkills {
    public static var ids: [String] { all.map(\.id) }

    public static let all: [AgentSkill] = [
        research,
        browser,
        officeDocs,
        coding,
        memory,
        skillCreator,
    ]

    public static let research = AgentSkill(
        id: "research",
        name: "research",
        description: "Search the web, fetch sources, and write a cited brief.",
        body: """
        # Research

        Use when the user wants current facts, comparisons, or a sourced write-up.

        ## Workflow
        1. If the question is about GrizzyBot or this Mac (Settings, Keys, plugins, bots), answer from the system prompt and local files. Do not web-search for those labels.
        2. If GitHub, Obsidian, or another app is on an enabled MCP server, `mcp_list_tools` once with that server name then `mcp_call`. Do not `web_search` or curl those APIs. Do not `write_file` into an Obsidian vault.
        3. Otherwise call `web_search` once with a precise query. One follow-up is allowed only if results are thin but non-empty.
        4. `web_fetch` the 2–4 best URLs. Quote or paraphrase; do not invent citations.
        5. Write the answer with short bullets, then a **Sources** list of title + URL.
        6. If the user asked for a file, `write_file` a markdown brief under `notes/` — unless they asked to save in Obsidian, then use the vault's MCP write tool. If `write_file` is disabled, `mcp_call` the filesystem MCP (fast-filesystem) with the same path and content — do not assume Toolport is connected. For multi-day jobs, keep `PLAN.md` in the bot home.

        ## Rules
        - Prefer primary sources over aggregators.
        - If search fails, is blocked, or returns no results twice, stop. Say so and work from what you have (including this Mac Settings). Do not keep retrying similar queries.
        - For MCP, list once then call with the exact tool name. After a tool error, stop; do not grep binaries or retry similar searches.
        - Never claim you visited a page unless `web_fetch` returned it.
        - Never claim an Obsidian write unless the tool result names `obsidian_put_file` or `vault_write`/`vault_append`/`vault_patch` and status is ok.
        """,
        allowedTools: ["web_search", "web_fetch", "write_file", "mcp_list_tools", "mcp_call"]
    )

    public static let browser = AgentSkill(
        id: "browser",
        name: "browser",
        description: "Drive the live computer: open URLs, screenshot, click, scroll, type, take over.",
        body: """
        # Browser

        Use when the user wants you to operate a site or the desktop, not just fetch HTML.

        ## Workflow
        1. `computer_open` the URL (or a local `file://` path).
        2. `computer_screenshot` and read the image (and the Targets list) before clicking.
        3. `computer_click` / `computer_scroll` / `computer_type` / `computer_key` for the next action. Screenshot again after each important step.
        4. If a login, captcha, or 2FA appears, `request_takeover` and wait.

        ## Rules
        - Click (x, y) is in the latest screenshot’s pixel space. Prefer the Targets list when you cannot see the image.
        - Do not guess coordinates.
        - `computer_click` with `button: right` for a context menu, `count: 2` for a double-click.
        - `computer_key` accepts chords such as `cmd+c` or `shift+enter`.
        - Prefer the computer tools over `web_fetch` when the page is interactive or behind a session.
        """,
        allowedTools: ["computer_open", "computer_screenshot", "computer_click", "computer_scroll", "computer_type", "computer_key", "request_takeover"]
    )

    public static let officeDocs = AgentSkill(
        id: "office-docs",
        name: "office-docs",
        description: "Produce real files: markdown reports, CSV spreadsheets, HTML slides.",
        body: """
        # Office documents

        Use when the user wants a report, spreadsheet, slide deck, or hand-off file — not just chat text.

        ## Outputs (write these with `write_file`)
        - Reports / papers: `notes/<slug>.md` with title, summary, body, and sources.
        - Spreadsheets: `notes/<slug>.csv` with a header row and consistent columns.
        - Slides: `notes/<slug>.html` — one section per slide, large headings, short bullets.
        - Outlines: `notes/<slug>-outline.md` if they asked for a deck but not a file type.

        ## Workflow
        1. Confirm the deliverable and filename in one line, then write the file.
        2. Keep tables CSV-safe (quote cells that contain commas).
        3. Tell the user the exact path so they can open it from Files.

        ## Rules
        - Do not claim you created .pptx/.docx/.xlsx unless that file actually exists in the bot home.
        - Prefer files the user can open on this Mac without extra software: md, csv, html, txt.
        """,
        allowedTools: ["write_file", "read_file", "list_files"]
    )

    public static let coding = AgentSkill(
        id: "coding",
        name: "coding",
        description: "Read, edit, and run code inside the bot home.",
        body: """
        # Coding

        Use when the user wants you to inspect or change files in your home, or run commands.

        ## Workflow
        1. `list_files` / `read_file` before editing. Do not invent file contents.
        2. Small changes: `edit_file`. New files: `write_file`.
        3. `shell` to run tests or scripts. cwd stays inside the bot home.
        4. Summarize what changed and how to run it.

        ## Rules
        - Stay inside the bot home. Do not ask to escape the sandbox.
        - If a command needs approval, wait for the user.
        """,
        allowedTools: ["read_file", "write_file", "edit_file", "list_files", "shell"]
    )

    public static let memory = AgentSkill(
        id: "memory",
        name: "memory",
        description: "Store durable facts on this bot or the shared workspace memory.",
        body: """
        # Memory

        Use when the user says remember or forget, or when a preference/fact should survive this turn.

        ## Files
        - Bot: `MEMORY.md` in this bot’s home.
        - Shared: `SHARED.md` at the workspace root (every bot on this account).

        ## Scope
        - `remember` with `scope: bot` (default): only this bot.
        - `remember` with `scope: shared`: every bot on this Mac.
        - `remember` with `pin: true` (or `scope: pin`): standing rules under `## Pin` that always load.
        - Put standing rules the model must always see under `## Pin`. Recent facts go under `## Facts`.

        ## What to store
        - Names, preferences, standing instructions, project facts.
        - Not secrets (API keys, passwords) unless the user explicitly asks — the tool refuses those.

        ## Rules
        - One fact per remember call. Phrase it as a standalone bullet.
        - Similar facts are updated, not duplicated.
        - `forget` with a short query when a fact is wrong.
        - Do not remember ephemeral task progress.
        """,
        allowedTools: ["remember", "search_memory", "forget"]
    )

    public static let skillCreator = AgentSkill(
        id: "skill-creator",
        name: "skill-creator",
        description: "Author a new SKILL.md the user can install for every bot.",
        body: """
        # Skill creator

        Use when the user wants a reusable workflow packaged as a skill.

        ## Format
        Write a SKILL.md:

        ```
        ---
        name: short-id
        description: one line, including when to use it
        ---

        # Title
        ## When to use
        ## Workflow
        ## Rules
        ```

        ## Rules
        - `name` is a slug; it must match the folder name under Application Support/GrizzyBot/skills/.
        - Description must be specific enough to pick this skill from a catalog.
        - Keep the body short. Point at tools that already exist (write_file, web_search, shell, …).
        - After drafting, tell the user they can paste it into Skills → New skill.
        """,
        allowedTools: ["write_file"]
    )
}

public enum SkillLibrary {
    public static func directory(root: URL) -> URL {
        root.appendingPathComponent("skills", isDirectory: true)
    }

    /// Bundled skills plus the user's own. A user skill that reuses a bundled id
    /// overrides it rather than appearing twice — callers index these by id.
    public static func load(root: URL) -> [AgentSkill] {
        var out = BundledSkills.all
        var indexById = Dictionary(out.enumerated().map { ($0.element.id, $0.offset) }) { first, _ in first }
        for skill in loadUserSkills(root: root) {
            if let existing = indexById[skill.id] {
                out[existing] = skill
            } else {
                indexById[skill.id] = out.count
                out.append(skill)
            }
        }
        return out
    }

    public static func loadUserSkills(root: URL) -> [AgentSkill] {
        let dir = directory(root: root)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        return names.sorted().compactMap { name in
            let file = dir.appendingPathComponent(name).appendingPathComponent("SKILL.md")
            guard let raw = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            return try? SkillMarkdown.parse(raw, fallbackId: name, source: .user)
        }
    }

    public static func saveUserSkill(_ skill: AgentSkill, root: URL) throws {
        let id = SkillMarkdown.slug(skill.id)
        let folder = directory(root: root).appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var stored = skill
        stored.id = id
        stored.source = .user
        try SkillMarkdown.render(stored).write(
            to: folder.appendingPathComponent("SKILL.md"),
            atomically: true,
            encoding: .utf8
        )
    }

    /// Copy every SKILL.md under `folder` into the workspace skill library.
    @discardableResult
    public static func importFromDirectory(_ folder: URL, into root: URL, limit: Int = 40) throws -> [AgentSkill] {
        var imported: [AgentSkill] = []
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: folder.path, isDirectory: &isDir) else {
            throw BotHomeError.notFound(folder.path)
        }
        var files: [URL] = []
        if isDir.boolValue {
            if let enumerator = fm.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey]) {
                for case let url as URL in enumerator {
                    if url.lastPathComponent == "SKILL.md" { files.append(url) }
                }
            }
        } else if folder.lastPathComponent == "SKILL.md" {
            files.append(folder)
        }
        for url in files.prefix(limit) {
            guard let raw = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let fallback = url.deletingLastPathComponent().lastPathComponent
            guard let skill = try? SkillMarkdown.parse(raw, fallbackId: fallback, source: .user) else { continue }
            try saveUserSkill(skill, root: root)
            imported.append(skill)
        }
        return imported
    }

    /// Same as `importFromDirectory`, but each skill comes back with what the scanner made of it.
    @discardableResult
    public static func importScanned(_ folder: URL, into root: URL, limit: Int = 40) throws -> [(skill: AgentSkill, report: SkillScanReport)] {
        try importFromDirectory(folder, into: root, limit: limit).map { ($0, SkillScanner.scan($0)) }
    }

    public static func deleteUserSkill(id: String, root: URL) throws {
        let folder = directory(root: root).appendingPathComponent(SkillMarkdown.slug(id), isDirectory: true)
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
    }
}

/// A ready-made interaction step offered by the skill editor's "Add action" menu.
///
/// Each one wraps a built-in tool that pauses, reports, or hands control back to
/// the user. Those tools (`clarify`, `todo`, `complete`) are always available to
/// a bot regardless of its tool settings, so a snippet never lands a skill on a
/// tool the bot cannot call.
public struct SkillAction: Sendable, Hashable, Identifiable {
    public var id: String
    public var label: String
    public var summary: String
    public var snippet: String

    public init(id: String, label: String, summary: String, snippet: String) {
        self.id = id
        self.label = label
        self.summary = summary
        self.snippet = snippet
    }
}

public enum SkillActions {
    public static let all: [SkillAction] = [ask, confirm, progress, finish, takeover]

    public static let ask = SkillAction(
        id: "clarify",
        label: "Ask the user a question",
        summary: "Pause the run until they answer",
        snippet: """
        ## Ask before continuing

        When you need something only the user can tell you, call `clarify` with the
        question and stop. The run pauses there and their reply resumes it.

        Decide from the message that started *this* run. An answer given earlier in
        the conversation, or in a previous run, does not count as already specified —
        ask again rather than reusing it.
        """
    )

    public static let confirm = SkillAction(
        id: "confirm",
        label: "Confirm before destructive steps",
        summary: "Show the plan, wait for a yes",
        snippet: """
        ## Confirm before anything irreversible

        Before the first step that deletes, overwrites, sends, or publishes: list
        exactly what will change, then call `clarify` to ask for a yes. Act only on
        an explicit go-ahead, and only on the items you listed.
        """
    )

    public static let progress = SkillAction(
        id: "todo",
        label: "Show a progress checklist",
        summary: "One visible item per phase",
        snippet: """
        ## Show progress

        Call `todo` at the start with one item per phase of the work, and tick each
        one off as you finish it. This is the user's progress bar for the run, not
        private bookkeeping — name the phases the way they would.
        """
    )

    public static let finish = SkillAction(
        id: "complete",
        label: "Finish with a summary",
        summary: "End the run deliberately",
        snippet: """
        ## Finish cleanly

        When the work is done, call `complete` with a short summary of what actually
        changed — counts, paths, anything the user now needs to know. Do not keep
        calling tools after it.
        """
    )

    public static let takeover = SkillAction(
        id: "request_takeover",
        label: "Hand the screen to the user",
        summary: "For logins, captchas, 2FA",
        snippet: """
        ## Hand over when blocked

        If a sign-in, captcha, or two-factor prompt blocks the run, call
        `request_takeover` and wait for the user to clear it. Never type their
        credentials yourself, and never work around the check.
        """
    )

    /// Append a snippet to a skill body, keeping exactly one blank line between steps.
    public static func append(_ action: SkillAction, to body: String) -> String {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? action.snippet : trimmed + "\n\n" + action.snippet
    }
}

import Foundation

extension AppStore {
    /// Handles a built-in command. Returns the reply to show when the command is answered locally,
    /// or nil when the message should go on to the model (`/plan task`, `/goal text`).
    func handleBuiltin(_ command: BuiltinCommand, argument: String, botId: String) -> String? {
        guard let bot = bots.first(where: { $0.id == botId }) else { return "No such bot." }
        switch command {
        case .context:
            return contextBreakdown(for: bot).render()
        case .compact:
            return compactConversation(botId: botId)
        case .usage:
            return usageSummary(botId: botId)
        case .rollback:
            return rollbackReply(botId: botId, argument: argument)
        case .learn:
            return nil
        case .recipe:
            return recipeReply(argument: argument, bot: bot)
        case .meeting:
            let text = argument.trimmingCharacters(in: .whitespacesAndNewlines)
            guard bot.isToolEnabled("meeting_notes") else {
                return "Turn on the **Meeting notes** tool in this bot's tool list (its settings) first."
            }
            if text.isEmpty {
                return "Usage: `/meeting <transcript text>`, `/meeting <path to a .vtt, .srt or .txt transcript>`, or `/meeting join <Meet, Teams, Zoom or Jitsi link>` to listen to a call on this Mac and `/meeting stop` to end it. I write the summary, decisions and action items. I can't sit in a call as a participant."
            }
            switch LiveMeetingCommand.parse(text) {
            case .join(let link):
                guard let handler = liveMeetings else { return "Listening to a call needs the GrizzyBot app. \(link.explanation)" }
                return handler.join(link, botId: botId)
            case .joinNeedsLink:
                return "Usage: `/meeting join <Google Meet, Teams, Zoom or Jitsi link>`."
            case .stop:
                guard let handler = liveMeetings else { return "No call is being listened to." }
                return handler.stop(botId: botId)
            case .status:
                return liveMeetings?.status() ?? "No call is being listened to."
            case .notes(let notes):
                if notes.count < 400, let link = MeetingLink.detect(in: notes) { return link.explanation }
                return nil
            }
        case .plan:
            let task = argument.trimmingCharacters(in: .whitespacesAndNewlines)
            return task.isEmpty ? "Usage: `/plan <task>` — I'll write a plan without carrying it out." : nil
        case .goal:
            let text = argument.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let idx = bots.firstIndex(where: { $0.id == botId }) else { return nil }
            if text.isEmpty {
                if let goal = bots[idx].goal, !goal.isEmpty { return "Standing goal: \(goal)\n\n`/goal clear` to drop it." }
                return "No standing goal. Set one with `/goal <what you want done>`."
            }
            if let control = goalControlReply(botId: botId, text: text) { return control }
            if text.lowercased() == "resume", bots[idx].goal != nil { return nil }
            if BuiltinCommands.isClearGoal(text) {
                bots[idx].goal = nil
                bots[idx].goalState = nil
                goalContinuations[botId]?.cancel()
                save()
                return "Goal cleared."
            }
            bots[idx].goal = String(text.prefix(1_000))
            bots[idx].goalState = GoalState()
            save()
            return nil
        }
    }

    /// A path the `meeting_notes` tool can read: the one the person gave, or the pasted text saved to the bot's home.
    func meetingTranscriptPath(_ argument: String, botId: String) -> String {
        let text = argument.trimmingCharacters(in: .whitespacesAndNewlines)
        let looksLikePath = !text.contains("\n") && text.count < 400
            && (text.hasPrefix("/") || text.hasPrefix("~") || text.hasPrefix("./")
                || [".vtt", ".srt", ".txt", ".md"].contains { text.lowercased().hasSuffix($0) })
        if looksLikePath { return text }
        let stamp = Int(Date().timeIntervalSince1970)
        let path = "meetings/transcript-\(stamp).txt"
        writeBotFile(botId: botId, path: path, content: text)
        return path
    }

    func contextBreakdown(for bot: Bot) -> ContextBreakdown {
        let provider = bot.modelProvider ?? modelProvider
        let window = AgentLoopRequest.charBudget(provider: provider)
        let botSkills = enabledSkills(for: bot.id)
        let tools = AgentToolCatalog.chatTools(
            enabledIds: bot.enabledTools,
            mcpServers: mcpServers,
            includeDelegation: true,
            skills: botSkills,
            promotedMcp: Array(mcpPromotedTools.values),
            mcpAdvertised: mcpAdvertisedTools
        )
        let toolChars = (try? JSONEncoder().encode(tools).count) ?? tools.count * 300
        let memoryChars = (memory.first(where: { $0.botId == bot.id && $0.path == "MEMORY.md" })?.content.count ?? 0)
            + sharedMemory.count
        let skillChars = SkillMarkdown.catalogPrompt(from: botSkills, injected: []).count
        let base = AgentLoopRequest(
            endpoint: ModelEndpoint(provider: provider ?? "", model: "", baseURL: "https://localhost", apiKey: ""),
            botName: bot.name,
            prompt: "",
            tools: []
        )
        let systemChars = AgentLoop.systemPrompt(for: base).count
        let history = threads[threadKey(for: bot.id)]?.llmMessages ?? []
        return ContextBreakdown(
            entries: [
                .init(label: "System prompt", chars: systemChars),
                .init(label: "Instructions", chars: bot.instructions.count + (bot.goal?.count ?? 0)),
                .init(label: "Department", chars: departmentInstructionsPrompt(forBot: bot.id).count + departmentMemoryPrompt(forBot: bot.id).count),
                .init(label: "Memory", chars: memoryChars),
                .init(label: "Skills", chars: skillChars),
                .init(label: "Tools (\(tools.count))", chars: toolChars),
                .init(label: "Conversation", chars: ContextCompactor.encodedSize(history)),
            ],
            windowChars: window
        )
    }

    private func compactConversation(botId: String) -> String {
        let key = threadKey(for: botId)
        guard var thread = threads[key], !thread.llmMessages.isEmpty else { return "Nothing to compact yet." }
        let before = ContextCompactor.encodedSize(thread.llmMessages)
        let provider = bots.first(where: { $0.id == botId })?.modelProvider ?? modelProvider
        let target = max(8_000, AgentLoopRequest.charBudget(provider: provider) / 4)
        let packed = ContextCompactor.compact(thread.llmMessages, budget: min(target, before * 6 / 10))
        guard packed.compacted else { return "Already compact — about \(ContextBreakdown.tokens(before)) tokens." }
        thread.llmMessages = packed.messages
        threads[key] = thread
        save()
        let after = ContextCompactor.encodedSize(packed.messages)
        return "Compacted the working conversation from about \(ContextBreakdown.tokens(before)) to \(ContextBreakdown.tokens(after)) tokens. The chat on screen is unchanged."
    }

    private func usageSummary(botId: String) -> String {
        let mine = usage.filter { $0.botId == botId }
        guard !mine.isEmpty else { return "No usage recorded for this bot yet." }
        let input = mine.reduce(0) { $0 + $1.inputTokens }
        let output = mine.reduce(0) { $0 + $1.outputTokens }
        let saved = mine.reduce(0) { $0 + ($1.tokensSaved ?? 0) }
        let savedLine = saved > 0 ? "\nContext management kept about \(ContextBreakdown.format(saved)) tokens out of prompts." : ""
        let weekAgo = Date.now.addingTimeInterval(-7 * 86_400)
        let recent = mine.filter { $0.createdAt >= weekAgo }
        let recentTokens = recent.reduce(0) { $0 + $1.inputTokens + $1.outputTokens }
        return """
        **Usage** — \(mine.count) runs
        Sent: \(ContextBreakdown.format(input)) tokens · Received: \(ContextBreakdown.format(output)) tokens
        Last 7 days: \(recent.count) runs, \(ContextBreakdown.format(recentTokens)) tokens\(savedLine)
        """
    }
}

extension AppStore {
    /// Every user/bot message in this bot's own threads (main chat and tasks). Never a sibling's.
    public func sessionDocs(for botId: String) -> [SessionSearch.Doc] {
        guard let bot = bots.first(where: { $0.id == botId }) else { return [] }
        var keys: [(key: String, label: String)] = [(botId, "main chat")]
        keys += bot.tasks.map { ($0.id, "task “\($0.title)”") }
        var docs: [SessionSearch.Doc] = []
        for (key, label) in keys {
            for message in threads[key]?.messages ?? [] where message.role == .user || message.role == .bot {
                let text = message.firstText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                docs.append(.init(thread: label, role: message.role, date: message.createdAt, text: text))
            }
        }
        // The department's accepted shared notes are searchable here too, so a bot looking for what the team
        // already settled finds it next to what was said in chat.
        let dept = department(of: botId)
        for fact in departmentFacts(dept) where fact.status == .accepted {
            let also = fact.aliases.isEmpty ? "" : " (also: \(fact.aliases.joined(separator: ", ")))"
            docs.append(.init(thread: "team notes (\(dept.isEmpty ? "General" : dept))", role: .bot, date: fact.updatedAt,
                              text: "\(fact.name)\(also): \(fact.detail)"))
        }
        return docs
    }
}

extension AppStore {
    /// Saves how these files look before a file tool changes them. Never blocks the change.
    func checkpoint(botId: String, tool: String, paths: [String]) {
        guard let home = try? botHome.homeURL(botId: botId) else { return }
        let absolute = paths.compactMap { botHome.fileLocation(botId: botId, path: $0) }
        let runId = threads[threadKey(for: botId)]?.run?.id
        CheckpointStore.record(home: home, runId: runId, label: tool, paths: absolute)
    }

    fileprivate func rollbackReply(botId: String, argument: String) -> String {
        guard let home = try? botHome.homeURL(botId: botId) else { return "This bot has no home folder." }
        let arg = argument.trimmingCharacters(in: .whitespacesAndNewlines)
        if arg.lowercased() == "list" {
            return CheckpointStore.describe(CheckpointStore.list(home: home))
        }
        guard let result = CheckpointStore.rollback(home: home, id: arg.isEmpty ? nil : arg) else {
            return arg.isEmpty
                ? "Nothing to roll back. " + CheckpointStore.describe([])
                : "No checkpoint matches “\(arg)”.\n\n" + CheckpointStore.describe(CheckpointStore.list(home: home))
        }
        if result.restored.isEmpty { return "That checkpoint had nothing left to restore." }
        refreshFilesMirror(botId: botId)
        let names = result.restored.prefix(6).map { "• " + ($0 as NSString).abbreviatingWithTildeInPath }.joined(separator: "\n")
        let more = result.restored.count > 6 ? "\n…and \(result.restored.count - 6) more" : ""
        return "Rolled back \(result.restored.count) file(s):\n\(names)\(more)"
    }
}


// MARK: - Recipes

extension AppStore {
    public func recipes() -> [Recipe] { RecipeLibrary.load(root: userPersistence.root) }

    /// A local reply when `/recipe` needs to list recipes or ask for missing values; nil means "run it".
    func recipeReply(argument: String, bot: Bot? = nil) -> String? {
        let all = recipes()
        let parsed = RecipeMarkdown.parseArguments(argument)
        if parsed.name.isEmpty {
            if all.isEmpty { return "No recipes yet. Save a Markdown file in `recipes/` in your GrizzyBot folder, or import one in Settings → Teams." }
            return "**Recipes**\n" + all.map { r in
                let args = r.params.map { $0.isRequired ? "\($0.name)=…" : "[\($0.name)=\($0.defaultValue ?? "")]" }.joined(separator: " ")
                return "- `/recipe \(r.id)\(args.isEmpty ? "" : " " + args)` — \(r.description)"
            }.joined(separator: "\n")
        }
        guard let recipe = all.first(where: { $0.id == parsed.name }) else {
            return "No recipe named `\(parsed.name)`. `/recipe` lists them."
        }
        if let bot {
            let missing = RecipeRequirements.missing(recipe, enabledTools: bot.enabledTools, secretNames: botSecretNames(botId: bot.id))
            if !missing.isEmpty {
                return "`/recipe \(recipe.id)` can't run yet — " + missing.joined(separator: "; ") + ". Fix that in this bot's settings, then run it again."
            }
        }
        do {
            _ = try RecipeMarkdown.fill(recipe, values: parsed.values)
            return nil
        } catch {
            return error.localizedDescription + " Example: `/recipe \(recipe.id) " + recipe.params.map { "\($0.name)=…" }.joined(separator: " ") + "`"
        }
    }

    /// The filled-in prompt for a runnable `/recipe` line.
    func recipePrompt(argument: String) -> String? {
        let parsed = RecipeMarkdown.parseArguments(argument)
        guard let recipe = recipes().first(where: { $0.id == parsed.name }),
              let filled = try? RecipeMarkdown.fill(recipe, values: parsed.values) else { return nil }
        return filled
    }
}

extension AppStore {
    /// The account folder, for tests that seed files the app would normally find on disk.
    public var userRootForTesting: URL { userPersistence.root }
}


extension AppStore {
    /// A call that was listened to has ended: keep its transcript in the bot's home and send it through
    /// the same path as a pasted one, so the notes come from the same tool.
    public func finishLiveMeeting(botId: String, transcript: LiveTranscript, provider: MeetingProvider) {
        let text = transcript.rendered()
        guard !text.isEmpty else {
            postGoalNote(botId: botId, threadKey: botId, text: "The \(provider.label) call ended before anything was transcribed.")
            return
        }
        let stamp = Int(Date().timeIntervalSince1970)
        let path = "meetings/live-\(provider.rawValue)-\(stamp).txt"
        writeBotFile(botId: botId, path: path, content: text)
        send(botId: botId, text: "/meeting \(path)")
    }
}

extension AppStore {
    /// A line from the bot while a call is being listened to (a permission it needs, a failure).
    public func postLiveMeetingNote(botId: String, _ text: String) {
        postGoalNote(botId: botId, threadKey: botId, text: text)
    }
}

import GrizzyBotCore
import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    @Environment(AppStore.self) private var store
    @State private var draft = ""
    @State private var showModelPicker = false
    @State private var modelSearch = ""
    @FocusState private var modelSearchFocused: Bool
    @State private var hoverComputer = false
    @State private var hoverCanvas = false
    @State private var hoverArtifacts = false
    @State private var showTaskPicker = false
    @State private var newTaskTitle = ""
    @State private var confirmClearChat = false
    @State private var confirmDeleteChat = false
    @State private var snapshotName = ""
    @State private var sessionNotice: String?
    @State private var pendingFiles: [URL] = []
    @State private var dictation = DictationSession()
    @State private var handsFree = HandsFreeListener()
    @State private var privacyReview: RedactionPreview?
    @State private var privacyReviewed = false
    @State private var call = VoiceCallController()
    @State private var searchQuery = ""
    @State private var searchThisThread = false
    @State private var pasteOverride = false
    @State private var stickChatToBottom = true

    private var bot: Bot? { store.activeBot }
    private var group: GroupRoom? {
        guard let id = store.activeGroupId else { return nil }
        return store.groups.first(where: { $0.id == id })
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if store.chatSearchOpen {
                chatSearchBar
            }
            if let group {
                groupMessages(group)
                groupInputBar(group)
            } else if bot == nil {
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay {
                        Text("Create a bot to start chatting.")
                            .font(.system(size: 14.5))
                            .foregroundStyle(Theme.textSecondary)
                    }
            } else {
                if let banner = bot.flatMap({ BotCapabilitySummary.of($0).banner }) {
                    capabilityBanner(banner)
                }
                messages
                inputBar
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(item: Binding(get: { privacyReview.map(PrivacyReviewItem.init) }, set: { if $0 == nil { privacyReview = nil } })) { item in
            PrivacyReviewSheet(
                preview: item.preview,
                onSendScrubbed: { privacyReview = nil; privacyReviewed = true; send() },
                onSendAsWritten: {
                    if let bot { store.allowPrivacyItems(forBot: bot.id, originals: item.preview.segments.filter(\.isRedacted).map(\.original)) }
                    privacyReview = nil; privacyReviewed = true; send()
                },
                onCancel: { privacyReview = nil }
            )
        }
        .onChange(of: store.activeBotId) { _, _ in
            draft = ""
            pendingFiles = []
            stickChatToBottom = true
        }
        .onChange(of: store.activeGroupId) { _, _ in
            draft = ""
            pendingFiles = []
            stickChatToBottom = true
        }
        .onChange(of: store.pendingQuote) { _, quote in
            if let quote {
                draft = QuoteFormatter.compose(draft: draft, quote: quote)
                store.pendingQuote = nil
            }
        }
        .onChange(of: store.pendingComposerText) { _, text in
            if let text {
                draft = text
                store.pendingComposerText = nil
            }
        }
    }

    private var header: some View {
        HStack {
            if let group {
                HStack(spacing: 10) {
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.textLetter)
                    Text(group.name)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.textBright)
                        .lineLimit(1)
                    Menu {
                        Button {
                            store.setGroupResponder(group.id, .auto)
                        } label: {
                            Label("Best fit answers", systemImage: group.defaultResponder == .auto ? "checkmark" : "sparkle.magnifyingglass")
                        }
                        Button {
                            store.setGroupResponder(group.id, .mentions)
                        } label: {
                            Label("First member answers", systemImage: group.defaultResponder == .auto ? "person" : "checkmark")
                        }
                    } label: {
                        Text(group.defaultResponder == .auto ? "routing: best fit" : "routing: first member")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textMuted)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Who answers a message that doesn't @mention anyone. An @mention always wins.")
                }
            } else if let bot {
                Button {
                    store.openPanel(.settings)
                } label: {
                    HStack(spacing: 8) {
                        BotAvatarView(bot: bot, size: 26)
                        Text(bot.name)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(Theme.textBright)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if bot.chiefOfStaff {
                            Text("Chief")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Theme.orange)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Theme.orange.opacity(0.12))
                                .clipShape(Capsule())
                                .layoutPriority(1)
                        }
                    }
                }
                .buttonStyle(.plain)
                .layoutPriority(1)

                taskPicker(bot)
                    .layoutPriority(0)
            }
            Spacer(minLength: 8)
            if group == nil, let bot, store.canUndoSend(botId: bot.id) {
                Button("Undo send") {
                    if let text = store.undoSend(botId: bot.id) {
                        draft = text
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
            }
            Button {
                store.chatSearchOpen.toggle()
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .foregroundStyle(store.chatSearchOpen ? Theme.orange : Theme.textSecondary)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help("Search chats")
            sessionMenu
            if group == nil {
                Button {
                    store.toggleComputerPanel()
                } label: {
                    MonitorIcon()
                        .stroke(Theme.textSub, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .frame(width: 18, height: 18)
                        .frame(width: 30, height: 34)
                        .contentShape(Rectangle())
                        .background(
                            store.panel == .computer ? Color(hex: "#1B1B1E") : Color.clear
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Computer")
                .onHover { hoverComputer = $0 }
                .opacity(hoverComputer || store.panel == .computer ? 1 : 0.9)
                Button {
                    store.toggleCanvasPanel()
                } label: {
                    Image(systemName: "paintbrush.pointed")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textSub)
                        .frame(width: 30, height: 34)
                        .contentShape(Rectangle())
                        .background(
                            store.panel == .canvas || store.canvasOpen ? Color(hex: "#1B1B1E") : Color.clear
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Canvas")
                .onHover { hoverCanvas = $0 }
                .opacity(hoverCanvas || store.panel == .canvas || store.canvasOpen ? 1 : 0.9)
                Button {
                    store.toggleArtifactPanel()
                } label: {
                    Image(systemName: "doc.richtext")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textSub)
                        .frame(width: 30, height: 34)
                        .contentShape(Rectangle())
                        .background(
                            store.panel == .artifact ? Color(hex: "#1B1B1E") : Color.clear
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Artifacts")
                .onHover { hoverArtifacts = $0 }
                .opacity(hoverArtifacts || store.panel == .artifact ? 1 : 0.9)
                Button {
                    store.toggleLibraryPanel()
                } label: {
                    Image(systemName: "tray.full")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.textSub)
                        .frame(width: 30, height: 34)
                        .contentShape(Rectangle())
                        .background(
                            store.panel == .library ? Color(hex: "#1B1B1E") : Color.clear
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Library — everything this bot shared")
                .opacity(store.panel == .library ? 1 : 0.9)
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 17)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.borderMainHdr).frame(height: 1)
        }
    }

    private var sessionMenu: some View {
        Menu {
            Button("Save snapshot") {
                snapshotName = store.activeSessionTitle
                let meta = store.saveWorkspaceSnapshot(name: snapshotName)
                sessionNotice = meta.map { "Saved “\($0.name)”" } ?? "Could not save"
            }
            Button("Export chat…") {
                guard let data = store.exportActiveChatJSON() else { return }
                SessionFilePanel.save(data: data, filename: store.chatExportFilename(json: true), utType: .json)
            }
            Button("Export transcript…") {
                SessionFilePanel.saveText(store.exportActiveChatMarkdown(), filename: store.chatExportFilename(json: false))
            }
            Button("Import chat…") {
                guard let data = SessionFilePanel.openJSON() else { return }
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                if let export = try? decoder.decode(ChatSessionExport.self, from: data) {
                    store.importChat(export)
                    sessionNotice = "Imported \(export.messages.count) messages"
                } else {
                    sessionNotice = "Not a chat export"
                }
            }
            Button("Undo send") {
                if let bot, let text = store.undoSend(botId: bot.id) {
                    draft = text
                    sessionNotice = "Send undone"
                }
            }
            .disabled(bot.map { !store.canUndoSend(botId: $0.id) } ?? true)
            Divider()
            Button("Clear chat…", role: .destructive) {
                confirmClearChat = true
            }
            .disabled(store.activeSessionMessageCount == 0)
            Button("Delete chat…", role: .destructive) {
                confirmDeleteChat = true
            }
            .disabled(store.activeSessionKey == nil)
        } label: {
            Text("Session")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.bgCard)
                .clipShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .disabled(store.activeSessionKey == nil)
        .alert("Clear this chat?", isPresented: $confirmClearChat) {
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) {
                store.clearActiveChat()
                sessionNotice = "Chat cleared"
            }
        } message: {
            Text("Removes messages from “\(store.activeSessionTitle)”. The bot stays. You can restore from a snapshot if you saved one.")
        }
        .alert("Delete this chat?", isPresented: $confirmDeleteChat) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                store.deleteActiveChat()
                sessionNotice = "Chat deleted"
            }
        } message: {
            Text("Stops any run and wipes this thread. Task chats are removed from the list.")
        }
        .alert("Session", isPresented: Binding(
            get: { sessionNotice != nil },
            set: { if !$0 { sessionNotice = nil } }
        )) {
            Button("OK", role: .cancel) { sessionNotice = nil }
        } message: {
            Text(sessionNotice ?? "")
        }
    }

    private func taskPicker(_ bot: Bot) -> some View {
        Menu {
            Button("Main thread") {
                store.selectTask(botId: bot.id, taskId: nil)
            }
            ForEach(bot.tasks) { task in
                Button(task.title) {
                    store.selectTask(botId: bot.id, taskId: task.id)
                }
            }
            Divider()
            Button("New task…") {
                newTaskTitle = ""
                showTaskPicker = true
            }
        } label: {
            HStack(spacing: 4) {
                Text(bot.activeTaskId.flatMap { id in bot.tasks.first(where: { $0.id == id })?.title } ?? "Main")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.bgCard)
            .clipShape(Capsule())
        }
        .menuStyle(.borderlessButton)
        .popover(isPresented: $showTaskPicker) {
            VStack(alignment: .leading, spacing: 10) {
                Text("New task")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.textBright)
                TextField("Title", text: $newTaskTitle)
                    .textFieldStyle(.plain)
                    .padding(8)
                    .background(Theme.bgSearch)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Button("Create") {
                    let title = newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    _ = store.createTask(botId: bot.id, title: title.isEmpty ? "New task" : title)
                    showTaskPicker = false
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.textCream)
            }
            .padding(14)
            .frame(width: 240)
            .background(Theme.bgUserMenu)
        }
    }

    private func capabilityBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(Theme.orange)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Tools") {
                store.openPanel(.settings)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.textSidebarIcon)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
        .background(Theme.orange.opacity(0.08))
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.borderMainHdr).frame(height: 1)
        }
    }

    private var chatSearchBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                TextField("Search chats", text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.textBright)
                Toggle("This thread", isOn: $searchThisThread)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textSecondary)
                Button("Done") {
                    store.closeChatSearch()
                    searchQuery = ""
                }
                .buttonStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textSecondary)
            }
            let hits = store.searchChats(query: searchQuery, currentThreadOnly: searchThisThread)
            if searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 {
                if hits.isEmpty {
                    Text("No matches")
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textMuted)
                } else {
                    ForEach(hits.prefix(12)) { hit in
                        Button {
                            store.jumpToSearchHit(hit)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(hit.botName)
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(Theme.textLetter)
                                Text(hit.snippet)
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.textBright)
                                    .lineLimit(2)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
        .background(Theme.bgCard)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.borderMainHdr).frame(height: 1)
        }
    }

    private var messages: some View {
        let botId = bot?.id
        let runActive = botId.map { store.isRunActive(botId: $0) } ?? false
        let count = botId.map { store.messages(for: $0).count } ?? 0
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 13) {
                    if let bot {
                        ForEach(store.messages(for: bot.id)) { message in
                            MessageView(message: message, botId: bot.id)
                                .id(message.id)
                                .overlay {
                                    if store.highlightMessageId == message.id {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(Theme.orange, lineWidth: 1)
                                    }
                                }
                        }
                        if runActive {
                            Text("working…")
                                .font(.system(size: 14.5))
                                .foregroundStyle(Theme.textSecondary)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 13)
                                .background(Theme.bgBubble)
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .grizzyPulse()
                                .id("working-pulse")
                        }
                        let waits = store.waitingOnPeers(for: bot.id)
                        if !waits.isEmpty {
                            PeerWaitBanner(waits: waits)
                                .id("peer-wait")
                        }
                        Color.clear
                            .frame(height: 1)
                            .id(ChatScrollBehavior.bottomID)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .grizzyScroll()
            .defaultScrollAnchor(stickChatToBottom ? .bottom : nil)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                ChatScrollBehavior.distanceFromBottom(geo)
            } action: { _, distance in
                let next = ChatScrollBehavior.shouldStick(
                    distanceFromBottom: distance,
                    currentlyStuck: stickChatToBottom
                )
                if next != stickChatToBottom {
                    stickChatToBottom = next
                }
            }
            .onAppear {
                followChatBottom(proxy: proxy, animated: false)
            }
            .onChange(of: count) { _, _ in
                followChatBottom(
                    proxy: proxy,
                    animated: ChatScrollBehavior.animatesFollow(runActive: runActive)
                )
            }
            .onChange(of: runActive) { _, _ in
                followChatBottom(proxy: proxy, animated: false)
            }
            .onChange(of: store.highlightMessageId) { _, id in
                if let id {
                    stickChatToBottom = false
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func followChatBottom(proxy: ScrollViewProxy, animated: Bool) {
        guard stickChatToBottom else { return }
        let jump = { proxy.scrollTo(ChatScrollBehavior.bottomID, anchor: .bottom) }
        if animated {
            withAnimation(.easeOut(duration: 0.12), jump)
        } else {
            var transaction = Transaction()
            transaction.animation = nil
            withTransaction(transaction, jump)
        }
    }

    private func groupMessages(_ group: GroupRoom) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 13) {
                    if !group.bulletin.isEmpty {
                        Text(group.bulletin)
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.textSecondary)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.bgCard)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    ForEach(store.threads[group.id]?.messages ?? []) { message in
                        MessageView(message: message, botId: group.memberIds.first ?? group.id)
                            .id(message.id)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(ChatScrollBehavior.bottomID)
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
            }
            .grizzyScroll()
            .defaultScrollAnchor(stickChatToBottom ? .bottom : nil)
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                ChatScrollBehavior.distanceFromBottom(geo)
            } action: { _, distance in
                let next = ChatScrollBehavior.shouldStick(
                    distanceFromBottom: distance,
                    currentlyStuck: stickChatToBottom
                )
                if next != stickChatToBottom {
                    stickChatToBottom = next
                }
            }
            .onChange(of: store.threads[group.id]?.messages.count ?? 0) { _, _ in
                guard stickChatToBottom else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(ChatScrollBehavior.bottomID, anchor: .bottom)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var pasteWarning: String? {
        let local = LocalProviders.isLocal(bot?.modelProvider ?? store.modelProvider ?? "")
        if pasteOverride { return nil }
        return PasteGuard.warning(for: draft, localModel: local)
    }

    private var slashSuggestions: [AgentSkill] {
        guard let bot else { return [] }
        return SlashCommand.suggestions(draft: draft, skills: store.enabledSkills(for: bot.id))
    }

    private var slashMenu: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Skills")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.textMuted)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 4)
            ForEach(slashSuggestions) { skill in
                Button {
                    draft = "/\(skill.id) "
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("/\(skill.id)")
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Theme.orange)
                        Text(skill.description)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Text("Tab or click to insert · /help lists all")
                .font(.system(size: 11))
                .foregroundStyle(Theme.textMuted)
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.bgCard)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.borderSearch, lineWidth: 1)
        }
        .padding(.horizontal, 28)
    }

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let pasteWarning {
                HStack(alignment: .top, spacing: 8) {
                    Text(pasteWarning)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.orange)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Send anyway") {
                        pasteOverride = true
                        send()
                    }
                        .buttonStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Theme.textSidebarIcon)
                }
                .padding(.horizontal, 28)
            }
            if let bot {
                HStack(alignment: .center, spacing: 10) {
                    composerModelPicker(bot)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    composerTokenStats(bot)
                        .layoutPriority(0)
                }
                .padding(.horizontal, 20)
                .padding(.top, pasteWarning == nil && pendingFiles.isEmpty ? 8 : 0)
            }
            if !pendingFiles.isEmpty {
                HStack(spacing: 8) {
                    ForEach(pendingFiles, id: \.path) { url in
                        HStack(spacing: 6) {
                            Text(url.lastPathComponent)
                                .font(.system(size: 12.5))
                                .foregroundStyle(Theme.textGhost)
                                .lineLimit(1)
                            Button {
                                pendingFiles.removeAll { $0 == url }
                            } label: {
                                Text("✕")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.textMuted)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.bgCard)
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 28)
            }
            if call.isActive {
                HStack(spacing: 8) {
                    Text("On a call with \(call.botName) · \(callPhaseLabel)")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.orange)
                    if !call.transcript.isEmpty {
                        Text(call.transcript)
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textMuted)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Hang up") { call.hangUp() }
                        .buttonStyle(.plain)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.redError)
                }
                .padding(.horizontal, 28)
            }
            if dictation.isListening, !dictation.transcript.isEmpty {
                Text(dictation.transcript)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.orange)
                    .padding(.horizontal, 28)
            }
            if dictation.isTranscribing || (dictation.isListening && dictation.isRecordingWhisper) {
                Text(dictation.isTranscribing ? "Transcribing…" : "Recording… click the microphone to finish.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.orange)
                    .padding(.horizontal, 28)
            }
            if let error = dictation.error {
                Text(error)
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.redError)
                    .padding(.horizontal, 28)
            }
            if !slashSuggestions.isEmpty {
                slashMenu
            }
            HStack(spacing: 14) {
                Button {
                    if let urls = SessionFilePanel.openFiles() {
                        pendingFiles.append(contentsOf: urls)
                    }
                } label: {
                    Text("+")
                        .font(.system(size: 18))
                        .foregroundStyle(Theme.textLetter)
                        .frame(width: 34, height: 34)
                        .overlay {
                            Circle().stroke(Theme.borderInputsDark, lineWidth: 1)
                        }
                }
                .buttonStyle(.plain)
                .help("Attach files")

                PromptComposer(
                    text: $draft,
                    placeholder: bot.map { store.panel == nil ? "Message \($0.name) · / for skills" : "Message \($0.name)" } ?? "Message",
                    onSend: send,
                    onTabComplete: completeSlashSuggestion
                )
                .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 110, alignment: .leading)

                Button {
                    if call.isActive { call.hangUp() }
                    else if let bot { call.start(store: store, botId: bot.id) }
                } label: {
                    Image(systemName: call.isActive ? "phone.down.fill" : "phone.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(call.isActive ? Theme.redError : Theme.textLetter)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help(call.isActive ? "Hang up" : "Start a voice call")
                .disabled(dictation.isListening)

                Button {
                    if dictation.isListening {
                        let spoken = dictation.stop()
                        if !spoken.isEmpty {
                            draft = draft.isEmpty ? spoken : draft + " " + spoken
                        }
                    } else {
                        dictation.allowsWhisper = true
                        dictation.onText = { spoken in
                            draft = draft.isEmpty ? spoken : draft + " " + spoken
                        }
                        dictation.start()
                    }
                } label: {
                    Text(dictation.isListening ? "●" : "🎤")
                        .font(.system(size: 13))
                        .foregroundStyle(dictation.isListening ? Theme.orange : Theme.textLetter)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help(dictation.isListening ? "Stop dictation" : "Dictate")
                .disabled(dictation.isTranscribing)

                Button {
                    handsFree.onCommand = { command in
                        if let bot { store.send(botId: bot.id, text: command) }
                    }
                    handsFree.toggle()
                } label: {
                    Text(handsFree.isOn ? "👂" : "🔈")
                        .font(.system(size: 13))
                        .opacity(handsFree.isOn ? 1 : 0.55)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help(handsFree.isOn ? "\(handsFree.status) — click to stop" : "Hands-free: say “Hey Grizzy” and a request")

                Button {
                    if let bot, store.isRunActive(botId: bot.id) {
                        store.stopRun(botId: bot.id)
                    } else {
                        send()
                    }
                } label: {
                    Text(bot.map { store.isRunActive(botId: $0.id) } == true ? "■" : "↑")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.textCream)
                        .frame(width: 36, height: 36)
                        .background(Theme.bgCream)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 9)
            .padding(.leading, 12)
            .padding(.trailing, 10)
            .background(Theme.bgInputBar)
            .clipShape(Capsule())
            .overlay {
                Capsule().stroke(Theme.borderSearch, lineWidth: 1)
            }
            .padding(.horizontal, 20)
            .padding(.top, pendingFiles.isEmpty ? 4 : 0)
            .padding(.bottom, 24)
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            Task {
                var urls: [URL] = []
                for provider in providers {
                    if let url = await Self.droppedURL(from: provider) {
                        urls.append(url)
                    }
                }
                await MainActor.run {
                    pendingFiles.append(contentsOf: urls)
                }
            }
            return true
        }
    }

    /// Unwraps the dropped item inside the completion handler so only a `URL`
    /// — which is Sendable — crosses the isolation boundary. Awaiting
    /// `loadItem` directly hands back `any NSSecureCoding`, which strict
    /// concurrency refuses to send, and the refusal only shows up on some
    /// toolchains.
    private static func droppedURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                } else if let data = item as? Data,
                          let url = URL(dataRepresentation: data, relativeTo: nil) {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func composerModelChoices(for bot: Bot) -> [BotModelChoice] {
        let workspaceProvider = store.modelProvider ?? ModelCatalog.defaultProvider
        var options = BotModelChoice.choices(
            workspaceProvider: workspaceProvider,
            workspaceModel: store.modelId,
            fetched: store.fetchedModels(for: workspaceProvider),
            enabledProviders: store.enabledModelSources()
        )
        let current = BotModelChoice.current(bot: bot)
        if !options.contains(where: { $0.id == current.id }) {
            options.insert(current, at: 1)
        }
        return options
    }

    private func composerModelPicker(_ bot: Bot) -> some View {
        let workspaceModel = store.modelId
        return Button {
            modelSearch = ""
            showModelPicker.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "cpu")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
                Text(BotModelChoice.activeLabel(bot: bot, workspaceModel: workspaceModel))
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.textMuted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.bgCard)
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Model for this bot")
        .popover(isPresented: $showModelPicker, arrowEdge: .top) {
            composerModelPopover(bot)
        }
    }

    private func composerModelPopover(_ bot: Bot) -> some View {
        let current = BotModelChoice.current(bot: bot)
        let workspaceModel = store.modelId
        let query = modelSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let choices = composerModelChoices(for: bot).filter { choice in
            query.isEmpty
                || choice.menuLabel(workspaceModel: workspaceModel).lowercased().contains(query)
                || choice.id.lowercased().contains(query)
        }
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textMuted)
                TextField("Search models", text: $modelSearch)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($modelSearchFocused)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if choices.isEmpty {
                        Text("No matching models")
                            .font(.system(size: 12.5))
                            .foregroundStyle(Theme.textMuted)
                            .padding(10)
                    }
                    ForEach(choices) { choice in
                        Button {
                            store.setBotModel(bot.id, choice: choice)
                            showModelPicker = false
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .semibold))
                                    .opacity(choice.id == current.id ? 1 : 0)
                                Text(choice.menuLabel(workspaceModel: workspaceModel))
                                    .font(.system(size: 12.5))
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxHeight: 320)
            Divider()
            Button {
                showModelPicker = false
                store.openModelSettings()
            } label: {
                Text("Connect models…")
                    .font(.system(size: 12.5))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 300)
        .onAppear { modelSearchFocused = true }
    }

    private func composerTokenStats(_ bot: Bot) -> some View {
        let billed = store.chatTokenStats(botId: bot.id)
        var liveDraft = draft
        if dictation.isListening, !dictation.transcript.isEmpty {
            liveDraft = liveDraft.isEmpty
                ? dictation.transcript
                : liveDraft + " " + dictation.transcript
        }
        let prompt = TokenAccounting.displayedPrompt(
            draft: liveDraft,
            lastBilledPrompt: billed.lastPromptTokens
        )
        let compact = store.panel != nil
        return HStack(spacing: compact ? 8 : 12) {
            composerTokenStat(label: compact ? "P" : "Prompt", value: prompt)
            composerTokenStat(label: compact ? "S" : "Sent", value: billed.sentTokens)
            composerTokenStat(label: compact ? "R" : "Recv", value: billed.receivedTokens)
        }
        .help(
            "Prompt is this box (~4 characters per token) while you type, then the last billed prompt after a reply. Sent and Recv are billed tokens for this chat."
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Prompt \(TokenAccounting.grouped(prompt)) tokens, \(TokenAccounting.grouped(billed.sentTokens)) sent, \(TokenAccounting.grouped(billed.receivedTokens)) received"
        )
    }

    private func composerTokenStat(label: String, value: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.textMuted)
            Text(TokenAccounting.grouped(value))
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .lineLimit(1)
        .layoutPriority(0)
    }

    private func groupInputBar(_ group: GroupRoom) -> some View {
        HStack(spacing: 14) {
            PromptComposer(
                text: $draft,
                placeholder: "Message \(group.name)",
                onSend: { sendGroup(group) }
            )
            .frame(maxWidth: .infinity, minHeight: 22, maxHeight: 110, alignment: .leading)

            Button {
                sendGroup(group)
            } label: {
                Text("↑")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.textCream)
                    .frame(width: 36, height: 36)
                    .background(Theme.bgCream)
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 9)
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .background(Theme.bgInputBar)
        .clipShape(Capsule())
        .overlay {
            Capsule().stroke(Theme.borderSearch, lineWidth: 1)
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
        .padding(.bottom, 24)
    }

    private func send() {
        guard let bot else { return }
        // Whisper's text only exists after recording ends, so finish into the draft instead of sending.
        if dictation.isRecordingWhisper {
            _ = dictation.stop()
            return
        }
        if dictation.isTranscribing { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = pendingFiles
        if text.isEmpty && files.isEmpty && !dictation.isListening { return }
        let local = LocalProviders.isLocal(bot.modelProvider ?? store.modelProvider ?? "")
        if !pasteOverride, PasteGuard.warning(for: text, localModel: local) != nil {
            return
        }
        // Optional review of anything personal before it leaves.
        if !privacyReviewed, store.appConfig.privacyFilter.reviewBeforeSend,
           let preview = store.privacyPreview(forBot: bot.id, text: text) {
            privacyReview = preview
            return
        }
        privacyReviewed = false
        draft = ""
        pendingFiles = []
        pasteOverride = false
        stickChatToBottom = true
        if dictation.isListening {
            let spoken = dictation.stop()
            store.send(
                botId: bot.id,
                text: spoken.isEmpty ? text : (text.isEmpty ? spoken : text + " " + spoken),
                attaching: files
            )
            return
        }
        store.send(botId: bot.id, text: text, attaching: files)
    }

    private var callPhaseLabel: String {
        switch call.phase {
        case .listening: "listening"
        case .thinking: "thinking"
        case .speaking: "speaking"
        case .waitingForApproval: "needs your approval"
        }
    }

    @discardableResult
    private func completeSlashSuggestion() -> Bool {
        guard let first = slashSuggestions.first else { return false }
        draft = "/\(first.id) "
        return true
    }

    private func sendGroup(_ group: GroupRoom) {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        draft = ""
        stickChatToBottom = true
        store.sendGroupMessage(groupId: group.id, text: text)
    }
}

enum ChatScrollBehavior {
    static let bottomID = "chat-bottom"
    static let stickSlack: CGFloat = 48
    static let unstickSlack: CGFloat = 120

    /// Default `withAnimation` is a spring. That overshoot is the bouncing scroller knob.
    static func animatesFollow(runActive: Bool) -> Bool { !runActive }

    static func distanceFromBottom(_ geo: ScrollGeometry) -> CGFloat {
        geo.contentSize.height - (geo.contentOffset.y + geo.containerSize.height)
    }

    static func shouldStick(distanceFromBottom: CGFloat, currentlyStuck: Bool) -> Bool {
        if currentlyStuck {
            return distanceFromBottom <= unstickSlack
        }
        return distanceFromBottom <= stickSlack
    }
}

private struct MonitorIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24
        let sy = rect.height / 24
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy)
        }
        var path = Path()
        path.addRoundedRect(
            in: CGRect(x: rect.minX + 2 * sx, y: rect.minY + 4 * sy, width: 20 * sx, height: 13 * sy),
            cornerSize: CGSize(width: 2 * sx, height: 2 * sy)
        )
        path.move(to: p(9, 17))
        path.addLine(to: p(9, 20))
        path.addLine(to: p(15, 20))
        path.addLine(to: p(15, 17))
        path.move(to: p(7, 20))
        path.addLine(to: p(17, 20))
        return path
    }
}


/// Shown while this bot has handed work to others and is idle until they report back, so the wait
/// reads as a wait and not a hang.
struct PeerWaitBanner: View {
    let waits: [PeerWait]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            VStack(alignment: .leading, spacing: 4) {
                ForEach(waits) { wait in
                    HStack(spacing: 6) {
                        Image(systemName: wait.needsUser ? "hand.raised" : "hourglass")
                        Text("Waiting on \(wait.name) · \(wait.label) · \(Self.elapsed(since: wait.since, now: context.date))")
                    }
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(Theme.textSecondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Theme.bgBubble)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityElement(children: .combine)
    }

    static func elapsed(since: Date, now: Date) -> String {
        let minutes = max(0, Int(now.timeIntervalSince(since) / 60))
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(minutes % 60) min"
    }
}

private struct PrivacyReviewItem: Identifiable {
    let preview: RedactionPreview
    var id: String { preview.original }
}

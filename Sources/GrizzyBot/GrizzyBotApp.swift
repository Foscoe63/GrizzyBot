import AppKit
import GrizzyBotCore
import GrizzyBotMLX
import CoreSpotlight
import SwiftUI
import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var isHeadlessRoutineTick: Bool {
        ProcessInfo.processInfo.arguments.contains(LaunchArguments.tickRoutines)
    }

    private var tickObserver: NSObjectProtocol?
    var onRoutineTick: (() -> Void)?

    func applicationWillFinishLaunching(_ notification: Notification) {
        if UITestLaunch.isTestHost {
            NSApp.setActivationPolicy(.regular)
            return
        }
        if Self.isHeadlessRoutineTick {
            NSApp.setActivationPolicy(.prohibited)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MainWindowController.showMainWindow()
        }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if UITestLaunch.isTestHost { return }
        CrashReporting.prepare()
        McpElicitationPrompt.install()
        // Makes the Local MLX provider runnable; a no-op on Intel.
        GrizzyBotMLXBootstrap.install()
        registerRoutineTickListener()
        if Self.isHeadlessRoutineTick {
            for window in NSApp.windows {
                window.orderOut(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Pooled MCP sessions hold stdio child processes. They used to die with the call that
        // opened them; now they are reused, so quitting has to reap them or they outlive the app.
        let finished = DispatchSemaphore(value: 0)
        Task.detached {
            await McpSessionPool.shared.shutdown()
            finished.signal()
        }
        // Capped: a wedged server must not stop the app from quitting.
        _ = finished.wait(timeout: .now() + 2)
    }

    private func registerRoutineTickListener() {
        tickObserver = DistributedNotificationCenter.default().addObserver(
            forName: RoutineTickIPC.notification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.onRoutineTick?()
            }
        }
    }
}

@main
struct GrizzyBotApp: App {
    /// Held for the life of the app: the notification center keeps only a weak reference to its delegate.
    @MainActor static var notificationResponder: NotificationResponder?
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var themeManager = ThemeManager()
    @State private var store: AppStore = {
        if UITestLaunch.isTestHost {
            let dir = FileManager.default.temporaryDirectory
                .appendingPathComponent("GrizzyBot-TestHost", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return AppStore(dataDirectory: dir, delayScale: 0.01)
        }
        let store = AppStore(dataDirectory: UITestLaunch.dataDirectory())
        store.installComputerRuntime(primary: AppComputerRuntime.shared)
        AppComputerRuntime.shared.onDemoEvent = { [weak store] botId, event in
            Task { @MainActor in store?.recordDemoEvent(botId: botId, event) }
        }
        store.openExternalURL = { url in
            // Always hop async so Connect never opens a browser inside a SwiftUI update.
            DispatchQueue.main.async {
                _ = NSWorkspace.shared.open(url)
            }
        }
        if AppDelegate.isHeadlessRoutineTick {
            store.headlessRoutineTick = true
        }
        MacBridge.store = store
        return store
    }()

    var body: some Scene {
        WindowGroup {
            ThemePaletteProvider {
                windowRoot
            }
            .environment(store)
            .environment(themeManager)
            .onAppear {
                guard !UITestLaunch.isTestHost else { return }
                themeManager.load(from: store.appConfig)
                appDelegate.onRoutineTick = { store.tickDueRoutines() }
                MacBridge.indexBots(store.bots)
                if !store.headlessRoutineTick { store.startMcpReprobeLoop() }
                Task { await UpdateChecker.run(silent: true) }
            }
            .onOpenURL { url in
                if url.isFileURL {
                    TeamFileOpener.open(url, store: store)
                } else {
                    handleDeepLink(url)
                }
            }
            .sheet(isPresented: Binding(
                get: { store.pendingTeamPackage != nil },
                set: { if !$0 { store.dismissPendingTeam() } }
            )) {
                if let package = store.pendingTeamPackage {
                    ThemePaletteProvider { TeamReviewSheet(package: package) }
                        .environment(store)
                        .environment(themeManager)
                }
            }
            .onContinueUserActivity(CSSearchableItemActionType) { activity in
                if let id = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String {
                    MacBridge.openBot(id: id)
                }
            }
            .onChange(of: store.appConfig.activeThemePresetId) { _, _ in
                themeManager.load(from: store.appConfig)
            }
            .onChange(of: store.appConfig.themeAppearanceMode) { _, _ in
                themeManager.load(from: store.appConfig)
            }
        }
        .defaultSize(width: windowWidth, height: windowHeight)
        .commands { appCommands }

        MenuBarExtra("GrizzyBot", systemImage: "hexagon.fill", isInserted: menuBarInserted) {
            ThemePaletteProvider {
                MenuBarView()
            }
            .environment(store)
            .environment(themeManager)
        }
        .menuBarExtraStyle(.menu)
    }

    private var windowWidth: CGFloat {
        if UITestLaunch.isTestHost || AppDelegate.isHeadlessRoutineTick { return 1 }
        return 1280
    }
    private var windowHeight: CGFloat {
        if UITestLaunch.isTestHost || AppDelegate.isHeadlessRoutineTick { return 1 }
        return 832
    }

    @ViewBuilder
    private var windowRoot: some View {
        if UITestLaunch.isTestHost {
            // Flexible, not a rigid 1x1. Pinning the content to a single point
            // while the window wants ~1080x720 leaves NSHostingView
            // renegotiating constraints until AppKit throws
            // NSGenericException — which aborts the host app before a single
            // test runs. It only surfaces where the display configuration
            // differs from a developer's Mac, so CI saw it and no one else
            // did. Nothing is displayed here either way; the tests host their
            // own views.
            Color.clear
        } else if AppDelegate.isHeadlessRoutineTick {
            Color.clear
                .frame(width: 1, height: 1)
                .onAppear { runHeadlessTick() }
        } else {
            RootView()
                .frame(minWidth: 1080, minHeight: 720)
                .grizzyWindowChrome()
                .onAppear { configureMainWindow() }
        }
    }

    @CommandsBuilder
    private var appCommands: some Commands {
        CommandGroup(after: .windowArrangement) {
            Button("Canvas") {
                store.toggleCanvasPanel()
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])
            Button("Artifacts") {
                store.toggleArtifactPanel()
            }
            .keyboardShortcut("a", modifiers: [.command, .shift])
        }
        CommandGroup(after: .pasteboard) {
            Button("Find in Chats") {
                store.openChatSearch()
            }
            .keyboardShortcut("f", modifiers: .command)
            Button("Quote Selection in Reply") {
                quoteSelection()
            }
            .keyboardShortcut("l", modifiers: .command)
            Button("Undo Send") {
                if let botId = store.activeBotId {
                    _ = store.undoSend(botId: botId)
                }
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
        }
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") {
                Task { await UpdateChecker.run(silent: false) }
            }
        }
        CommandGroup(after: .appSettings) {
            Button("Diagnostics") {
                store.openAppSettings(section: .diagnostics)
            }
        }
    }

    /// A `grizzybot://` link. Anything that does work is read back to the person first, because a web
    /// page can open these too.
    @MainActor
    private func handleDeepLink(_ url: URL) {
        guard let link = DeepLink.parse(url) else { return }
        if link.needsConfirmation {
            NSApplication.shared.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Something asked GrizzyBot to do this"
            alert.informativeText = link.summary + "\n\nOnly continue if you started it."
            alert.addButton(withTitle: "Do it")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        if let problem = store.perform(link) {
            let alert = NSAlert()
            alert.messageText = problem
            alert.runModal()
        }
    }

    /// Copies whatever is selected in the window, quotes it into the reply box, and puts the
    /// clipboard back the way it was.
    @MainActor
    private func quoteSelection() {
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.string(forType: .string)
        let before = pasteboard.changeCount
        NSApp.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
        guard pasteboard.changeCount != before, let selection = pasteboard.string(forType: .string) else { return }
        store.pendingQuote = selection
        pasteboard.clearContents()
        if let saved { pasteboard.setString(saved, forType: .string) }
    }

    @MainActor
    private func configureMainWindow() {
        UITestLaunch.apply(store)
        store.liveMeetings = LiveMeetingController(store: store)
        CrashReporting.install(dsn: store.appConfig.sentryDSN)
        FinishNotifier.requestAccess()
        let responder = NotificationResponder(store: store)
        UNUserNotificationCenter.current().delegate = responder
        Self.notificationResponder = responder
        store.onApprovalNeeded = { bot, tool, detail in
            FinishNotifier.notifyApproval(botId: bot.id, bot: bot.name, tool: tool, detail: detail)
        }
        store.onRunFinished = { bot, text in
            if bot.speakReplies {
                ReplySpeaker.speak(
                    text,
                    voiceName: store.appConfig.ttsVoice,
                    apiKey: store.appConfig.ttsKey
                )
            }
            if bot.notifyOnFinish && bot.notifications {
                FinishNotifier.notify(bot: bot.name, text: text)
            }
        }
        store.startRoutineScheduler()
        if store.appConfig.launchAtLogin {
            _ = LoginItemController.setEnabled(true)
        }
        if store.appConfig.backgroundRoutines {
            _ = RoutineAgentController.setEnabled(true)
        }
        if store.appConfig.menuBarOnly {
            MainWindowController.applyMenuBarOnly(true)
        }
        KeepAwakeController.set(store.appConfig.keepAwake)
    }

    @MainActor
    private func runHeadlessTick() {
        CrashReporting.install(dsn: store.appConfig.sentryDSN)
        if otherGrizzyBotRunning() {
            DistributedNotificationCenter.default().post(name: RoutineTickIPC.notification, object: nil)
            NSApp.terminate(nil)
            return
        }
        Task { @MainActor in
            store.tickDueRoutines()
            await store.waitForActiveRuns(timeout: 900)
            NSApp.terminate(nil)
        }
    }

    private func otherGrizzyBotRunning() -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: RoutineTickIPC.bundleId)
            .contains { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
    }

    private var menuBarInserted: Binding<Bool> {
        Binding(
            get: {
                if UITestLaunch.isTestHost || AppDelegate.isHeadlessRoutineTick { return false }
                return store.appConfig.showMenuBar
            },
            set: { value in
                var config = store.appConfig
                config.showMenuBar = value
                store.saveAppConfig(config)
            }
        )
    }
}

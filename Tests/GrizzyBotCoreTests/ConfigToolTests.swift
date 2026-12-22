import Foundation
@testable import GrizzyBotCore
import Testing

@Suite("Config assistant")
struct ConfigAssistantTests {
    @Test("only listed settings with valid values can change")
    func validation() throws {
        let base = AppConfig()
        let next = try ConfigAssistant.applying(key: "memoryRelevanceMode", value: "off", to: base)
        #expect(next.memoryRelevanceMode == .off)
        #expect(throws: ConfigAssistant.Failure.self) { try ConfigAssistant.applying(key: "memoryRelevanceMode", value: "nope", to: base) }
        #expect(throws: ConfigAssistant.Failure.self) { try ConfigAssistant.applying(key: "braveSearchKey", value: "x", to: base) }
        #expect(throws: ConfigAssistant.Failure.self) { try ConfigAssistant.applying(key: "agentStallTimeoutMs", value: "-5", to: base) }
        #expect(try ConfigAssistant.applying(key: "privacyOnDeviceDetection", value: "on", to: base).privacyFilter.useOnDeviceNER)
        #expect(ConfigAssistant.settings.allSatisfy { !ConfigHistory.isSecretKey($0.key) })
    }
}

@Suite("config_manage tool")
@MainActor
struct ConfigToolTests {
    private func tempStore() -> AppStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GrizzyBotTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return AppStore(dataDirectory: dir, delayScale: 0.01)
    }

    @Test("a change waits for a person even on an auto-approve bot, then lands in the history and can be undone")
    func approvalAndHistory() async throws {
        let store = tempStore()
        #expect(store.signUp(name: "A", email: "cfg@b.com", password: "password1") == nil)
        let bot = store.createBot(name: "Agent", title: "helper")
        if let idx = store.bots.firstIndex(where: { $0.id == bot.id }) { store.bots[idx].autoApprove = true }
        store.chatCompleter = QueueChatClient([
            ChatCompletionResponse(toolCalls: [LLMToolCall(id: "1", name: "config_manage", arguments: "{\"action\":\"set\",\"key\":\"queueMode\",\"value\":\"collect\"}")]),
            ChatCompletionResponse(text: "done"),
        ])
        let before = store.appConfig.queueMode
        store.send(botId: bot.id, text: "make messages collect")
        #expect(await store.waitForPendingTool(botId: bot.id))
        #expect(store.threads[bot.id]?.pendingTool?.tool == "config.change")
        #expect(store.appConfig.queueMode == before, "nothing changes before approval")
        // Direct save stands in for the approved run; the history is what matters here.
        var changed = store.appConfig
        changed.queueMode = .collect
        store.saveAppConfig(changed)
        let entry = try #require(store.configHistory().last)
        #expect(entry.summary.contains("queueMode"))
        #expect(store.revertConfigChange(id: entry.id))
        #expect(store.appConfig.queueMode == before)
    }
}

@Suite("config_manage switches")
@MainActor
struct ConfigSwitchTests {
    @Test("disabling tools waits for a person, then only switches off what was named")
    func disable() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GrizzyBotTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = AppStore(dataDirectory: dir, delayScale: 0.01)
        #expect(store.signUp(name: "A", email: "sw@b.com", password: "password1") == nil)
        let bot = store.createBot(name: "Agent", title: "helper")
        store.setBotTool(bot.id, toolId: "config_manage", enabled: true)
        let args = #"{"action":"disable","tools":"web_search, write_file"}"#
        func current() throws -> Bot { try #require(store.bots.first { $0.id == bot.id }) }

        let asked = store.configManage(bot: try current(), argumentsJSON: args, approved: false, taint: nil)
        #expect(asked.pause != nil)
        #expect(try current().enabledTools.contains("web_search"))

        _ = store.configManage(bot: try current(), argumentsJSON: args, approved: true, taint: nil)
        #expect(try !current().enabledTools.contains("web_search"))
        #expect(try !current().enabledTools.contains("write_file"))
        #expect(try current().enabledTools.contains("config_manage"))

        let refused = store.configManage(bot: try current(), argumentsJSON: #"{"action":"disable","tools":"config_manage"}"#, approved: true, taint: nil)
        #expect(refused.output.hasPrefix("Nothing changed"))
    }
}

@Suite("Local vision capability")
struct VisionCapabilityTests {
    @Test("the server's model type wins over the model name")
    func lmStudio() {
        let data = Data(#"{"data":[{"id":"probe-test-35b","type":"vlm"},{"id":"probe-test-llm","type":"llm"}]}"#.utf8)
        #expect(VisionCapability.parseLMStudio(data, model: "probe-test-35b") == true)
        #expect(VisionCapability.parseLMStudio(data, model: "probe-test-llm") == false)
        #expect(VisionCapability.parseLMStudio(data, model: "missing") == nil)
        #expect(!LLMRouting.supportsVisionImages(provider: "lmstudio", model: "probe-test-35b"))
        VisionCapability.record(provider: "lmstudio", model: "probe-test-35b", vision: true)
        #expect(LLMRouting.supportsVisionImages(provider: "lmstudio", model: "probe-test-35b"))
    }
}

@Suite("Config history labels")
struct ConfigHistoryLabelTests {
    @Test("a nested toggle reads as words with before and after")
    func nested() {
        var old = AppConfig(); var new = old
        new.privacyFilter.reviewBeforeSend = true
        let change = ConfigHistory.diff(old: old, new: new)
        #expect(change?.readable == "Review before send: off → on")
        old.queueMode = .steer; new = old; new.queueMode = .collect
        #expect(ConfigHistory.diff(old: old, new: new)?.readable.hasSuffix("steer → collect") == true)
    }
}

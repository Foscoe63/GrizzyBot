import Foundation
import Testing
import GrizzyBotCore

@Suite("Bot mesh")
struct BotMeshTests {
    private func bot(_ name: String) -> Bot {
        Bot(id: name.lowercased().replacingOccurrences(of: " ", with: "-"), name: name, color: "#3B82F6", threadId: Ids.new())
    }

    private var members: [Bot] { [bot("Ada"), bot("Research Bot"), bot("Grace")] }

    @Test("@name picks that member, in order of mention")
    func mentionOrder() {
        let ids = GroupMentions.parse("@Grace then @ada please", members: members).botIds
        #expect(ids == ["grace", "ada"])
    }

    @Test("names with spaces match collapsed, hyphenated and first-word handles")
    func spacedNames() {
        for text in ["@ResearchBot hi", "@research-bot hi", "@research hi"] {
            #expect(GroupMentions.parse(text, members: members).botIds == ["research-bot"], "\(text)")
        }
    }

    @Test("trailing punctuation is ignored and emails are not mentions")
    func punctuationAndEmail() {
        #expect(GroupMentions.parse("thanks @ada, and mail me@grace.com", members: members).botIds == ["ada"])
        #expect(GroupMentions.parse("(@grace)", members: members).botIds == ["grace"])
    }

    @Test("@everyone and @all select the whole room")
    func everyone() {
        #expect(GroupMentions.responders(for: "@all thoughts?", members: members)?.count == 3)
        #expect(GroupMentions.responders(for: "@everyone", members: members)?.count == 3)
    }

    @Test("no mention returns nil so the room default applies; unknown handles are ignored")
    func noMention() {
        #expect(GroupMentions.responders(for: "hello room", members: members) == nil)
        #expect(GroupMentions.responders(for: "@nobody hi", members: members) == nil)
    }

    @Test("[PASS] counts only when it is the whole reply")
    func passMarker() {
        for text in ["[PASS]", "**Ada:** [PASS]", " [pass] ", "[PASS].", "\n[Pass]\n"] {
            #expect(GroupMentions.isPass(text), "\(text)")
        }
        for text in ["", "PASS", "I will [PASS] on this", "[PASS] but @ada knows", "**Ada:** I will [PASS]", "Sure, here you go"] {
            #expect(!GroupMentions.isPass(text), "\(text)")
        }
    }

    @Test("stop_bot is offered with the delegation read-outs and has no switch of its own")
    func stopBotAvailability() {
        var lead = bot("Lead")
        lead.enabledTools = []
        #expect(!lead.isToolEnabled("stop_bot"))
        lead.setTool("message_bot", enabled: true)
        #expect(lead.isToolEnabled("stop_bot"))
        let tools = AgentToolCatalog.chatTools(enabledIds: ["message_bot"], mcpServers: [], includeDelegation: true)
        #expect(tools.contains { $0.function.name == "stop_bot" })
    }

    @Test("old workspaces decode: new Bot and message fields default to nil")
    func backwardCompatible() throws {
        let bot = try JSONDecoder().decode(
            Bot.self,
            from: Data(##"{"id":"a","name":"A","color":"#fff","threadId":"t"}"##.utf8)
        )
        #expect(bot.avatarCritter == nil && bot.avatarImageRev == nil)
        let ws = try JSONDecoder().decode(UserWorkspace.self, from: Data("{}".utf8))
        #expect(ws.botChat.isEmpty)
    }

    @Test("a bot keeps its chosen critter, else gets a stable one from its id")
    func critterChoice() {
        #expect(BotCritter.resolve(7, botId: "a") == 7)
        let picked = BotCritter.resolve(nil, botId: "a")
        #expect(BotCritter.all.contains(picked))
        #expect(BotCritter.resolve(99, botId: "a") == picked)
        #expect(Set((0..<200).map { BotCritter.resolve(nil, botId: "bot-\($0)") }) == Set(BotCritter.all))
    }
}

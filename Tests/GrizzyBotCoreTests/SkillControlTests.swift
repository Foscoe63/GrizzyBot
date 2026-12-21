import Testing
@testable import GrizzyBotCore

@Suite("SkillControl")
struct SkillControlTests {
    @Test("manual-only skills are hidden from the model")
    func manualOnlyHidden() {
        let skill = AgentSkill(id: "test/manual", name: "Manual", description: "d", body: "",
                               source: .user, allowedTools: [], keywords: [], manualOnly: true)
        #expect(!skill.isEnabledForModel)
    }

    @Test("ordinary skills are visible to the model")
    func ordinaryVisible() {
        let skill = AgentSkill(id: "test/plain", name: "Plain", description: "d", body: "",
                               source: .user, allowedTools: [], keywords: [])
        #expect(skill.isEnabledForModel)
    }
}

import Foundation
import Testing
@testable import GrizzyBotCore

@Suite("Measured model routing")
struct MeasuredRoutingTests {
    let light = ModelChoice(provider: "p", modelId: "small")

    private func records(failed: [Bool], model: String = "small", bot: String = "b") -> [UsageRecord] {
        failed.enumerated().map { i, f in
            UsageRecord(id: "\(i)", botId: bot, provider: "p", model: model, inputTokens: 1, outputTokens: 1,
                        createdAt: Date(timeIntervalSince1970: Double(i)), failed: f)
        }
    }

    @Test("a failing light model is overridden to full")
    func overrides() {
        let v = ModelRouter.chooseMeasured(verdict: .light(reason: "x"), light: light, botId: "b",
                                           usage: records(failed: [true, true, false, false, false]))
        #expect(!v.isLight)
    }

    @Test("a healthy light model stays light")
    func healthy() {
        let v = ModelRouter.chooseMeasured(verdict: .light(reason: "x"), light: light, botId: "b",
                                           usage: records(failed: [true, false, false, false, false, false]))
        #expect(v.isLight)
    }

    @Test("too few runs, other bots, other models and unrecorded outcomes are ignored")
    func ignored() {
        #expect(ModelRouter.chooseMeasured(verdict: .light(reason: "x"), light: light, botId: "b",
                                           usage: records(failed: [true, true, true, true])).isLight)
        #expect(ModelRouter.chooseMeasured(verdict: .light(reason: "x"), light: light, botId: "b",
                                           usage: records(failed: Array(repeating: true, count: 8), bot: "other")).isLight)
        #expect(ModelRouter.chooseMeasured(verdict: .light(reason: "x"), light: light, botId: "b",
                                           usage: records(failed: Array(repeating: true, count: 8), model: "big")).isLight)
    }

    @Test("a full verdict is never changed")
    func fullUntouched() {
        let v = ModelRouter.chooseMeasured(verdict: .full(reason: "x"), light: light, botId: "b", usage: [])
        #expect(!v.isLight)
    }

    @Test("old usage records decode without an outcome")
    func decodes() throws {
        let json = #"{"id":"1","provider":"p","model":"m","inputTokens":1,"outputTokens":1,"createdAt":0}"#
        let r = try JSONDecoder().decode(UsageRecord.self, from: Data(json.utf8))
        #expect(r.failed == nil)
    }
}

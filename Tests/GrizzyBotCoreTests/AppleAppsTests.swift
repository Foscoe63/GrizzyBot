import Foundation
import Testing

@testable import GrizzyBotCore

@Suite struct AppleAppsTests {
    @Test func everyToolIsInTheCatalogAndStartsOff() {
        for id in AppleApps.toolIds {
            #expect(AgentToolCatalog.builtinIds.contains(id))
            #expect(!AgentToolCatalog.allIds.contains(id))
        }
    }

    @Test func onlyChangesNeedApproval() {
        #expect(AppleApps.isWrite(tool: "apple_reminders", action: "add"))
        #expect(AppleApps.isWrite(tool: "apple_reminders", action: "complete"))
        #expect(!AppleApps.isWrite(tool: "apple_reminders", action: "list"))
        #expect(AppleApps.isWrite(tool: "apple_calendar", action: "add"))
        #expect(!AppleApps.isWrite(tool: "apple_calendar", action: "list"))
        #expect(AppleApps.isWrite(tool: "apple_notes", action: "create"))
        #expect(!AppleApps.isWrite(tool: "apple_notes", action: "read"))
        #expect(AppleApps.isWrite(tool: "apple_music", action: "pause"))
        #expect(!AppleApps.isWrite(tool: "apple_music", action: "status"))
        #expect(!AppleApps.isWrite(tool: "apple_mail", action: "unread"))
        #expect(AppleApps.approvalKey(tool: "apple_notes", action: "create") == "apple.notes.create")
    }

    @Test func notesAndMailAreFencedAsOutsideContent() {
        #expect(UntrustedContent.isExternal(tool: "apple_mail"))
        #expect(UntrustedContent.isExternal(tool: "apple_notes"))
        #expect(!UntrustedContent.isExternal(tool: "apple_music"))
    }

    @Test func datesParseInTheFormsAModelWrites() {
        #expect(AppleApps.parseDate("2026-12-01T14:30") != nil)
        #expect(AppleApps.parseDate("2026-12-01 14:30") != nil)
        #expect(AppleApps.parseDate("2026-12-01") != nil)
        #expect(AppleApps.parseDate("2026-12-01T14:30:00Z") != nil)
        #expect(AppleApps.parseDate("next tuesday") == nil)
    }

    @Test func noteBodiesAreEscapedBeforeTheyReachNotes() {
        #expect(AppleApps.htmlBody("a < b & c\nd") == "a &lt; b &amp; c<br>d")
    }

    @Test func unknownActionsFailWithoutTouchingTheApp() async {
        await #expect(throws: AppleAppsError.self) {
            _ = try await AppleApps.run(tool: "apple_music", args: ["action": "format-disk"])
        }
    }
}

@Suite struct SpendCapTests {
    private func record(_ provider: String, _ input: Int, _ output: Int, at date: Date = .now) -> UsageRecord {
        UsageRecord(id: Ids.new(), provider: provider, model: "m", inputTokens: input, outputTokens: output, createdAt: date)
    }

    @Test func hostedUsageCostsMoneyAndLocalUsageDoesNot() {
        let settings = SpendCapSettings(monthlyLimitUSD: 10, inputUSDPerMillion: 3, outputUSDPerMillion: 15)
        #expect(SpendCap.cost(of: record("anthropic", 1_000_000, 1_000_000), settings: settings) == 18)
        #expect(SpendCap.cost(of: record("ollama", 5_000_000, 5_000_000), settings: settings) == 0)
    }

    @Test func limitOfZeroIsOff() {
        #expect(SpendCap.status([record("anthropic", 9_000_000, 9_000_000)], settings: .default) == .off)
        #expect(SpendCap.blocks(provider: "anthropic", usage: [], settings: .default) == nil)
    }

    @Test func reachingTheLimitBlocksHostedButNotLocal() {
        let settings = SpendCapSettings(monthlyLimitUSD: 10, inputUSDPerMillion: 3, outputUSDPerMillion: 15)
        let usage = [record("anthropic", 1_000_000, 1_000_000)]
        #expect(SpendCap.blocks(provider: "anthropic", usage: usage, settings: settings) != nil)
        #expect(SpendCap.blocks(provider: "ollama", usage: usage, settings: settings) == nil)
    }

    @Test func lastMonthDoesNotCount() {
        let settings = SpendCapSettings(monthlyLimitUSD: 10, inputUSDPerMillion: 3, outputUSDPerMillion: 15)
        let old = Calendar.current.date(byAdding: .month, value: -2, to: .now)!
        #expect(SpendCap.monthToDate([record("anthropic", 9_000_000, 9_000_000, at: old)], settings: settings) == 0)
    }

    @Test func nearingStartsAtEightyPercent() {
        let settings = SpendCapSettings(monthlyLimitUSD: 20, inputUSDPerMillion: 3, outputUSDPerMillion: 15)
        let usage = [record("anthropic", 1_000_000, 1_000_000)] // $18 of $20
        if case .nearing = SpendCap.status(usage, settings: settings) {} else { Issue.record("expected nearing") }
    }

    @Test func oldConfigWithoutTheFieldStillDecodes() throws {
        let config = try JSONDecoder().decode(AppConfig.self, from: Data("{}".utf8))
        #expect(!config.spendCap.isOn)
    }
}

@Suite @MainActor struct NeedsYouTests {
    @Test func aStoreWithNothingWaitingListsNothing() {
        let store = AppStore()
        #expect(store.needsYou().isEmpty)
    }
}

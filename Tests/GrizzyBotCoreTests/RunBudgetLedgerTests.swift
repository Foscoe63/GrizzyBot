import Foundation
import Testing
@testable import GrizzyBotCore

@Suite("RunBudgetLedger")
struct RunBudgetLedgerTests {
    @Test("reserve refuses past the limit")
    func reserveRefusesPastLimit() async {
        let ledger = RunBudgetLedger()
        await ledger.setLimit(runId: "r", limitUSD: 10)
        #expect(await ledger.reserve(runId: "r", estimateUSD: 10) == true)
        #expect(await ledger.reserve(runId: "r", estimateUSD: 1) == false)
    }

    @Test("settle reports ok then reached")
    func settleStatus() async {
        let ledger = RunBudgetLedger()
        await ledger.setLimit(runId: "r", limitUSD: 10)
        await ledger.settle(runId: "r", actualUSD: 3, tokensIn: 1000, tokensOut: 500)
        guard case .ok(let spent, let limit) = await ledger.status(runId: "r") else {
            Issue.record("expected ok"); return
        }
        #expect(spent == 3)
        #expect(limit == 10)
        await ledger.settle(runId: "r", actualUSD: 7, tokensIn: 0, tokensOut: 0)
        guard case .reached = await ledger.status(runId: "r") else {
            Issue.record("expected reached"); return
        }
        #expect(await ledger.blocks(runId: "r", estimateUSD: 1) != nil)
    }

    @Test("descendants settling under one run id aggregate")
    func aggregates() async {
        let ledger = RunBudgetLedger()
        await ledger.setLimit(runId: "p", limitUSD: 100)
        await ledger.settle(runId: "p", actualUSD: 2, tokensIn: 500, tokensOut: 200)
        await ledger.settle(runId: "p", actualUSD: 3, tokensIn: 300, tokensOut: 100)
        guard case .ok(let spent, _) = await ledger.status(runId: "p") else {
            Issue.record("expected ok"); return
        }
        #expect(spent == 5)
        await ledger.release(runId: "p")
        #expect(await ledger.blocks(runId: "p", estimateUSD: 1) == nil)
    }

    @Test("a linked helper spends from the lead's budget")
    func linkedHelperSharesBudget() async {
        let ledger = RunBudgetLedger()
        await ledger.setLimit(runId: "lead", limitUSD: 10)
        await ledger.settle(runId: "helper", actualUSD: 4, tokensIn: 0, tokensOut: 0)
        await ledger.link(child: "helper", parent: "lead")
        await ledger.settle(runId: "helper", actualUSD: 3, tokensIn: 0, tokensOut: 0)
        guard case .ok(let spent, let limit) = await ledger.status(runId: "lead") else {
            Issue.record("expected ok"); return
        }
        #expect(spent == 7)
        #expect(limit == 10)
        #expect(await ledger.blocks(runId: "lead", estimateUSD: 3) != nil)
        #expect(await ledger.blocks(runId: "helper", estimateUSD: 3) != nil)
    }
}

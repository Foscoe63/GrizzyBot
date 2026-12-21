import Foundation

/// A monthly spend limit for hosted models.
///
/// GrizzyBot has no price list to go stale: the person enters what their provider charges per
/// million tokens, and the limit is checked against that. Models on this Mac cost nothing and
/// never count. A limit of 0 means no limit.
public struct SpendCapSettings: Codable, Sendable, Equatable {
    /// Dollars per calendar month across every bot. 0 turns the limit off.
    public var monthlyLimitUSD: Double
    /// What hosted models charge per million input tokens.
    public var inputUSDPerMillion: Double
    /// What hosted models charge per million output tokens.
    public var outputUSDPerMillion: Double

    public static let `default` = SpendCapSettings(monthlyLimitUSD: 0, inputUSDPerMillion: 3, outputUSDPerMillion: 15)

    public init(monthlyLimitUSD: Double = 0, inputUSDPerMillion: Double = 3, outputUSDPerMillion: Double = 15) {
        self.monthlyLimitUSD = max(0, monthlyLimitUSD)
        self.inputUSDPerMillion = max(0, inputUSDPerMillion)
        self.outputUSDPerMillion = max(0, outputUSDPerMillion)
    }

    enum CodingKeys: String, CodingKey { case monthlyLimitUSD, inputUSDPerMillion, outputUSDPerMillion }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            monthlyLimitUSD: try c.decodeIfPresent(Double.self, forKey: .monthlyLimitUSD) ?? 0,
            inputUSDPerMillion: try c.decodeIfPresent(Double.self, forKey: .inputUSDPerMillion) ?? 3,
            outputUSDPerMillion: try c.decodeIfPresent(Double.self, forKey: .outputUSDPerMillion) ?? 15
        )
    }

    public var isOn: Bool { monthlyLimitUSD > 0 }
}

public enum SpendCap {
    public enum Status: Equatable, Sendable {
        case off
        case ok(spent: Double, limit: Double)
        /// 80% or more of the limit is used.
        case nearing(spent: Double, limit: Double)
        case reached(spent: Double, limit: Double)
    }

    /// Providers that run on this Mac or on the person's own network, so they cost nothing per token.
    public static func isFree(_ provider: String) -> Bool {
        LocalProviders.isLocal(provider) || provider == "localmlx" || provider == "apple-foundation"
    }

    public static func cost(of record: UsageRecord, settings: SpendCapSettings) -> Double {
        guard !isFree(record.provider) else { return 0 }
        return Double(record.inputTokens) / 1_000_000 * settings.inputUSDPerMillion
            + Double(record.outputTokens) / 1_000_000 * settings.outputUSDPerMillion
    }

    public static func monthToDate(
        _ usage: [UsageRecord], settings: SpendCapSettings, now: Date = .now, calendar: Calendar = .current
    ) -> Double {
        guard let month = calendar.dateInterval(of: .month, for: now) else { return 0 }
        return usage.filter { month.contains($0.createdAt) }
            .reduce(0) { $0 + cost(of: $1, settings: settings) }
    }

    public static func status(
        _ usage: [UsageRecord], settings: SpendCapSettings, now: Date = .now, calendar: Calendar = .current
    ) -> Status {
        guard settings.isOn else { return .off }
        let spent = monthToDate(usage, settings: settings, now: now, calendar: calendar)
        if spent >= settings.monthlyLimitUSD { return .reached(spent: spent, limit: settings.monthlyLimitUSD) }
        if spent >= settings.monthlyLimitUSD * 0.8 { return .nearing(spent: spent, limit: settings.monthlyLimitUSD) }
        return .ok(spent: spent, limit: settings.monthlyLimitUSD)
    }

    public static func money(_ value: Double) -> String {
        String(format: "$%.2f", value)
    }

    /// The message shown in place of a run when the limit is reached.
    public static func blockedMessage(spent: Double, limit: Double) -> String {
        "Spend limit reached: \(money(spent)) of \(money(limit)) estimated this month on hosted models. "
            + "Raise the limit in Settings → General → Spend limit, or switch this bot to a model on this Mac."
    }

    /// Whether a send to `provider` should be refused. Models on this Mac are always allowed.
    public static func blocks(provider: String?, usage: [UsageRecord], settings: SpendCapSettings) -> String? {
        guard settings.isOn else { return nil }
        if let provider, isFree(provider) { return nil }
        if case .reached(let spent, let limit) = status(usage, settings: settings) {
            return blockedMessage(spent: spent, limit: limit)
        }
        return nil
    }
}

// Per-run aggregate budget ledger. A run and every run it hands work to share the root run's budget.
public struct RunBudget: Sendable {
    public var limitUSD: Double
    public var reservedUSD: Double
    public var spentUSD: Double
    public var tokensIn: Int
    public var tokensOut: Int

    static let empty = RunBudget(limitUSD: 0, reservedUSD: 0, spentUSD: 0, tokensIn: 0, tokensOut: 0)
}

public actor RunBudgetLedger {
    public static let shared = RunBudgetLedger()
    private var ledger = [String: RunBudget]()
    private var parents = [String: String]()

    private func root(of runId: String) -> String {
        var current = runId
        var hops = 0
        while let parent = parents[current], hops < 16 { current = parent; hops += 1 }
        return current
    }

    /// Makes `child` spend from `parent`'s budget; anything the child already used moves over.
    public func link(child: String, parent: String) {
        let r = root(of: parent)
        guard child != r, root(of: child) != r else { return }
        if let moved = ledger.removeValue(forKey: child) {
            var budget = ledger[r] ?? .empty
            budget.spentUSD += moved.spentUSD
            budget.reservedUSD += moved.reservedUSD
            budget.tokensIn += moved.tokensIn
            budget.tokensOut += moved.tokensOut
            ledger[r] = budget
        }
        parents[child] = r
    }

    public enum Status: Sendable {
        case ok(spent: Double, limit: Double)
        case nearing(spent: Double, limit: Double)
        case reached(spent: Double, limit: Double)
    }

    public func setLimit(runId: String, limitUSD: Double) {
        let runId = root(of: runId)
        var budget = ledger[runId] ?? .empty
        budget.limitUSD = limitUSD
        ledger[runId] = budget
    }

    public func reserve(runId: String, estimateUSD: Double) -> Bool {
        let runId = root(of: runId)
        var budget = ledger[runId] ?? .empty
        let newReserved = budget.reservedUSD + estimateUSD
        if budget.limitUSD > 0 && newReserved > budget.limitUSD { return false }
        budget.reservedUSD = newReserved
        ledger[runId] = budget
        return true
    }

    public func settle(runId: String, actualUSD: Double, tokensIn: Int, tokensOut: Int) {
        let runId = root(of: runId)
        var budget = ledger[runId] ?? .empty
        budget.spentUSD += actualUSD
        budget.tokensIn += tokensIn
        budget.tokensOut += tokensOut
        ledger[runId] = budget
    }

    public func status(runId: String) -> Status {
        guard let budget = ledger[root(of: runId)], budget.limitUSD > 0 else { return .ok(spent: 0, limit: 0) }
        if budget.spentUSD >= budget.limitUSD { return .reached(spent: budget.spentUSD, limit: budget.limitUSD) }
        if budget.spentUSD >= budget.limitUSD * 0.8 { return .nearing(spent: budget.spentUSD, limit: budget.limitUSD) }
        return .ok(spent: budget.spentUSD, limit: budget.limitUSD)
    }

    public func release(runId: String) {
        ledger.removeValue(forKey: root(of: runId))
        parents = parents.filter { $0.key != runId && $0.value != runId }
    }

    /// Returns a user-facing message if the next call would push this run past its limit.
    public func blocks(runId: String, estimateUSD: Double) -> String? {
        guard let budget = ledger[root(of: runId)], budget.limitUSD > 0 else { return nil }
        if budget.spentUSD + estimateUSD >= budget.limitUSD {
            return "Run budget reached for run \(runId): \(SpendCap.money(budget.spentUSD)) of \(SpendCap.money(budget.limitUSD)) spent across this run and its sub-agents. Raise the limit or switch this bot to a model on this Mac."
        }
        return nil
    }
}

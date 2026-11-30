import Foundation
import GrizzyBotCore
import Testing

private struct FakeExecutor: WorkflowNodeExecutor {
    var results: [String: JSONValue] = [:]
    var failing: Set<String> = []
    let calls = Calls()
    final class Calls: @unchecked Sendable {
        var log: [String] = []; var attempts: [String: Int] = [:]; private let lock = NSLock()
        func note(_ entry: String, node: String) -> Int {
            lock.lock(); defer { lock.unlock() }
            log.append(entry); attempts[node, default: 0] += 1
            return attempts[node]!
        }
    }

    func execute(_ node: WorkflowNode, args: [String: String], prompt: String?) async throws -> JSONValue {
        let n = calls.note("\(node.id):\(args.values.sorted().joined(separator: ","))\(prompt.map { "|\($0)" } ?? "")", node: node.id)
        if failing.contains(node.id) || (node.id == "flaky" && n < 2) { throw NSError(domain: "t", code: 1, userInfo: [NSLocalizedDescriptionKey: "boom"]) }
        return results[node.id] ?? .string("ok-\(node.id)")
    }
}

@Suite("Workflow")
struct WorkflowTests {
    let noSleep: @Sendable (Double) async -> Void = { _ in }

    @Test("a cycle, a missing edge target and an empty step are refused")
    func validation() {
        let a = WorkflowNode(id: "a", kind: .tool, tool: "x"), b = WorkflowNode(id: "b", kind: .tool, tool: "x")
        #expect(throws: WorkflowError.self) { try WorkflowValidator.order(.init(id: "w", name: "w", nodes: [a, b], edges: [.init(from: "a", to: "b"), .init(from: "b", to: "a")])) }
        #expect(throws: WorkflowError.self) { try WorkflowValidator.order(.init(id: "w", name: "w", nodes: [a], edges: [.init(from: "a", to: "zzz")])) }
        #expect(throws: WorkflowError.self) { try WorkflowValidator.order(.init(id: "w", name: "w", nodes: [WorkflowNode(id: "p", kind: .inference)])) }
        #expect(throws: Never.self) { _ = try WorkflowValidator.order(.init(id: "w", name: "w", nodes: [a, b], edges: [.init(from: "a", to: "b")])) }
    }

    @Test("bindings flow from input and earlier steps into later ones, and the output is assembled")
    func bindings() async {
        let def = WorkflowDefinition(
            id: "w", name: "w", inputs: ["topic": "what to search"],
            nodes: [
                WorkflowNode(id: "search", kind: .tool, tool: "web_search", args: ["q": "{{input.topic}}"]),
                WorkflowNode(id: "sum", kind: .inference, prompt: "Summarise {{nodes.search.output.title}}"),
            ],
            edges: [.init(from: "search", to: "sum")],
            output: ["answer": "{{nodes.sum.output}} about {{input.topic}}"]
        )
        var ex = FakeExecutor()
        ex.results = ["search": .object(["title": .string("Bears")]), "sum": .string("A summary")]
        let run = await WorkflowRunner.run(def, input: ["topic": "bears"], executor: ex, sleep: noSleep)
        #expect(run.succeeded)
        #expect(ex.calls.log == ["search:bears", "sum:|Summarise Bears"])
        #expect(run.output["answer"] == "A summary about bears")
        let missing = await WorkflowRunner.run(def, input: [:], executor: ex, sleep: noSleep)
        #expect(!missing.succeeded && missing.error?.contains("topic") == true)
    }

    @Test("conditions pick a branch and the other is skipped")
    func branching() async {
        let def = WorkflowDefinition(
            id: "w", name: "w",
            nodes: [WorkflowNode(id: "check", kind: .tool, tool: "t"), WorkflowNode(id: "yes", kind: .tool, tool: "t"), WorkflowNode(id: "no", kind: .tool, tool: "t")],
            edges: [
                .init(from: "check", to: "yes", when: .init(path: "status", op: .equals, value: "up")),
                .init(from: "check", to: "no", when: .init(path: "status", op: .notEquals, value: "up")),
            ]
        )
        var ex = FakeExecutor()
        ex.results = ["check": .object(["status": .string("up")])]
        let run = await WorkflowRunner.run(def, input: [:], executor: ex, sleep: noSleep)
        #expect(run.steps.map(\.status) == [.succeeded, .succeeded, .skipped])
    }

    @Test("retries, then onError policies: fail stops, continue and skip let the run go on")
    func errors() async {
        let retry = WorkflowDefinition(id: "w", name: "w", nodes: [WorkflowNode(id: "flaky", kind: .tool, tool: "t", maxAttempts: 3)])
        let r1 = await WorkflowRunner.run(retry, input: [:], executor: FakeExecutor(), sleep: noSleep)
        #expect(r1.succeeded && r1.steps[0].attempts == 2)

        let chain = WorkflowDefinition(
            id: "w", name: "w",
            nodes: [WorkflowNode(id: "bad", kind: .tool, tool: "t", onError: .fail), WorkflowNode(id: "after", kind: .tool, tool: "t")],
            edges: [.init(from: "bad", to: "after", on: .success)]
        )
        var ex = FakeExecutor(); ex.failing = ["bad"]
        let r2 = await WorkflowRunner.run(chain, input: [:], executor: ex, sleep: noSleep)
        #expect(!r2.succeeded && r2.steps[1].status == .skipped)

        var handled = chain
        handled.nodes[0].onError = .continue
        handled.edges[0].on = .always
        let r3 = await WorkflowRunner.run(handled, input: [:], executor: ex, sleep: noSleep)
        #expect(r3.succeeded && r3.steps[1].status == .succeeded)
    }

    @Test("an error edge handles a failure")
    func errorEdge() async {
        let def = WorkflowDefinition(
            id: "w", name: "w",
            nodes: [WorkflowNode(id: "bad", kind: .tool, tool: "t"), WorkflowNode(id: "recover", kind: .tool, tool: "t"), WorkflowNode(id: "normal", kind: .tool, tool: "t")],
            edges: [.init(from: "bad", to: "recover", on: .error), .init(from: "bad", to: "normal", on: .success)]
        )
        var ex = FakeExecutor(); ex.failing = ["bad"]
        let run = await WorkflowRunner.run(def, input: [:], executor: ex, sleep: noSleep)
        #expect(run.succeeded)
        #expect(run.steps.map(\.status) == [.failed, .succeeded, .skipped])
    }

    @Test("requirements name missing tools and secrets; a saved workflow reloads")
    func requirementsAndLibrary() throws {
        let def = WorkflowDefinition(id: "Daily Check", name: "d", nodes: [WorkflowNode(id: "a", kind: .tool, tool: "shell")], requires: .init(secrets: ["API_TOKEN"]))
        #expect(WorkflowValidator.missingRequirements(def, enabledTools: [], secretNames: []).count == 2)
        #expect(WorkflowValidator.missingRequirements(def, enabledTools: ["shell"], secretNames: ["api_token"]).isEmpty)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("wf-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try WorkflowLibrary.save(def, root: root)
        #expect(WorkflowLibrary.load(root: root) == [def])
    }
}

@Suite("Typed workflow inputs")
struct TypedWorkflowInputTests {
    private func flow(_ types: [String: WorkflowInputType], inputs: [String: String]? = nil, defaults: [String: String] = [:]) -> WorkflowDefinition {
        WorkflowDefinition(
            id: "t", name: "t",
            inputs: inputs ?? Dictionary(uniqueKeysWithValues: types.keys.map { ($0, "x") }),
            defaults: defaults, inputTypes: types,
            nodes: [WorkflowNode(id: "a", kind: .tool, tool: "x", args: ["v": "{{input.n}}"])]
        )
    }

    private func normalized(_ value: String, _ type: WorkflowInputType) -> (String, [String]) {
        var values = ["n": value]
        let problems = WorkflowInputs.normalize(&values, types: ["n": type])
        return (values["n"] ?? "", problems)
    }

    @Test("numbers and whole numbers are checked, with bounds")
    func numbers() {
        #expect(normalized(" 7 ", WorkflowInputType(.integer, minimum: 1, maximum: 10)) == ("7", []))
        #expect(normalized("2.5", WorkflowInputType(.number)) == ("2.5", []))
        #expect(normalized("ten", WorkflowInputType(.integer)).1.count == 1)
        #expect(normalized("2.5", WorkflowInputType(.integer)).1.count == 1, "a whole number is not a decimal")
        #expect(normalized("0", WorkflowInputType(.integer, minimum: 1)).1.count == 1)
        #expect(normalized("11", WorkflowInputType(.integer, maximum: 10)).1.count == 1)
        #expect(normalized("nan", WorkflowInputType(.number)).1.count == 1)
        #expect(normalized("inf", WorkflowInputType(.number)).1.count == 1)
    }

    @Test("booleans accept the usual words and become true or false")
    func booleans() {
        for yes in ["true", "Yes", "Y", "1", "ON"] { #expect(normalized(yes, WorkflowInputType(.boolean)) == ("true", [])) }
        for no in ["false", "No", "n", "0", "off"] { #expect(normalized(no, WorkflowInputType(.boolean)) == ("false", [])) }
        #expect(normalized("maybe", WorkflowInputType(.boolean)).1.count == 1)
    }

    @Test("a choice matches without regard to case and is rewritten to the option as written")
    func choices() {
        let type = WorkflowInputType(.choice, options: ["staging", "Production"])
        #expect(normalized("PRODUCTION", type) == ("Production", []))
        #expect(normalized("prod", type).1.count == 1)
    }

    @Test("a url must be http or https with a host")
    func urls() {
        #expect(normalized("https://example.com/x", WorkflowInputType(.url)).1.isEmpty)
        for bad in ["file:///etc/passwd", "javascript:alert(1)", "example.com", "http://", "ftp://x.com"] {
            #expect(normalized(bad, WorkflowInputType(.url)).1.count == 1, "\(bad)")
        }
    }

    @Test("free text and untyped inputs are left alone")
    func freeText() {
        var values = ["a": "  anything  ", "b": "x"]
        #expect(WorkflowInputs.normalize(&values, types: ["a": .string]).isEmpty)
        #expect(values["a"] == "  anything  ")
        #expect(WorkflowInputs.normalize(&values, types: [:]).isEmpty)
    }

    @Test("a run with a bad input stops before any step runs and says which field")
    func runRefusesBadInput() async {
        let exec = CountingExecutor()
        let record = await WorkflowRunner.run(flow(["n": WorkflowInputType(.integer, minimum: 1, maximum: 5)]), input: ["n": "9"], executor: exec)
        #expect(!record.succeeded)
        #expect(record.steps.isEmpty)
        #expect(record.error?.contains("n must be whole number 1–5") == true)
        #expect(exec.count == 0)
    }

    @Test("a good input runs, and the step sees the canonical text")
    func runUsesCanonicalText() async {
        let exec = CountingExecutor()
        let def = flow(["n": WorkflowInputType(.boolean)])
        let record = await WorkflowRunner.run(def, input: ["n": "Yes"], executor: exec)
        #expect(record.succeeded)
        #expect(exec.lastArgs["v"] == "true")
    }

    @Test("a typed field that is not an input, an empty choice and inverted bounds are refused")
    func definitionChecks() {
        #expect(throws: WorkflowError.self) { try WorkflowValidator.order(flow(["n": .string], inputs: ["other": "x"])) }
        #expect(throws: WorkflowError.self) { try WorkflowValidator.order(flow(["n": WorkflowInputType(.choice)])) }
        #expect(throws: WorkflowError.self) { try WorkflowValidator.order(flow(["n": WorkflowInputType(.integer, minimum: 5, maximum: 1)])) }
        #expect(throws: Never.self) { _ = try WorkflowValidator.order(flow(["n": WorkflowInputType(.integer, minimum: 1, maximum: 5)])) }
    }

    @Test("a workflow file written before types existed still decodes, and types survive a round trip")
    func compatibility() throws {
        let old = #"{"id":"w","name":"w","summary":"","inputs":{"q":"query"},"defaults":{},"nodes":[],"edges":[],"output":{},"requires":{"tools":[],"secrets":[]}}"#
        let decoded = try JSONDecoder().decode(WorkflowDefinition.self, from: Data(old.utf8))
        #expect(decoded.inputTypes == nil)
        let typed = flow(["n": WorkflowInputType(.choice, options: ["a", "b"])])
        let again = try JSONDecoder().decode(WorkflowDefinition.self, from: JSONEncoder().encode(typed))
        #expect(again.inputTypes?["n"]?.options == ["a", "b"])
        #expect(typed.describeInput("n") == "n (one of a, b)")
    }
}

private final class CountingExecutor: WorkflowNodeExecutor, @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0
    private var args: [String: String] = [:]
    var count: Int { lock.lock(); defer { lock.unlock() }; return calls }
    var lastArgs: [String: String] { lock.lock(); defer { lock.unlock() }; return args }
    func execute(_ node: WorkflowNode, args: [String: String], prompt: String?) async throws -> JSONValue {
        lock.withLock { calls += 1; self.args = args }
        return .string("ok")
    }
}

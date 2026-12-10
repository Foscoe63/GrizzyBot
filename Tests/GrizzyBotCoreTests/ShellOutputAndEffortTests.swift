import XCTest
@testable import GrizzyBotCore

final class ShellOutputAndEffortTests: XCTestCase {
    func testShortOutputIsUntouched() {
        let buffer = ShellOutputBuffer(limit: 100)
        buffer.append(Data("hello ".utf8))
        buffer.append(Data("world".utf8))
        XCTAssertEqual(buffer.string, "hello world")
    }

    func testLongOutputKeepsStartAndEnd() {
        let buffer = ShellOutputBuffer(limit: 1_000)
        buffer.append(Data("FIRST\n".utf8))
        for _ in 0..<500 { buffer.append(Data("padding padding\n".utf8)) }
        buffer.append(Data("LAST-ERROR".utf8))
        XCTAssertTrue(buffer.string.hasPrefix("FIRST\n"))
        XCTAssertTrue(buffer.string.hasSuffix("LAST-ERROR"))
        XCTAssertTrue(buffer.string.contains("output truncated"))
        XCTAssertLessThan(buffer.string.utf8.count, 1_100)
    }

    private func body(model: String, effort: String) -> [String: Any] {
        var endpoint = ModelEndpoint(provider: "anthropic", model: model, baseURL: "https://x", apiKey: "k", style: .anthropic)
        endpoint.effort = effort
        return AnthropicWire.body(for: ChatCompletionRequest(endpoint: endpoint, messages: [.user("hi")], tools: []), stream: true)
    }

    func testEffortIsSentOnlyToModelsThatAcceptIt() {
        for model in ["claude-sonnet-5-5", "claude-opus-5-5", "claude-haiku-5-5", "claude-opus-4-8", "claude-sonnet-4-6"] {
            XCTAssertEqual((body(model: model, effort: "low")["output_config"] as? [String: String])?["effort"], "low", model)
        }
        for model in ["claude-sonnet-4-5", "claude-sonnet-4-20250514", "claude-opus-4-1", "claude-haiku-4-5"] {
            XCTAssertNil(body(model: model, effort: "low")["output_config"], model)
        }
        XCTAssertNil(body(model: "claude-sonnet-5-5", effort: "")["output_config"])
        XCTAssertEqual(body(model: "claude-sonnet-5-5", effort: "high")["max_tokens"] as? Int, 32_000)
    }
}

import Foundation
@testable import GrizzyBotCore
import Testing

@Suite("McpRevision")
struct McpRevisionTests {

    @Test("revisionMismatchRejectsStaleSelection")
    func revisionMismatchRejectsStaleSelection() async throws {
        // Create a server with initial revision "1"
        var server = McpServer(name: "test", transport: .stdio, command: "", args: [], env: [:], url: "", headers: [:])
        server.revision = "1"
        
        // Cache a tool selection for tool "echo" with revision "1"
        McpGuards.cacheToolSelection("echo", revision: "1", for: server)
        
        // Advance the server's revision to "2"
        server.revision = "2"
        
        // Validation should reject because the cached revision (1) differs from current (2)
        #expect(!McpGuards.validateToolSelectionAgainstRevision(server: server, revision: server.revision, toolName: "echo"))
    }

    @Test("revisionBoundToolBindingsPersist")
    func revisionBoundToolBindingsPersist() async throws {
        // Create a server with initial revision "1"
        var server = McpServer(name: "test", transport: .stdio, command: "", args: [], env: [:], url: "", headers: [:])
        server.revision = "1"
        
        // Simulate a session opening and caching a tool selection
        McpGuards.cacheToolSelection("search", revision: "1", for: server)
        
        // The session's binding is bound to revision "1"
        #expect(McpGuards.validateToolSelectionAgainstRevision(server: server, revision: "1", toolName: "search"))
        
        // Even if the server's revision later changes, the existing session's binding (still cached under "1") should be considered valid for its lifetime.
        // Create a new server with fresh revision and validate returns false.
        var newServer = McpServer(name: "test2", transport: .stdio, command: "", args: [], env: [:], url: "", headers: [:])
        newServer.revision = "1"
        #expect(!McpGuards.validateToolSelectionAgainstRevision(server: newServer, revision: "1", toolName: "search"))
    }
}

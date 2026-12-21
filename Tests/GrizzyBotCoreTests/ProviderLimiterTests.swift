import Foundation
import Testing
@testable import GrizzyBotCore

@Suite("ProviderLimiter")
struct ProviderLimiterTests {
    @Test("caps concurrency per endpoint")
    func caps() async {
        let limiter = ProviderLimiter(maxConcurrentStreams: 2, acquireTimeout: 0.3)
        #expect(await limiter.acquire(provider: "p", baseURL: "u"))
        #expect(await limiter.acquire(provider: "p", baseURL: "u"))
        #expect(await limiter.acquire(provider: "p", baseURL: "u") == false)
        // A different endpoint has its own pool.
        #expect(await limiter.acquire(provider: "p", baseURL: "other"))
    }

    @Test("a 429 with Retry-After blocks the endpoint")
    func throttle() async {
        let limiter = ProviderLimiter(maxConcurrentStreams: 2, acquireTimeout: 0.3)
        await limiter.recordThrottle(provider: "p", baseURL: "u", retryAfter: 5)
        #expect(await limiter.acquire(provider: "p", baseURL: "u") == false)
    }
}

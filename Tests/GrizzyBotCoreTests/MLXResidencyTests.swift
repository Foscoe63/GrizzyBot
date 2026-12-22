import Foundation
import GrizzyBotCore
import Testing

@Suite("MLX residency")
struct MLXResidencyTests {
    @Test("idle unload waits for the timeout and never interrupts a reply")
    func idle() {
        let r = MLXResidency()
        r.idleSeconds = 300
        let t0 = Date(timeIntervalSince1970: 1_000)
        #expect(!r.shouldUnloadForIdle(now: t0), "nothing loaded yet")
        r.begin(now: t0)
        #expect(!r.shouldUnloadForIdle(now: t0.addingTimeInterval(10_000)), "still generating")
        r.end(now: t0.addingTimeInterval(5))
        #expect(!r.shouldUnloadForIdle(now: t0.addingTimeInterval(200)))
        #expect(r.shouldUnloadForIdle(now: t0.addingTimeInterval(400)))
        r.unloaded()
        #expect(!r.shouldUnloadForIdle(now: t0.addingTimeInterval(9_999)))
    }

    @Test("memory pressure frees an idle model but not a busy one")
    func pressure() {
        let r = MLXResidency()
        r.begin()
        #expect(!r.shouldUnloadForPressure())
        r.end()
        #expect(r.shouldUnloadForPressure())
    }

    @Test("a manual unload releases an idle model at once")
    func manualIdle() async {
        let r = MLXResidency()
        let count = Counter()
        r.unloadHandler = { await count.bump() }
        r.begin()
        r.end()
        #expect(await r.requestUnload())
        #expect(await count.value == 1)
        #expect(!r.shouldUnloadForPressure())
    }

    @Test("a manual unload during a reply waits for it to finish")
    func manualBusy() async throws {
        let r = MLXResidency()
        let count = Counter()
        r.unloadHandler = { await count.bump() }
        r.begin()
        r.begin()
        #expect(!(await r.requestUnload()))
        r.end()
        #expect(await count.value == 0, "one reply is still running")
        r.end()
        for _ in 0..<100 where await count.value == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await count.value == 1)
    }
}

private actor Counter {
    var value = 0
    func bump() { value += 1 }
}

import CoreGraphics
import Foundation
import Testing
@testable import GrizzyBotCore

@Suite struct ComputerInputParityTests {
    @Test func lettersGetTheirOwnKeyCodes() {
        #expect(ComputerKeyMap.parse("cmd+s").virtualKey == 1)
        #expect(ComputerKeyMap.parse("cmd+t").virtualKey == 17)
        #expect(ComputerKeyMap.parse("cmd+-").key == "-")
        #expect(ComputerKeyMap.parse("cmd+-").command)
        #expect(!ComputerKeyMap.isKnown("banana"))
    }

    @Test func quitLogOutAndForceQuitAreRefused() {
        for chord in ["cmd+q", "cmd+w", "cmd+shift+q", "cmd+option+shift+q", "cmd+ctrl+q", "cmd+option+escape"] {
            #expect(ComputerKeyMap.refusal(ComputerKeyMap.parse(chord)) != nil, "\(chord)")
        }
        #expect(ComputerKeyMap.refusal(ComputerKeyMap.parse("cmd+s")) == nil)
        #expect(ComputerKeyMap.refusal(ComputerKeyMap.parse("q")) == nil)
    }

    @Test func textIsSplitBetweenWholeCharacters() {
        let text = String(repeating: "👨‍👩‍👧", count: 9) + "\n\té"
        let pieces = ComputerTyping.pieces(text)
        let rebuilt = pieces.map { piece -> String in
            switch piece {
            case .text(let run):
                #expect(run.utf16.count <= 20)
                return run
            case .key(let code): return code == 36 ? "\n" : "\t"
            }
        }.joined()
        #expect(rebuilt == text)
    }

    @Test func dragReachesThePrivateDesktop() {
        let arguments = XdotoolCommands.arguments(
            for: ComputerInput(kind: .drag, x: 1, y: 2, toX: 30, toY: 40), frame: .square(100, 100))
        #expect(arguments?.contains("mousedown") == true)
        #expect(arguments?.contains("mouseup") == true)
    }

    @Test func zoomCropsAndEnlarges() async throws {
        let snapshot = await FileDesktopRuntime().snapshot(botId: "z")
        let jpeg = try #require(snapshot?.jpeg)
        let zoomed = try #require(ComputerZoom.crop(jpeg: jpeg, x: 100, y: 100, width: 200, height: 100))
        #expect(zoomed.rect == CGRect(x: 100, y: 100, width: 200, height: 100))
        #expect(ComputerZoom.crop(jpeg: jpeg, x: 5000, y: 0, width: 200, height: 100) == nil)
    }
}

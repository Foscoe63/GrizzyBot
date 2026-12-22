import AppKit
import GrizzyBotCore
import SwiftUI

struct MenuBarView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("GrizzyBot")
                .font(.headline)
            Text(statusLine)
                .font(.caption)
                .foregroundStyle(.secondary)
            Divider()
            let waiting = store.needsYou()
            if !waiting.isEmpty {
                Text("Needs you (\(waiting.count))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                ForEach(waiting, id: \.botId) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(item.botName): \(item.tool)")
                            .font(.caption.weight(.medium))
                        Text(item.detail)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        HStack {
                            if item.answerableHere {
                                Button("Allow") { _ = store.answerPendingApproval(botId: item.botId, decision: .allow) }
                                Button("Deny") { _ = store.answerPendingApproval(botId: item.botId, decision: .deny) }
                            } else {
                                Button("Open") {
                                    MainWindowController.showMainWindow()
                                    store.selectBot(item.botId)
                                }
                            }
                        }
                    }
                }
                Divider()
            }
            if store.missedRoutineCount > 0 {
                Text("\(store.missedRoutineCount) missed routine\(store.missedRoutineCount == 1 ? "" : "s")")
                    .foregroundStyle(.orange)
            }
            ForEach(store.allRoutines.prefix(5)) { routine in
                Button(routine.name) {
                    store.runRoutine(routine.id)
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            MLXLoadedModelRow()
            Divider()
            Button("Open GrizzyBot") {
                MainWindowController.showMainWindow()
            }
            Button("Open Routines") {
                MainWindowController.showMainWindow()
                store.showRoutinesPage()
            }
            Button("Quit") {
                NSApp.terminate(nil)
            }
        }
        .padding(8)
        .frame(minWidth: 220)
    }

    private var statusLine: String {
        let working = store.bots.filter { $0.status == "working" }.count
        if working > 0 { return "\(working) bot\(working == 1 ? "" : "s") working" }
        // Event-only routines have no next time; the soonest scheduled one is what's "next".
        if let next = store.allRoutines.filter({ $0.active && $0.hasSchedule }).compactMap(\.nextRunAt).min() {
            return "Next routine \(next.formatted(date: .omitted, time: .shortened))"
        }
        return "Idle"
    }
}

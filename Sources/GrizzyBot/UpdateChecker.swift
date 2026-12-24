import AppKit
import Foundation
import GrizzyBotCore
import SwiftUI

/// Asks GitHub for the latest published release and compares it with the running version.
/// The person can download the disk image or visit the release page; nothing is installed for them.
enum UpdateChecker {
    static let latestReleaseAPI = URL(string: "https://api.github.com/repos/Foscoe63/GrizzyBot/releases/latest")!
    static let releasesPage = URL(string: "https://github.com/Foscoe63/GrizzyBot/releases")!

    enum Outcome: Sendable {
        case upToDate(current: String)
        case available(current: String, release: UpdateRelease)
        case failed(String)
    }

    @MainActor private static var didAutoCheck = false
    @MainActor private static var downloadTask: URLSessionDownloadTask?
    @MainActor private static var downloadPanel: NSPanel?

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    static func check() async -> Outcome {
        let current = currentVersion
        var request = URLRequest(url: latestReleaseAPI, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("GrizzyBot", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                return .upToDate(current: current) // no releases published yet
            }
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return .failed("GitHub returned an unexpected response.")
            }
            let release = try JSONDecoder().decode(UpdateRelease.self, from: data)
            return UpdateRelease.isNewer(release.version, than: current)
                ? .available(current: current, release: release)
                : .upToDate(current: current)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Runs a check and tells the person the result. `silent` suppresses "up to date" and errors
    /// (used for the automatic check at launch).
    @MainActor
    static func run(silent: Bool) async {
        if silent {
            guard !didAutoCheck else { return }
            didAutoCheck = true
        }
        let outcome = await check()
        let alert = NSAlert()
        switch outcome {
        case .available(let current, let release):
            alert.messageText = "GrizzyBot \(release.version) is available"
            let image = release.diskImage
            alert.informativeText = image == nil
                ? "You have \(current). Open the release page to download the update."
                : "You have \(current). The update can be saved to your Downloads folder."
            if image != nil { alert.addButton(withTitle: "Download") }
            alert.addButton(withTitle: "Open Release Page")
            alert.addButton(withTitle: "Later")
            NSApplication.shared.activate(ignoringOtherApps: true)
            let choice = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            if let image, choice == 0 {
                download(image)
            } else if choice == (image == nil ? 0 : 1) {
                NSWorkspace.shared.open(release.pageURL)
            }
        case .upToDate(let current):
            guard !silent else { return }
            alert.messageText = "GrizzyBot is up to date"
            alert.informativeText = "You have the latest version (\(current))."
            alert.addButton(withTitle: "OK")
            alert.addButton(withTitle: "Open Release Page")
            if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(releasesPage) }
        case .failed(let message):
            guard !silent else { return }
            alert.messageText = "Couldn't check for updates"
            alert.informativeText = message
            alert.addButton(withTitle: "Open Release Page")
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(releasesPage) }
        }
    }

    /// Saves the disk image to Downloads, showing progress, then opens it.
    @MainActor
    private static func download(_ asset: UpdateRelease.Asset) {
        if downloadTask != nil {
            downloadPanel?.makeKeyAndOrderFront(nil)
            return
        }
        let task = makeDownloadTask(asset) { result in
            Task { @MainActor in finishDownload(result) }
        }
        downloadTask = task

        let view = VStack(alignment: .trailing, spacing: 12) {
            ProgressView(task.progress)
            Button("Cancel") { task.cancel() }
        }
        .padding(20)
        .frame(width: 360)
        let panel = NSPanel(contentViewController: NSHostingController(rootView: view))
        panel.styleMask = [.titled]
        panel.title = "Downloading \(asset.name)"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        downloadPanel = panel

        task.resume()
    }

    /// Built outside the main actor: URLSession calls back on its own queue, and the temporary
    /// file is deleted as soon as that callback returns.
    private nonisolated static func makeDownloadTask(
        _ asset: UpdateRelease.Asset,
        completion: @escaping @Sendable (Result<URL, any Error>) -> Void
    ) -> URLSessionDownloadTask {
        URLSession.shared.downloadTask(with: asset.url) { temporary, response, error in
            completion(Result {
                if let error { throw error }
                guard let temporary, (response as? HTTPURLResponse)?.statusCode == 200 else {
                    throw URLError(.badServerResponse)
                }
                let folder = try FileManager.default.url(
                    for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: true
                )
                return try UpdateRelease.fileDownload(at: temporary, asset: asset, into: folder)
            })
        }
    }

    @MainActor
    private static func finishDownload(_ result: Result<URL, any Error>) {
        downloadTask = nil
        downloadPanel?.close()
        downloadPanel = nil

        let alert = NSAlert()
        switch result {
        case .success(let file):
            guard NSWorkspace.shared.open(file) else {
                NSWorkspace.shared.activateFileViewerSelecting([file])
                return
            }
            alert.messageText = "Update downloaded"
            alert.informativeText = "Quit GrizzyBot, then drag the new version from \(file.lastPathComponent) to Applications."
            alert.addButton(withTitle: "Quit GrizzyBot")
            alert.addButton(withTitle: "Later")
            if alert.runModal() == .alertFirstButtonReturn { NSApplication.shared.terminate(nil) }
        case .failure(let error):
            if (error as? URLError)?.code == .cancelled { return }
            alert.messageText = "Couldn't download the update"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "Open Release Page")
            alert.addButton(withTitle: "OK")
            if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(releasesPage) }
        }
    }
}

import XCTest
@testable import GrizzyBotCore

final class UpdateReleaseTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func release(assetURL: String) throws -> UpdateRelease {
        let json = """
        {"tag_name": "v0.23.0", "html_url": "https://github.com/o/r/releases/tag/v0.23.0",
         "assets": [{"name": "notes.txt", "browser_download_url": "https://github.com/o/r/notes.txt"},
                    {"name": "App-0.23.0.dmg", "browser_download_url": "\(assetURL)", "digest": null}]}
        """
        return try JSONDecoder().decode(UpdateRelease.self, from: Data(json.utf8))
    }

    private func asset(digest: String?) -> UpdateRelease.Asset {
        .init(name: "App.dmg", url: URL(string: "https://github.com/o/r/App.dmg")!, digest: digest)
    }

    private func temporaryFile() throws -> URL {
        let url = folder.appendingPathComponent(UUID().uuidString)
        try Data("abc".utf8).write(to: url)
        return url
    }

    /// SHA-256 of "abc".
    private let digest = "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

    func testPicksDiskImageFromGitHubOnly() throws {
        let good = try release(assetURL: "https://github.com/o/r/releases/download/v0.23.0/App-0.23.0.dmg")
        XCTAssertEqual(good.version, "0.23.0")
        XCTAssertEqual(good.diskImage?.name, "App-0.23.0.dmg")
        XCTAssertNil(try release(assetURL: "https://example.com/App-0.23.0.dmg").diskImage)
        XCTAssertNil(try release(assetURL: "http://github.com/App-0.23.0.dmg").diskImage)
    }

    func testVersionComparison() {
        XCTAssertTrue(UpdateRelease.isNewer("0.22.1", than: "0.22.0"))
        XCTAssertTrue(UpdateRelease.isNewer("0.100", than: "0.22.0"))
        XCTAssertFalse(UpdateRelease.isNewer("0.22", than: "0.22.0"))
    }

    func testFilesVerifiedDownloadWithoutOverwritingAndQuarantinesIt() throws {
        let first = try UpdateRelease.fileDownload(at: temporaryFile(), asset: asset(digest: digest), into: folder)
        let second = try UpdateRelease.fileDownload(at: temporaryFile(), asset: asset(digest: digest), into: folder)
        XCTAssertEqual(first.lastPathComponent, "App.dmg")
        XCTAssertEqual(second.lastPathComponent, "App 2.dmg")
        XCTAssertNotNil(try first.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties)
    }

    func testRejectsWrongChecksum() throws {
        let file = try temporaryFile()
        XCTAssertThrowsError(
            try UpdateRelease.fileDownload(at: file, asset: asset(digest: "sha256:00"), into: folder)
        ) { XCTAssertEqual($0 as? UpdateRelease.DownloadError, .checksumMismatch) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("App.dmg").path))
    }
}

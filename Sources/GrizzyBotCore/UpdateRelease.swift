import CryptoKit
import Foundation

/// The parts of a GitHub release the update check needs, and how a downloaded disk image
/// is checked and filed. Kept out of the app target so it can be tested.
public struct UpdateRelease: Decodable, Sendable, Equatable {
    public struct Asset: Decodable, Sendable, Equatable {
        public let name: String
        public let url: URL
        /// "sha256:<hex>", as GitHub reports it. Older uploads have none.
        public let digest: String?

        enum CodingKeys: String, CodingKey {
            case name, digest
            case url = "browser_download_url"
        }
    }

    public enum DownloadError: LocalizedError, Equatable {
        case checksumMismatch

        public var errorDescription: String? {
            "The downloaded file does not match the one GitHub published, so it was discarded."
        }
    }

    public let tagName: String
    public let pageURL: URL
    public let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case assets
        case tagName = "tag_name"
        case pageURL = "html_url"
    }

    public var version: String {
        tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
    }

    /// The disk image to offer, only if it is served over HTTPS from github.com.
    public var diskImage: Asset? {
        assets.first {
            $0.name.lowercased().hasSuffix(".dmg") && $0.url.scheme == "https" && $0.url.host() == "github.com"
        }
    }

    /// Dotted numeric comparison ("0.18.0" < "0.19"); missing parts count as 0.
    public static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.split(separator: "-").first.map(String.init)?
                .split(separator: ".").map { Int($0) ?? 0 } ?? []
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// Verifies `temporary` against the asset's checksum, then moves it into `folder` without
    /// replacing anything already there. The file is marked as downloaded from the internet, so
    /// macOS checks its signature when it is opened, as it does for a browser download.
    public static func fileDownload(at temporary: URL, asset: Asset, into folder: URL) throws -> URL {
        if let digest = asset.digest?.lowercased(), digest.hasPrefix("sha256:") {
            guard try sha256(of: temporary) == String(digest.dropFirst("sha256:".count)) else {
                throw DownloadError.checksumMismatch
            }
        }

        let files = FileManager.default
        let name = (asset.name as NSString).lastPathComponent as NSString
        var destination = folder.appendingPathComponent(name as String)
        var copy = 2
        while files.fileExists(atPath: destination.path) {
            destination = folder.appendingPathComponent("\(name.deletingPathExtension) \(copy).\(name.pathExtension)")
            copy += 1
        }
        try files.moveItem(at: temporary, to: destination)

        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
            kLSQuarantineAgentNameKey as String: "GrizzyBot",
            kLSQuarantineDataURLKey as String: asset.url,
        ]
        do {
            try destination.setResourceValues(values)
        } catch {
            try? files.removeItem(at: destination)
            throw error
        }
        return destination
    }

    private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

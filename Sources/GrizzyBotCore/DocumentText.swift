import AppKit
import Foundation
import PDFKit

/// The plain text of a PDF or word-processor document, for `read_file`.
public enum DocumentText {
    public static let maxFileBytes = 25 * 1_048_576
    public static let maxCharacters = 200_000

    private static let wordTypes: [String: NSAttributedString.DocumentType] = [
        "docx": .officeOpenXML, "doc": .docFormat, "rtf": .rtf, "odt": .openDocument,
    ]

    public static func isDocument(_ path: String) -> Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        return ext == "pdf" || wordTypes[ext] != nil
    }

    /// Documents that writing text over would destroy. RTF is plain text, so it is not one.
    public static func isBinaryDocument(_ path: String) -> Bool {
        ["pdf", "docx", "doc", "odt"].contains((path as NSString).pathExtension.lowercased())
    }

    public enum Failure: Error, LocalizedError, Equatable {
        case tooLarge
        case unreadable
        case locked
        case noText

        public var errorDescription: String? {
            switch self {
            case .tooLarge: return "That document is over 25 MB."
            case .unreadable: return "That file could not be opened as a document. It may be damaged."
            case .locked: return "That PDF is password protected."
            case .noText: return "No text in that document. A scanned PDF holds pictures of pages, not text."
            }
        }
    }

    public static func extract(from url: URL) throws -> String {
        let size = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size <= maxFileBytes else { throw Failure.tooLarge }
        let ext = url.pathExtension.lowercased()
        let text = ext == "pdf" ? try pdf(url) : try word(url, type: wordTypes[ext])
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.noText }
        guard text.count > maxCharacters else { return text }
        return String(text.prefix(maxCharacters)) + "\n...[document truncated at \(maxCharacters) characters]"
    }

    private static func pdf(_ url: URL) throws -> String {
        guard let document = PDFDocument(url: url) else { throw Failure.unreadable }
        guard !document.isLocked else { throw Failure.locked }
        var pages: [String] = []
        var length = 0
        for index in 0..<document.pageCount where length <= maxCharacters {
            let body = document.page(at: index)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !body.isEmpty else { continue }
            pages.append("[Page \(index + 1) of \(document.pageCount)]\n\(body)")
            length += body.count
        }
        return pages.joined(separator: "\n\n")
    }

    private static func word(_ url: URL, type: NSAttributedString.DocumentType?) throws -> String {
        // The type is named outright, so a misnamed web page can't pull in the HTML importer.
        guard let type,
              let text = try? NSAttributedString(url: url, options: [.documentType: type], documentAttributes: nil)
        else { throw Failure.unreadable }
        return text.string
    }
}

// MARK: - FileVersionGuard

import CryptoKit
import Foundation

public final class FileVersionGuard {
    private var entries: [String: Entry] = [:]
    private let lock = NSLock()

    private final class Entry {
        var version: Int? = nil
        var writing = false
        let serial = NSLock()
    }

    public init() {}

    public func readVersion(for path: String) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        return entries[path]?.version
    }

    public func hasRead(path: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return entries[path] != nil
    }

    public func noteRead(path: String, version: Int?) {
        lock.lock()
        defer { lock.unlock() }
        let entry = entries[path] ?? Entry()
        entry.version = version
        entries[path] = entry
    }

    public func canWrite(path: String, expectedVersion: Int?) -> Bool {
        lock.lock()
        let writing = entries[path]?.writing ?? false
        lock.unlock()
        if writing { return false }
        let current = Self.currentVersion(atPath: path)
        return current == expectedVersion
    }

    @discardableResult
    public func beginWrite(path: String) -> Bool {
        lock.lock()
        let entry = entries[path] ?? {
            let fresh = Entry()
            entries[path] = fresh
            return fresh
        }()
        lock.unlock()
        entry.serial.lock()
        lock.lock()
        entry.writing = true
        lock.unlock()
        return true
    }

    @discardableResult
    public func endWrite(path: String, newVersion: Int?) -> Bool {
        lock.lock()
        if let entry = entries[path] {
            entry.version = newVersion
            entry.writing = false
        }
        lock.unlock()
        if let entry = entries[path] {
            entry.serial.unlock()
        }
        return true
    }

    static func version(of content: String) -> Int {
        let hash = Array(SHA256.hash(data: Data(content.utf8)))
        var stamp = 0
        for i in 0..<4 {
            stamp = (stamp << 8) | Int(hash[i])
        }
        return stamp
    }

    static func currentVersion(atPath path: String) -> Int? {
        guard let content = try? String(contentsOf: URL(fileURLWithPath: path), encoding: .utf8) else {
            return nil
        }
        return version(of: content)
    }
}


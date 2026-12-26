import Foundation

public struct RecentFileEntry: Equatable, Sendable {
    public let url: URL
    public let displayTitle: String
    public let fullPath: String
}

/// Persists recently opened and saved Markdown files (most recent first, deduplicated, capped).
public final class RecentFilesManager: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String
    public let maxCount: Int
    private let lock = NSLock()

    public init(
        defaults: UserDefaults = .standard,
        key: String = "sigla.recentFilePaths",
        maxCount: Int = 15
    ) {
        self.defaults = defaults
        self.key = key
        self.maxCount = max(1, maxCount)
    }

    public func add(_ url: URL) {
        let standardized = url.standardizedFileURL
        guard standardized.isFileURL else { return }
        let path = standardized.path
        lock.lock()
        defer { lock.unlock() }
        var paths = loadPathsLocked()
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        if paths.count > maxCount {
            paths = Array(paths.prefix(maxCount))
        }
        defaults.set(paths, forKey: key)
    }

    public func remove(_ url: URL) {
        let path = url.standardizedFileURL.path
        lock.lock()
        defer { lock.unlock() }
        var paths = loadPathsLocked()
        paths.removeAll { $0 == path }
        defaults.set(paths, forKey: key)
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        defaults.removeObject(forKey: key)
    }

    /// Returns existing recent files in MRU order. Automatically prunes paths that no longer exist on disk when `pruneMissing` is true.
    public func entries(pruneMissing: Bool = false) -> [RecentFileEntry] {
        lock.lock()
        let rawPaths = loadPathsLocked()
        let fm = FileManager.default
        let validPaths: [String]
        if pruneMissing {
            validPaths = rawPaths.filter { fm.fileExists(atPath: $0) }
            if validPaths.count != rawPaths.count {
                defaults.set(validPaths, forKey: key)
            }
        } else {
            validPaths = rawPaths
        }
        lock.unlock()

        let urls = validPaths.map { URL(fileURLWithPath: $0) }
        // Disambiguate duplicate filenames by appending their parent folder name (e.g. "notes.md — ClientA").
        var filenameCounts: [String: Int] = [:]
        for u in urls {
            filenameCounts[u.lastPathComponent, default: 0] += 1
        }
        return urls.map { u in
            let name = u.lastPathComponent
            let title: String
            if (filenameCounts[name] ?? 0) > 1 {
                let parent = u.deletingLastPathComponent().lastPathComponent
                title = parent.isEmpty ? name : "\(name) — \(parent)"
            } else {
                title = name
            }
            return RecentFileEntry(url: u, displayTitle: title, fullPath: u.path)
        }
    }

    private func loadPathsLocked() -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }
}

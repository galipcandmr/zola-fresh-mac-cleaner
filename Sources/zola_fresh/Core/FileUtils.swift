import Foundation
import AppKit

/// Shared, thread-safe filesystem helpers. All functions are synchronous; call them from a
/// background context (CleanerModule.scan() is already async / off the main thread).
enum FileUtils {
    static let fm = FileManager.default

    static func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }

    static func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    static func modificationDate(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// Allocated size on disk, recursive for folders. Symlinks are not followed.
    static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isSymbolicLinkKey]
        guard let rv = try? url.resourceValues(forKeys: keys) else { return 0 }
        if rv.isSymbolicLink == true { return 0 }
        if rv.isRegularFile == true {
            return Int64(rv.totalFileAllocatedSize ?? rv.fileAllocatedSize ?? 0)
        }
        guard let en = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [], errorHandler: { _, _ in true }) else { return 0 }
        var total: Int64 = 0
        for case let f as URL in en {
            guard let v = try? f.resourceValues(forKeys: keys), v.isRegularFile == true, v.isSymbolicLink != true else { continue }
            total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
        }
        return total
    }

    /// Direct children of a folder (including hidden files). Empty if missing/unreadable.
    static func children(of dir: URL) -> [URL] {
        (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: [])) ?? []
    }

    /// The folder/file itself as a single CleanItem (nil if missing or empty).
    static func item(_ url: URL, note: String? = nil) -> CleanItem? {
        guard exists(url) else { return nil }
        let s = size(of: url)
        guard s > 0 else { return nil }
        return CleanItem(url: url, size: s, modified: modificationDate(url), note: note)
    }

    /// Each direct child of `dir` as its own CleanItem (the folder itself is kept).
    /// - olderThanDays: only children whose modification date is older than N days.
    /// - excluding: child names to skip (exact match).
    /// - filter: optional extra predicate on the child URL.
    static func childItems(of dir: URL,
                           olderThanDays: Int? = nil,
                           excluding: Set<String> = [],
                           note: String? = nil,
                           filter: ((URL) -> Bool)? = nil) -> [CleanItem] {
        let cutoff = olderThanDays.map { Date().addingTimeInterval(-Double($0) * 86_400) }
        var out: [CleanItem] = []
        for child in children(of: dir) {
            let name = child.lastPathComponent
            if excluding.contains(name) || name == ".DS_Store" || name == ".localized" { continue }
            if let filter, !filter(child) { continue }
            let mod = modificationDate(child)
            if let cutoff, let mod, mod > cutoff { continue }
            let s = size(of: child)
            if s > 0 { out.append(CleanItem(url: child, size: s, modified: mod, note: note)) }
        }
        return out
    }

    /// Children of every subfolder matching a glob-ish rule, e.g. all versions under
    /// ~/Library/Caches/Adobe/After Effects/<version>/... Returns child dirs of `dir`.
    static func subdirectories(of dir: URL) -> [URL] {
        children(of: dir).filter { isDirectory($0) }
    }

    /// Recursively walk `root` and return URLs for which `match` returns true.
    /// When a directory matches it is returned and NOT descended into.
    /// Skips package contents (.app etc.), hidden folders if `skipHidden`, and
    /// system folders on the boot volume. `shouldCancel` is polled to allow aborting.
    static func find(in root: URL,
                     maxDepth: Int = 12,
                     skipHidden: Bool = true,
                     shouldCancel: () -> Bool = { false },
                     progress: ((URL) -> Void)? = nil,
                     match: (URL, Bool) -> Bool) -> [URL] {
        let skipNames: Set<String> = ["System", "Library", "private", "usr", "bin", "sbin", "cores", "dev", "Volumes", ".Spotlight-V100", ".fseventsd", ".Trashes", ".DocumentRevisions-V100", ".TemporaryItems", "node_modules", ".git"]
        var opts: FileManager.DirectoryEnumerationOptions = [.skipsPackageDescendants]
        if skipHidden { opts.insert(.skipsHiddenFiles) }
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: opts, errorHandler: { _, _ in true }) else { return [] }
        var results: [URL] = []
        var counter = 0
        for case let url as URL in en {
            if shouldCancel() { break }
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
            if isDir {
                if en.level > maxDepth { en.skipDescendants(); continue }
                // only skip system names at top level of the volume
                if en.level == 1 && skipNames.contains(url.lastPathComponent) && root.path == "/" { en.skipDescendants(); continue }
                if url.lastPathComponent == "node_modules" || url.lastPathComponent == ".git" { en.skipDescendants(); continue }
            }
            counter += 1
            if counter % 200 == 0 { progress?(url) }
            if match(url, isDir) {
                results.append(url)
                if isDir { en.skipDescendants() }
            }
        }
        return results
    }

    /// Delete: moves to Trash unless `permanently`. Throws on failure.
    static func protected(_ url: URL) -> Bool {
        let candidate=url.resolvingSymlinksInPath().standardizedFileURL.path
        let blocked=UserDefaults.standard.stringArray(forKey:"protectedPaths") ?? []
        return blocked.contains { path in
            path=="/" || candidate==path || candidate.hasPrefix(path+"/") || path.hasPrefix(candidate+"/")
        }
    }
    static func remove(_ url: URL, permanently: Bool) throws {
        guard !protected(url) else {throw Issue("Korumalı konum")}

        if permanently {
            try fm.removeItem(at: url)
        } else {
            try fm.trashItem(at: url, resultingItemURL: nil)
        }
    }

    static func isAppRunning(bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

/// Full Disk Access helper.
enum Permissions {
    /// True when the app has Full Disk Access. Opening the user's TCC database (or listing
    /// ~/Library/Safari) only succeeds with FDA; a denied open fails with EPERM.
    static var hasFullDiskAccess: Bool {
        let tccDB = URL.library("Application Support/com.apple.TCC/TCC.db").path
        let fd = open(tccDB, O_RDONLY)
        if fd >= 0 { close(fd); return true }
        if errno == ENOENT {
            // No TCC.db (unusual) — fall back to a protected folder.
            return (try? FileManager.default.contentsOfDirectory(atPath: URL.library("Safari").path)) != nil
        }
        return false
    }

    static func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}

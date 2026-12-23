import Foundation
import SwiftUI

enum CreativeJunkKind: String, CaseIterable, Identifiable {
    case premiereVideoPreviews, premiereAudioPreviews, premiereAutoSave, aeAutoSave
    case mediaCacheFiles, mediaCacheDB, aeDiskCache, peakAndCfa, resolveCache

    var id: String { rawValue }

    var title: String {
        switch self {
        case .premiereVideoPreviews: return "Premiere Video Önizlemeleri"
        case .premiereAudioPreviews: return "Premiere Ses Önizlemeleri"
        case .premiereAutoSave: return "Premiere Otomatik Kayıtlar (eski)"
        case .aeAutoSave: return "After Effects Otomatik Kayıtlar (eski)"
        case .mediaCacheFiles: return "Media Cache Dosyaları"
        case .mediaCacheDB: return "Media Cache Veritabanı"
        case .aeDiskCache: return "After Effects Disk Önbelleği"
        case .peakAndCfa: return "Peak / CFA Dosyaları"
        case .resolveCache: return "DaVinci Resolve CacheClip"
        }
    }

    var icon: String {
        switch self {
        case .premiereVideoPreviews: return "play.rectangle.on.rectangle"
        case .premiereAudioPreviews: return "waveform"
        case .premiereAutoSave, .aeAutoSave: return "clock.arrow.circlepath"
        case .mediaCacheFiles: return "film.stack"
        case .mediaCacheDB: return "cylinder.split.1x2"
        case .aeDiskCache: return "internaldrive"
        case .peakAndCfa: return "waveform.path"
        case .resolveCache: return "film"
        }
    }

    var detail: String {
        switch self {
        case .premiereVideoPreviews: return "Zaman çizelgesi render dosyaları. Silinirse yeniden render gerekir, proje bozulmaz."
        case .premiereAudioPreviews: return "Ses render önizlemeleri. Yeniden üretilir."
        case .premiereAutoSave: return "30 günden eski otomatik kayıt .prproj kopyaları."
        case .aeAutoSave: return "30 günden eski otomatik kayıt .aep kopyaları."
        case .mediaCacheFiles: return "Dışa taşınmış medya önbelleği (.cfa, .pek, .ims). Yeniden oluşturulur."
        case .mediaCacheDB: return "Medya önbelleği veritabanı. Yeniden dizinlenir."
        case .aeDiskCache: return "After Effects RAM önizleme disk önbelleği."
        case .peakAndCfa: return "Görüntülerin yanında kalan .cfa/.pek/.pkf/.ims yan dosyaları."
        case .resolveCache: return "DaVinci Resolve render/optimize önbelleği. Yeniden üretilir."
        }
    }

    var risk: RiskLevel {
        switch self {
        case .premiereAutoSave, .aeAutoSave: return .caution
        default: return .safe
        }
    }

    var defaultSelected: Bool { risk == .safe }
}

struct CreativeFinding: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let kind: CreativeJunkKind
    let size: Int64
    let modified: Date?
    let projectName: String?
    /// When non-empty, only these files are deleted (url is just their parent folder).
    var fileURLs: [URL] = []
    var isRecent: Bool = false

    var deleteURLs: [URL] { fileURLs.isEmpty ? [url] : fileURLs }
    var displayName: String { fileURLs.isEmpty ? url.lastPathComponent : "\(fileURLs.count) dosya" }
}

/// Thread-safe cancellation flag.
final class CreativeCancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func cancel() { lock.lock(); value = true; lock.unlock() }
}

/// Pure detection logic (no actor isolation) so it can run on a background thread.
enum CreativeJunkDetector {
    static let strayExts: Set<String> = ["cfa", "pek", "pkf", "ims"]
    static let projectExts: Set<String> = ["prproj", "aep", "aepx"]
    static let autoSaveDays = 30

    static func directoryKind(_ url: URL) -> CreativeJunkKind? {
        let name = url.lastPathComponent
        switch name {
        case "Adobe Premiere Pro Video Previews": return .premiereVideoPreviews
        case "Adobe Premiere Pro Audio Previews": return .premiereAudioPreviews
        case "Adobe Premiere Pro Auto-Save": return .premiereAutoSave
        case "Adobe After Effects Auto-Save": return .aeAutoSave
        case "Media Cache Files": return .mediaCacheFiles
        case "CacheClip": return .resolveCache
        case "Media Cache":
            // generic name: require real media cache DB content
            let hasDB = FileUtils.children(of: url).contains { $0.pathExtension.lowercased() == "mcdb" }
            return hasDB ? .mediaCacheDB : nil
        default:
            if name.hasPrefix("Disk Cache - ") || name.hasPrefix("Adobe After Effects Disk Cache") { return .aeDiskCache }
            return nil
        }
    }

    static func walk(root: URL, minAgeDays: Int, flag: CreativeCancelFlag,
                     progress: @escaping @Sendable (String) -> Void) -> [CreativeFinding] {
        var lastPublish = Date.distantPast
        let hits = FileUtils.find(in: root, maxDepth: 10, skipHidden: true,
                                  shouldCancel: { flag.isCancelled },
                                  progress: { url in
                                      let now = Date()
                                      if now.timeIntervalSince(lastPublish) > 0.12 {
                                          lastPublish = now
                                          progress(url.path)
                                      }
                                  },
                                  match: { url, isDir in
                                      if isDir { return directoryKind(url) != nil }
                                      return strayExts.contains(url.pathExtension.lowercased())
                                  })
        if flag.isCancelled { return [] }

        let recentCutoff: Date? = minAgeDays > 0 ? Date().addingTimeInterval(-Double(minAgeDays) * 86_400) : nil
        let autoSaveCutoff = Date().addingTimeInterval(-Double(autoSaveDays) * 86_400)
        var findings: [CreativeFinding] = []
        var strays: [URL: [URL]] = [:]

        for url in hits {
            if flag.isCancelled { return [] }
            if FileUtils.isDirectory(url) {
                guard let kind = directoryKind(url) else { continue }
                progress(url.path)
                let project = url.deletingLastPathComponent().lastPathComponent
                if kind == .premiereAutoSave || kind == .aeAutoSave {
                    // only old project copies, nothing else
                    var files: [URL] = []; var size: Int64 = 0; var newest: Date?
                    for f in FileUtils.children(of: url) {
                        guard projectExts.contains(f.pathExtension.lowercased()),
                              let m = FileUtils.modificationDate(f), m < autoSaveCutoff else { continue }
                        files.append(f); size += FileUtils.size(of: f)
                        if newest == nil || m > newest! { newest = m }
                    }
                    if !files.isEmpty && size > 0 {
                        findings.append(CreativeFinding(url: url, kind: kind, size: size, modified: newest,
                                                        projectName: project, fileURLs: files, isRecent: false))
                    }
                } else {
                    let size = FileUtils.size(of: url)
                    guard size > 0 else { continue }
                    let mod = FileUtils.modificationDate(url)
                    let recent = recentCutoff.map { c in mod.map { $0 > c } ?? false } ?? false
                    findings.append(CreativeFinding(url: url, kind: kind, size: size, modified: mod,
                                                    projectName: project, isRecent: recent))
                }
            } else {
                strays[url.deletingLastPathComponent(), default: []].append(url)
            }
        }

        for (parent, files) in strays {
            if flag.isCancelled { return [] }
            var size: Int64 = 0; var newest: Date?
            for f in files {
                size += FileUtils.size(of: f)
                if let m = FileUtils.modificationDate(f), newest == nil || m > newest! { newest = m }
            }
            guard size > 0 else { continue }
            let recent = recentCutoff.map { c in newest.map { $0 > c } ?? false } ?? false
            findings.append(CreativeFinding(url: parent, kind: .peakAndCfa, size: size, modified: newest,
                                            projectName: parent.lastPathComponent, fileURLs: files, isRecent: recent))
        }
        return findings.sorted { $0.size > $1.size }
    }
}

@MainActor
final class CreativeDriveScanner: ObservableObject {
    @Published private(set) var findings: [CreativeFinding] = []
    @Published private(set) var isScanning = false
    @Published private(set) var isDeleting = false
    @Published private(set) var currentPath = ""
    @Published private(set) var scannedVolume: String?
    @Published private(set) var scannedRoot: URL?
    @Published private(set) var hasScanned = false
    @Published var selection: Set<UUID> = []
    /// Result of the last deleteSelected(): (freed bytes, failures)
    @Published private(set) var lastResult: (freed: Int64, failures: Int)?

    private var flag: CreativeCancelFlag?
    private var task: Task<Void, Never>?

    var totalSize: Int64 { findings.reduce(0) { $0 + $1.size } }
    var selectedFindings: [CreativeFinding] { findings.filter { selection.contains($0.id) } }
    var selectedSize: Int64 { selectedFindings.reduce(0) { $0 + $1.size } }

    func size(of kind: CreativeJunkKind) -> Int64 {
        findings.filter { $0.kind == kind }.reduce(0) { $0 + $1.size }
    }

    func count(of kind: CreativeJunkKind) -> Int { findings.filter { $0.kind == kind }.count }

    func toggle(_ f: CreativeFinding) {
        if selection.contains(f.id) { selection.remove(f.id) } else { selection.insert(f.id) }
    }

    func setSelected(_ list: [CreativeFinding], _ on: Bool) {
        for f in list { if on { selection.insert(f.id) } else { selection.remove(f.id) } }
    }

    func scan(root: URL) {
        cancel()
        findings = []; selection = []; lastResult = nil
        scannedRoot = root
        scannedVolume = root.path == "/" ? "Macintosh HD" : (root.lastPathComponent.isEmpty ? root.path : root.lastPathComponent)
        currentPath = root.path
        isScanning = true; hasScanned = false

        let f = CreativeCancelFlag()
        flag = f
        let minAge = AppSettings.shared.creativeMinAgeDays
        let me = self
        task = Task.detached(priority: .userInitiated) {
            let result = CreativeJunkDetector.walk(root: root, minAgeDays: minAge, flag: f) { path in
                Task { @MainActor in
                    guard me.flag === f else { return }
                    me.currentPath = path
                }
            }
            await MainActor.run {
                guard me.flag === f else { return }
                if !f.isCancelled {
                    me.findings = result
                    me.selection = Set(result.filter { $0.kind.defaultSelected && !$0.isRecent }.map(\.id))
                    me.hasScanned = true
                }
                me.isScanning = false
                me.currentPath = ""
            }
        }
    }

    func cancel() {
        flag?.cancel()
        task?.cancel()
        task = nil
        if isScanning { isScanning = false; currentPath = "" }
    }

    func deleteSelected() async {
        let chosen = selectedFindings
        guard !chosen.isEmpty, !isDeleting else { return }
        isDeleting = true
        var urls: [URL] = []
        var sizes: [URL: Int64] = [:]
        for f in chosen {
            urls += f.deleteURLs
            if f.fileURLs.isEmpty { sizes[f.url] = f.size }
        }
        let (freed, fails) = await CleanEngine.shared.delete(urls: urls, sizes: sizes)
        let gone = Set(chosen.filter { f in f.deleteURLs.allSatisfy { !FileUtils.exists($0) } }.map(\.id))
        findings.removeAll { gone.contains($0.id) }
        selection.subtract(gone)
        lastResult = (freed, fails)
        isDeleting = false
    }
}

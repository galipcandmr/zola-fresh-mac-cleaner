import Foundation

/// Generic closure-backed cleaner module used by every Adobe / creative entry below.
struct CreativeModule: CleanerModule {
    let id: String
    let name: String
    let detail: String
    let icon: String
    let enabledByDefault: Bool
    let risk: RiskLevel
    let relatedBundleIDs: [String]
    let work: @Sendable () -> [CleanItem]

    var group: CleanerGroup { .creative }

    init(id: String, name: String, detail: String, icon: String,
         enabledByDefault: Bool = true, risk: RiskLevel = .safe,
         relatedBundleIDs: [String] = [],
         work: @escaping @Sendable () -> [CleanItem]) {
        self.id = id; self.name = name; self.detail = detail; self.icon = icon
        self.enabledByDefault = enabledByDefault; self.risk = risk
        self.relatedBundleIDs = relatedBundleIDs; self.work = work
    }

    func scan() async -> [CleanItem] {
        let w = work
        return await Task.detached(priority: .userInitiated) { w() }.value
    }
}

enum CreativeCleaners {
    // MARK: Bundle IDs (the engine only warns, so a best-effort list is fine)
    private static let premiereIDs = (22...28).map { "com.adobe.PremierePro.\($0)" } + ["com.adobe.PremierePro"]
    private static let aeIDs = ["com.adobe.AfterEffects", "com.adobe.AfterEffects.application"]
    private static let ameIDs = ["com.adobe.ame.application"] + (22...28).map { "com.adobe.ame.application.\($0)" }
    private static let auditionIDs = ["com.adobe.Audition"]
    private static let photoshopIDs = ["com.adobe.Photoshop"]

    // MARK: Locations
    private static var adobeSupport: URL { URL.library("Application Support/Adobe") }
    private static var adobeCommon: URL { adobeSupport.appendingPathComponent("Common") }
    private static var caches: URL { URL.library("Caches") }
    private static var adobeCaches: URL { caches.appendingPathComponent("Adobe") }
    private static var logs: URL { URL.library("Logs") }

    private static func exists(_ url: URL) -> Bool { FileUtils.exists(url) }

    /// Children of every version subfolder: <base>/<ver>/*
    private static func versionChildren(_ base: URL, olderThanDays: Int? = nil, note: String? = nil) -> [CleanItem] {
        var out: [CleanItem] = []
        for ver in FileUtils.subdirectories(of: base) {
            out += FileUtils.childItems(of: ver, olderThanDays: olderThanDays,
                                        note: note ?? "Sürüm \(ver.lastPathComponent)")
        }
        return out
    }

    private static let projectExts: Set<String> = ["prproj", "aep", "aepx"]

    /// Old project auto-save files (never anything else) inside folders with the given name.
    private static func oldAutoSaves(in roots: [URL], folderName: String, days: Int, maxDepth: Int) -> [CleanItem] {
        let cutoff = Date().addingTimeInterval(-Double(days) * 86_400)
        var folders: [URL] = []
        func walk(_ dir: URL, _ depth: Int) {
            guard depth <= maxDepth else { return }
            for sub in FileUtils.subdirectories(of: dir) {
                if sub.lastPathComponent == folderName { folders.append(sub) } else { walk(sub, depth + 1) }
            }
        }
        for r in roots where exists(r) { walk(r, 0) }
        var out: [CleanItem] = []
        for f in folders {
            for file in FileUtils.children(of: f) {
                guard projectExts.contains(file.pathExtension.lowercased()),
                      let mod = FileUtils.modificationDate(file), mod < cutoff else { continue }
                let s = FileUtils.size(of: file)
                if s > 0 { out.append(CleanItem(url: file, size: s, modified: mod,
                                                note: "Proje: \(f.deletingLastPathComponent().lastPathComponent)")) }
            }
        }
        return out
    }

    static var all: [CleanerModule] {
        let home = URL.home
        var mods: [CleanerModule] = []

        // Media Cache Files (shared by Premiere, AE, AME, Audition) - always listed
        mods.append(CreativeModule(
            id: "adobe.mediaCacheFiles", name: "Media Cache Dosyaları",
            detail: "Premiere, After Effects, Media Encoder ve Audition'ın ortak önbelleği (.cfa, .pek, .ims). Gerektiğinde yeniden oluşturulur.",
            icon: "film.stack",
            relatedBundleIDs: premiereIDs + aeIDs + ameIDs + auditionIDs,
            work: { FileUtils.childItems(of: adobeCommon.appendingPathComponent("Media Cache Files")) }))

        mods.append(CreativeModule(
            id: "adobe.mediaCacheDB", name: "Media Cache Veritabanı",
            detail: "Medya önbelleği dizin veritabanı. Silinirse Adobe uygulamaları yeniden dizinler.",
            icon: "cylinder.split.1x2",
            relatedBundleIDs: premiereIDs + aeIDs + ameIDs + auditionIDs,
            work: { FileUtils.childItems(of: adobeCommon.appendingPathComponent("Media Cache")) }))

        if exists(adobeCommon.appendingPathComponent("Peak Files")) {
            mods.append(CreativeModule(
                id: "adobe.peakFiles", name: "Ses Peak Dosyaları",
                detail: "Ses dalga formu önizleme dosyaları (.pek, .pkf). Otomatik yeniden üretilir.",
                icon: "waveform",
                relatedBundleIDs: premiereIDs + aeIDs + auditionIDs,
                work: {
                    FileUtils.childItems(of: adobeCommon.appendingPathComponent("Peak Files")) { u in
                        ["pek", "pkf"].contains(u.pathExtension.lowercased())
                    }
                }))
        }

        // After Effects disk cache
        let aeCache = adobeCaches.appendingPathComponent("After Effects")
        if exists(aeCache) {
            mods.append(CreativeModule(
                id: "adobe.aeDiskCache", name: "After Effects Disk Önbelleği",
                detail: "RAM önizleme için diske yazılan 'Disk Cache' klasörleri. Genellikle onlarca GB tutar.",
                icon: "internaldrive",
                relatedBundleIDs: aeIDs,
                work: { versionChildren(aeCache) }))
        }

        // Adobe logs (older than 7 days)
        let adobeLogs = logs.appendingPathComponent("Adobe")
        if exists(adobeLogs) {
            mods.append(CreativeModule(
                id: "adobe.logs", name: "Adobe Günlükleri",
                detail: "7 günden eski Adobe günlük (log) dosyaları.",
                icon: "doc.text",
                work: {
                    var out = FileUtils.childItems(of: adobeLogs, olderThanDays: 7)
                    // nested e.g. Logs/Adobe/After Effects/<ver>
                    out = out.flatMap { item -> [CleanItem] in
                        guard FileUtils.isDirectory(item.url) else { return [item] }
                        let inner = FileUtils.childItems(of: item.url, olderThanDays: 7)
                        return inner.isEmpty ? [item] : inner
                    }
                    return out
                }))
        }

        // Premiere auto-saves (old only)
        let prDocs = home.appendingPathComponent("Documents/Adobe/Premiere Pro")
        if exists(prDocs) {
            mods.append(CreativeModule(
                id: "adobe.premiereAutoSave", name: "Premiere Otomatik Kayıtlar (eski)",
                detail: "30 günden eski .prproj otomatik kayıt kopyaları. Asıl proje dosyalarına dokunulmaz.",
                icon: "clock.arrow.circlepath",
                enabledByDefault: false, risk: .caution,
                relatedBundleIDs: premiereIDs,
                work: { oldAutoSaves(in: [prDocs], folderName: "Adobe Premiere Pro Auto-Save", days: 30, maxDepth: 4) }))
        }

        // AE auto-saves (old only)
        let docsAdobe = home.appendingPathComponent("Documents/Adobe")
        let aeDocRoots: [URL] = FileUtils.subdirectories(of: docsAdobe).filter { $0.lastPathComponent.hasPrefix("After Effects") }
        if !aeDocRoots.isEmpty {
            mods.append(CreativeModule(
                id: "adobe.aeAutoSave", name: "After Effects Otomatik Kayıtlar (eski)",
                detail: "30 günden eski .aep otomatik kayıt kopyaları. Asıl proje dosyalarına dokunulmaz.",
                icon: "clock.arrow.circlepath",
                enabledByDefault: false, risk: .caution,
                relatedBundleIDs: aeIDs,
                work: { oldAutoSaves(in: aeDocRoots, folderName: "Adobe After Effects Auto-Save", days: 30, maxDepth: 4) }))
        }

        // Photoshop temp + caches
        mods.append(CreativeModule(
            id: "adobe.photoshopTemp", name: "Photoshop Geçici/Scratch Dosyaları",
            detail: "Kapanışta kalan 'Photoshop Temp' dosyaları ve Photoshop önbellekleri. Photoshop açıksa geçici dosyalar atlanır.",
            icon: "paintbrush.pointed",
            relatedBundleIDs: photoshopIDs,
            work: {
                var out: [CleanItem] = []
                if !FileUtils.isAppRunning(bundleID: "com.adobe.Photoshop") {
                    let tmp = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
                    var dirs = [tmp]
                    // sibling "T" folders of the per-user var/folders tree
                    let parent = tmp.deletingLastPathComponent()
                    let t = parent.appendingPathComponent("T", isDirectory: true)
                    if t.standardizedFileURL.path != tmp.standardizedFileURL.path, exists(t) { dirs.append(t) }
                    for d in dirs {
                        out += FileUtils.childItems(of: d) { $0.lastPathComponent.hasPrefix("Photoshop Temp") }
                    }
                }
                for d in FileUtils.subdirectories(of: adobeCaches) where d.lastPathComponent.hasPrefix("Adobe Photoshop") {
                    out += FileUtils.childItems(of: d, note: d.lastPathComponent)
                }
                return out
            }))

        // Media Encoder
        let ameCache = adobeCaches.appendingPathComponent("Adobe Media Encoder")
        let ameLogRoot = adobeSupport.appendingPathComponent("Adobe Media Encoder")
        if exists(ameCache) || exists(ameLogRoot) {
            mods.append(CreativeModule(
                id: "adobe.mediaEncoderCache", name: "Media Encoder Önbelleği ve Günlükleri",
                detail: "Media Encoder önbellekleri ve 7 günden eski günlükleri.",
                icon: "square.and.arrow.up.on.square",
                relatedBundleIDs: ameIDs,
                work: {
                    var out = versionChildren(ameCache)
                    for ver in FileUtils.subdirectories(of: ameLogRoot) {
                        let logDir = ver.appendingPathComponent("Logs")
                        out += FileUtils.childItems(of: logDir, olderThanDays: 7, note: "Günlük \(ver.lastPathComponent)")
                    }
                    return out
                }))
        }

        // Camera Raw
        mods.append(CreativeModule(
            id: "adobe.cameraRawCache", name: "Camera Raw Önbelleği",
            detail: "Camera Raw'ın önizleme ve ham işleme önbelleği.",
            icon: "camera.aperture",
            relatedBundleIDs: photoshopIDs + ["com.adobe.bridge14", "com.adobe.bridge15"],
            work: {
                FileUtils.children(of: caches)
                    .filter { $0.lastPathComponent.hasPrefix("Adobe Camera Raw") }
                    .flatMap { FileUtils.childItems(of: $0, note: $0.lastPathComponent) }
            }))

        // Other Adobe caches (excluding what is covered above)
        mods.append(CreativeModule(
            id: "adobe.generalCaches", name: "Diğer Adobe Önbellekleri",
            detail: "Creative Cloud ve diğer Adobe uygulamalarının önbellek ve günlükleri.",
            icon: "cloud",
            relatedBundleIDs: ["com.adobe.acc.AdobeCreativeCloud"],
            work: {
                var out: [CleanItem] = []
                let covered: Set<String> = ["After Effects", "Adobe Media Encoder"]
                out += FileUtils.childItems(of: adobeCaches) { u in
                    let n = u.lastPathComponent
                    return !covered.contains(n) && !n.hasPrefix("Adobe Photoshop")
                }
                out += FileUtils.children(of: caches).filter { $0.lastPathComponent.lowercased().hasPrefix("com.adobe.") }
                    .compactMap { FileUtils.item($0) }
                out += FileUtils.childItems(of: logs.appendingPathComponent("CreativeCloud"))
                out += FileUtils.children(of: logs).filter {
                    let n = $0.lastPathComponent.lowercased()
                    return n.hasPrefix("adobe") && n != "adobe" || n.hasPrefix("com.adobe.")
                }.compactMap { FileUtils.item($0) }
                return out
            }))

        // Team Projects cache
        let teamCache = adobeCommon.appendingPathComponent("Team Projects Cache")
        if exists(teamCache) {
            mods.append(CreativeModule(
                id: "adobe.teamProjectsCache", name: "Team Projects Önbelleği",
                detail: "Team Projects yerel önbelleği. Senkronize edilmemiş değişiklikler varsa kaybolabilir.",
                icon: "person.2",
                enabledByDefault: false, risk: .caution,
                relatedBundleIDs: premiereIDs + aeIDs,
                work: { FileUtils.childItems(of: teamCache) }))
        }

        // DaVinci Resolve (only if present)
        let resolveClip = home.appendingPathComponent("Movies/CacheClip")
        let resolveCache = caches.appendingPathComponent("com.blackmagic-design.DaVinciResolve")
        if exists(resolveClip) || exists(resolveCache) {
            mods.append(CreativeModule(
                id: "resolve.cache", name: "DaVinci Resolve Önbelleği",
                detail: "CacheClip (render/optimize edilmiş medya) ve uygulama önbelleği. Resolve yeniden üretir.",
                icon: "film",
                relatedBundleIDs: ["com.blackmagic-design.DaVinciResolve"],
                work: {
                    var out = FileUtils.childItems(of: resolveClip)
                    out += FileUtils.childItems(of: resolveCache)
                    return out
                }))
        }

        return mods
    }
}

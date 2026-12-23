import Foundation

/// Generic path-based cleaner module: fixed metadata plus a synchronous scanner closure.
/// Shared by SystemCleaners and DeveloperCleaners.
struct SystemPathModule: CleanerModule {
    let id: String
    let name: String
    let detail: String
    let icon: String
    var group: CleanerGroup = .system
    var enabledByDefault: Bool = true
    var risk: RiskLevel = .safe
    var relatedBundleIDs: [String] = []
    let scanner: @Sendable () -> [CleanItem]

    func scan() async -> [CleanItem] { scanner() }

    /// Wraps a single path as one item (empty if missing or zero-sized).
    static func single(_ url: URL) -> [CleanItem] {
        FileUtils.item(url).map { [$0] } ?? []
    }
}

enum SystemCleaners {
    /// Cache folders owned by other modules (browsers, apps, developer tools).
    private static let cacheSkipPrefixes: [String] = [
        "Claude", "claude-", "com.anthropic.", "Codex", "com.openai.codex", "Antigravity", "com.google.antigravity",
        "com.apple.Safari", "Google", "com.google.Chrome", "Firefox", "org.mozilla",
        "com.microsoft.edgemac", "BraveSoftware", "company.thebrowser.Browser",
        "Adobe", "com.adobe", "com.apple.dt.Xcode", "Homebrew", "CloudKit", "com.apple.bird",
        "com.spotify.client", "com.tinyspeck.slackmacgap", "com.hnc.Discord",
        "pip", "Yarn", "node-gyp", "JetBrains"
    ]
    private static let cacheSkipNames: Set<String> = [
        "com.apple.HomeKit", "com.apple.containermanagerd", "FamilyCircle"
    ]

    /// Items in the user's Trash (~/.Trash) and in every mounted external volume's
    /// /Volumes/<X>/.Trashes/<uid>. Reading ~/.Trash requires Full Disk Access.
    static func trashItems() -> [CleanItem] {
        var items = FileUtils.childItems(of: URL.home.appendingPathComponent(".Trash"), note: "Mac")
        let uid = getuid()
        for v in VolumeInfo.mounted() where !v.isBoot {
            let t = v.url.appendingPathComponent(".Trashes/\(uid)")
            items += FileUtils.childItems(of: t, note: v.name)
        }
        return items
    }

    static var all: [CleanerModule] {
        [
            SystemPathModule(
                id: "system.userCaches",
                name: "Kullanıcı Önbellekleri",
                detail: "Uygulamaların ~/Library/Caches klasöründeki önbellek dosyaları",
                icon: "internaldrive",
                scanner: {
                    FileUtils.childItems(of: URL.library("Caches"), filter: { url in
                        let n = url.lastPathComponent
                        return !SystemCleaners.cacheSkipPrefixes.contains { n.hasPrefix($0) }
                            && !SystemCleaners.cacheSkipNames.contains(n)
                    })
                }
            ),
            SystemPathModule(
                id: "system.logs",
                name: "Kullanıcı Logları",
                detail: "~/Library/Logs içindeki uygulama günlük dosyaları",
                icon: "doc.text",
                scanner: {
                    FileUtils.childItems(of: URL.library("Logs"), excluding: ["DiagnosticReports", "Claude", "Antigravity", "com.openai.codex", "Codex"])
                }
            ),
            SystemPathModule(
                id: "system.crashReports",
                name: "Çökme Raporları",
                detail: "Uygulama çökme ve tanı raporları",
                icon: "exclamationmark.triangle",
                scanner: {
                    FileUtils.childItems(of: URL.library("Logs/DiagnosticReports"))
                }
            ),
            SystemPathModule(
                id: "system.tempFiles",
                name: "Geçici Dosyalar",
                detail: "3 günden eski geçici sistem dosyaları",
                icon: "hourglass",
                scanner: {
                    FileUtils.childItems(of: URL(fileURLWithPath: NSTemporaryDirectory()), olderThanDays: 3)
                }
            ),
            SystemPathModule(
                id: "system.downloadsInstallers",
                name: "İndirilen Kurulum Dosyaları",
                detail: "14 günden eski .dmg, .pkg, .mpkg, .iso ve .xip dosyaları (Dosyalar klasöründe)",
                icon: "shippingbox",
                enabledByDefault: false,
                risk: .caution,
                scanner: {
                    let exts: Set<String> = ["dmg", "pkg", "mpkg", "iso", "xip"]
                    return FileUtils.childItems(of: URL.home.appendingPathComponent("Downloads"),
                                                olderThanDays: 14,
                                                filter: { exts.contains($0.pathExtension.lowercased()) })
                }
            ),
            SystemPathModule(
                id: "system.mailDownloads",
                name: "Mail Ekleri (indirilmiş)",
                detail: "Mail uygulamasının indirdiği ek dosyaları",
                icon: "envelope",
                enabledByDefault: false,
                risk: .caution,
                scanner: {
                    FileUtils.childItems(of: URL.home.appendingPathComponent(
                        "Library/Containers/com.apple.mail/Data/Library/Mail Downloads"))
                }
            ),
            SystemPathModule(
                id: "system.iosBackups",
                name: "Eski iPhone/iPad Yedekleri",
                detail: "Finder ile alınmış iPhone ve iPad yedekleri",
                icon: "iphone",
                enabledByDefault: false,
                risk: .caution,
                scanner: {
                    FileUtils.childItems(of: URL.library("Application Support/MobileSync/Backup"))
                }
            ),
            SystemPathModule(
                id: "system.iosUpdates",
                name: "iOS Yazılım Güncellemeleri",
                detail: "İndirilmiş iPhone ve iPad yazılım güncelleme (.ipsw) dosyaları",
                icon: "arrow.down.circle",
                scanner: {
                    let dirs = [URL.library("iTunes/iPhone Software Updates"),
                                URL.library("iTunes/iPad Software Updates")]
                    return dirs.flatMap { dir in
                        FileUtils.childItems(of: dir, filter: { $0.pathExtension.lowercased() == "ipsw" })
                    }
                }
            ),
            SystemPathModule(
                id: "system.quicklook",
                name: "QuickLook Küçük Resimleri",
                detail: "Finder önizleme küçük resim önbelleği",
                icon: "photo",
                scanner: {
                    SystemPathModule.single(URL.library("Caches/com.apple.QuickLook.thumbnailcache"))
                }
            ),
            SystemPathModule(
                id: "system.savedState",
                name: "Kayıtlı Uygulama Durumları",
                detail: "Uygulamaların kapanırken kaydettiği pencere durumları",
                icon: "macwindow",
                enabledByDefault: false,
                scanner: {
                    FileUtils.childItems(of: URL.library("Saved Application State"))
                }
            ),
        ]
    }
}

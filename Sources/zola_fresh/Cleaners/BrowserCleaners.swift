import Foundation

/// One checkbox row in the Browsers group. The locations are resolved inside `locate`,
/// so constructing a module is cheap and all disk work happens in `scan()`.
struct BrowserModule: CleanerModule {
    let id: String
    let name: String
    let detail: String
    let icon: String
    let enabledByDefault: Bool
    let risk: RiskLevel
    let relatedBundleIDs: [String]
    private let locate: @Sendable () -> [CleanItem]

    var group: CleanerGroup { .browsers }

    init(id: String,
         name: String,
         detail: String,
         icon: String,
         enabledByDefault: Bool = true,
         risk: RiskLevel = .safe,
         relatedBundleIDs: [String] = [],
         locate: @escaping @Sendable () -> [CleanItem]) {
        self.id = id
        self.name = name
        self.detail = detail
        self.icon = icon
        self.enabledByDefault = enabledByDefault
        self.risk = risk
        self.relatedBundleIDs = relatedBundleIDs
        self.locate = locate
    }

    func scan() async -> [CleanItem] {
        let locate = self.locate
        return await Task.detached(priority: .utility) { locate() }.value
    }
}

/// Browser cleaner modules (Safari, Chromium family, Firefox).
enum BrowserCleaners {

    static var all: [CleanerModule] {
        var list: [CleanerModule] = safariModules()
        for browser in chromiumBrowsers where FileUtils.exists(browser.support) || FileUtils.exists(browser.cache) {
            list.append(contentsOf: chromiumModules(browser))
        }
        if FileUtils.exists(firefoxSupport) || FileUtils.exists(firefoxCache) {
            list.append(contentsOf: firefoxModules())
        }
        return list
    }

    // MARK: - Safari

    private static func safariModules() -> [CleanerModule] {
        let bundle = "com.apple.Safari"
        let cacheDirs = [
            URL.library("Caches/com.apple.Safari"),
            URL.library("Containers/com.apple.Safari/Data/Library/Caches")
        ]
        let historyFiles = ["History.db", "History.db-wal", "History.db-shm"].map { URL.library("Safari/\($0)") }
        let cookieFiles = [
            URL.library("Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies"),
            URL.library("Cookies/Cookies.binarycookies")
        ]

        return [
            BrowserModule(
                id: "browser.safari.cache",
                name: "Safari: Önbellek",
                detail: "Safari önbellek dosyaları. Sayfalar yeniden yüklendiğinde otomatik oluşturulur.",
                icon: "safari",
                relatedBundleIDs: [bundle],
                locate: { BrowserCleaners.items(cacheDirs) }
            ),
            BrowserModule(
                id: "browser.safari.history",
                name: "Safari: Geçmiş",
                detail: "Safari gezinme geçmişi (History.db). Geri alınamaz; Safari kapalıyken temizleyin.",
                icon: "clock.arrow.circlepath",
                enabledByDefault: false,
                risk: .caution,
                relatedBundleIDs: [bundle],
                locate: { BrowserCleaners.items(historyFiles) }
            ),
            BrowserModule(
                id: "browser.safari.cookies",
                name: "Safari: Çerezler",
                detail: "Safari çerezleri. Sitelerdeki oturumlar kapanır, yeniden giriş yapmanız gerekir.",
                icon: "lock.shield",
                enabledByDefault: false,
                risk: .caution,
                relatedBundleIDs: [bundle],
                locate: { BrowserCleaners.items(cookieFiles) }
            )
        ]
    }

    // MARK: - Chromium family

    private struct ChromiumBrowser: Sendable {
        let key: String
        let title: String
        let support: URL
        let cache: URL
        let bundleID: String
    }

    private static var chromiumBrowsers: [ChromiumBrowser] {
        [
            ChromiumBrowser(key: "chrome", title: "Chrome",
                            support: URL.library("Application Support/Google/Chrome"),
                            cache: URL.library("Caches/Google/Chrome"),
                            bundleID: "com.google.Chrome"),
            ChromiumBrowser(key: "edge", title: "Edge",
                            support: URL.library("Application Support/Microsoft Edge"),
                            cache: URL.library("Caches/Microsoft Edge"),
                            bundleID: "com.microsoft.edgemac"),
            ChromiumBrowser(key: "brave", title: "Brave",
                            support: URL.library("Application Support/BraveSoftware/Brave-Browser"),
                            cache: URL.library("Caches/BraveSoftware/Brave-Browser"),
                            bundleID: "com.brave.Browser"),
            ChromiumBrowser(key: "arc", title: "Arc",
                            support: URL.library("Application Support/Arc/User Data"),
                            cache: URL.library("Caches/company.thebrowser.Browser"),
                            bundleID: "company.thebrowser.Browser"),
            ChromiumBrowser(key: "opera", title: "Opera",
                            support: URL.library("Application Support/com.operasoftware.Opera"),
                            cache: URL.library("Caches/com.operasoftware.Opera"),
                            bundleID: "com.operasoftware.Opera"),
            ChromiumBrowser(key: "vivaldi", title: "Vivaldi",
                            support: URL.library("Application Support/Vivaldi"),
                            cache: URL.library("Caches/Vivaldi"),
                            bundleID: "com.vivaldi.Vivaldi")
        ]
    }

    private static func chromiumModules(_ b: ChromiumBrowser) -> [CleanerModule] {
        [
            BrowserModule(
                id: "browser.\(b.key).cache",
                name: "\(b.title): Önbellek",
                detail: "\(b.title) önbelleği, kod ve GPU önbelleği, service worker önbelleği (tüm profiller). Otomatik yeniden oluşturulur.",
                icon: "globe",
                relatedBundleIDs: [b.bundleID],
                locate: { BrowserCleaners.chromiumCacheItems(support: b.support, cache: b.cache) }
            ),
            BrowserModule(
                id: "browser.\(b.key).history",
                name: "\(b.title): Geçmiş",
                detail: "\(b.title) gezinme geçmişi, ziyaret edilen bağlantılar ve en çok ziyaret edilen siteler (tüm profiller).",
                icon: "clock.arrow.circlepath",
                enabledByDefault: false,
                risk: .caution,
                relatedBundleIDs: [b.bundleID],
                locate: { BrowserCleaners.chromiumHistoryItems(support: b.support) }
            ),
            BrowserModule(
                id: "browser.\(b.key).cookies",
                name: "\(b.title): Çerezler",
                detail: "\(b.title) çerezleri (tüm profiller). Sitelerdeki oturumlar kapanır, yeniden giriş yapmanız gerekir.",
                icon: "lock.shield",
                enabledByDefault: false,
                risk: .caution,
                relatedBundleIDs: [b.bundleID],
                locate: { BrowserCleaners.chromiumCookieItems(support: b.support) }
            )
        ]
    }

    private static let chromiumCacheSubfolders = [
        "Cache", "Code Cache", "GPUCache", "Service Worker/CacheStorage"
    ]

    /// Browser profiles: "Default" and every "Profile N" folder under the support dir.
    private static func chromiumProfiles(_ support: URL) -> [URL] {
        FileUtils.children(of: support).filter { url in
            let n = url.lastPathComponent
            return (n == "Default" || n.hasPrefix("Profile ")) && FileUtils.isDirectory(url)
        }
    }

    static func chromiumCacheItems(support: URL, cache: URL) -> [CleanItem] {
        var out = FileUtils.childItems(of: cache)
        for profile in chromiumProfiles(support) {
            let note = "Profil: \(profile.lastPathComponent)"
            let targets = chromiumCacheSubfolders.map { profile.appendingPathComponent($0) }
            out.append(contentsOf: items(targets, note: note))
        }
        return dedupe(out)
    }

    static func chromiumHistoryItems(support: URL) -> [CleanItem] {
        var out: [CleanItem] = []
        for profile in chromiumProfiles(support) {
            let targets = ["History", "History-journal", "Visited Links", "Top Sites"]
                .map { profile.appendingPathComponent($0) }
            out.append(contentsOf: items(targets, note: "Profil: \(profile.lastPathComponent)"))
        }
        return out
    }

    static func chromiumCookieItems(support: URL) -> [CleanItem] {
        var out: [CleanItem] = []
        for profile in chromiumProfiles(support) {
            let targets = ["Cookies", "Cookies-journal", "Network/Cookies"]
                .map { profile.appendingPathComponent($0) }
            out.append(contentsOf: items(targets, note: "Profil: \(profile.lastPathComponent)"))
        }
        return out
    }

    // MARK: - Firefox

    private static var firefoxSupport: URL { URL.library("Application Support/Firefox") }
    private static var firefoxCache: URL { URL.library("Caches/Firefox") }

    private static func firefoxModules() -> [CleanerModule] {
        let bundle = "org.mozilla.firefox"
        let cacheRoot = URL.library("Caches/Firefox/Profiles")
        let profilesRoot = URL.library("Application Support/Firefox/Profiles")

        return [
            BrowserModule(
                id: "browser.firefox.cache",
                name: "Firefox: Önbellek",
                detail: "Firefox önbellek dosyaları (her profil için). Otomatik yeniden oluşturulur.",
                icon: "flame",
                relatedBundleIDs: [bundle],
                locate: { BrowserCleaners.firefoxCacheItems(root: cacheRoot) }
            ),
            BrowserModule(
                id: "browser.firefox.history",
                name: "Firefox: Geçmiş",
                detail: "Firefox gezinme geçmişi (places.sqlite). UYARI: Bu dosya yer imlerini de içerir, onlar da silinir.",
                icon: "clock.arrow.circlepath",
                enabledByDefault: false,
                risk: .caution,
                relatedBundleIDs: [bundle],
                locate: { BrowserCleaners.firefoxProfileFiles(root: profilesRoot, file: "places.sqlite") }
            ),
            BrowserModule(
                id: "browser.firefox.cookies",
                name: "Firefox: Çerezler",
                detail: "Firefox çerezleri (cookies.sqlite, her profil için). Sitelerdeki oturumlar kapanır.",
                icon: "lock.shield",
                enabledByDefault: false,
                risk: .caution,
                relatedBundleIDs: [bundle],
                locate: { BrowserCleaners.firefoxProfileFiles(root: profilesRoot, file: "cookies.sqlite") }
            )
        ]
    }

    static func firefoxCacheItems(root: URL) -> [CleanItem] {
        var out: [CleanItem] = []
        for profile in FileUtils.subdirectories(of: root) {
            out.append(contentsOf: FileUtils.childItems(of: profile, note: "Profil: \(profile.lastPathComponent)"))
        }
        return out
    }

    static func firefoxProfileFiles(root: URL, file: String) -> [CleanItem] {
        var out: [CleanItem] = []
        for profile in FileUtils.subdirectories(of: root) {
            let target = profile.appendingPathComponent(file)
            out.append(contentsOf: items([target], note: "Profil: \(profile.lastPathComponent)"))
        }
        return out
    }

    // MARK: - Helpers

    private static func items(_ urls: [URL], note: String? = nil) -> [CleanItem] {
        urls.compactMap { FileUtils.item($0, note: note) }
    }

    /// Removes duplicate paths and entries that live inside another entry (e.g. a
    /// "Default" folder and its own "Cache" subfolder), so sizes are not counted twice.
    private static func dedupe(_ items: [CleanItem]) -> [CleanItem] {
        var seen = Set<String>()
        let unique = items.filter { seen.insert($0.url.path).inserted }
        let paths = unique.map { $0.url.path }
        return unique.enumerated().compactMap { (i, item) -> CleanItem? in
            let nested = paths.indices.contains { j in j != i && paths[i].hasPrefix(paths[j] + "/") }
            return nested ? nil : item
        }
    }
}

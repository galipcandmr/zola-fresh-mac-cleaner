import Foundation

/// A cache-only cleaner row for one application. `paths` are whole folders; each existing
/// folder is returned as one CleanItem. Construction is cheap, disk work happens in `scan()`.
struct AppCacheModule: CleanerModule {
    let id: String
    let name: String
    let detail: String
    let icon: String
    let paths: [URL]
    let enabledByDefault: Bool
    let risk: RiskLevel
    let relatedBundleIDs: [String]

    var group: CleanerGroup { .apps }

    /// True if at least one of the module's folders exists on this Mac.
    var isInstalled: Bool { paths.contains { FileUtils.exists($0) } }

    init(id: String,
         name: String,
         detail: String,
         icon: String,
         paths: [URL],
         enabledByDefault: Bool = true,
         risk: RiskLevel = .safe,
         relatedBundleIDs: [String] = []) {
        self.id = id
        self.name = name
        self.detail = detail
        self.icon = icon
        self.paths = paths
        self.enabledByDefault = enabledByDefault
        self.risk = risk
        self.relatedBundleIDs = relatedBundleIDs
    }

    func scan() async -> [CleanItem] {
        let paths = self.paths
        return await Task.detached(priority: .utility) {
            paths.compactMap { FileUtils.item($0) }
        }.value
    }
}

/// Cache cleaners for popular non-browser applications. Only apps whose folders exist are listed.
enum AppCleaners {

    static var all: [CleanerModule] {
        let installed: [CleanerModule] = modules().filter { $0.isInstalled }
        return installed
    }

    private static func modules() -> [AppCacheModule] {
        [
            AppCacheModule(
                id: "apps.spotify",
                name: "Spotify",
                detail: "Spotify önbelleği ve çevrimdışı şarkı önbelleği (PersistentCache). Yeniden indirilebilir.",
                icon: "music.note",
                paths: [
                    URL.library("Caches/com.spotify.client"),
                    URL.library("Application Support/Spotify/PersistentCache")
                ],
                relatedBundleIDs: ["com.spotify.client"]
            ),
            AppCacheModule(
                id: "apps.slack",
                name: "Slack",
                detail: "Slack önbellek ve service worker dosyaları.",
                icon: "message",
                paths: [
                    URL.library("Containers/com.tinyspeck.slackmacgap/Data/Library/Application Support/Slack/Cache"),
                    URL.library("Containers/com.tinyspeck.slackmacgap/Data/Library/Application Support/Slack/Service Worker/CacheStorage"),
                    URL.library("Application Support/Slack/Cache"),
                    URL.library("Caches/com.tinyspeck.slackmacgap")
                ],
                relatedBundleIDs: ["com.tinyspeck.slackmacgap"]
            ),
            AppCacheModule(
                id: "apps.discord",
                name: "Discord",
                detail: "Discord önbellek, kod önbelleği ve GPU önbelleği.",
                icon: "bubble.left.and.bubble.right",
                paths: [
                    URL.library("Application Support/discord/Cache"),
                    URL.library("Application Support/discord/Code Cache"),
                    URL.library("Application Support/discord/GPUCache")
                ],
                relatedBundleIDs: ["com.hnc.Discord"]
            ),
            AppCacheModule(
                id: "apps.teams",
                name: "Microsoft Teams",
                detail: "Teams önbellek dosyaları.",
                icon: "person.2",
                paths: [
                    URL.library("Containers/com.microsoft.teams2/Data/Library/Caches"),
                    URL.library("Application Support/Microsoft/Teams/Cache")
                ],
                relatedBundleIDs: ["com.microsoft.teams2"]
            ),
            AppCacheModule(
                id: "apps.zoom",
                name: "Zoom",
                detail: "Zoom önbellek ve günlük (log) dosyaları.",
                icon: "video",
                paths: [
                    URL.library("Caches/us.zoom.xos"),
                    URL.library("Logs/zoom.us")
                ],
                relatedBundleIDs: ["us.zoom.xos"]
            ),
            AppCacheModule(
                id: "apps.whatsapp",
                name: "WhatsApp",
                detail: "WhatsApp Masaüstü önbellek dosyaları.",
                icon: "phone.bubble.left",
                paths: [
                    URL.library("Containers/net.whatsapp.WhatsApp/Data/Library/Caches")
                ],
                relatedBundleIDs: ["net.whatsapp.WhatsApp"]
            ),
            AppCacheModule(
                id: "apps.telegram",
                name: "Telegram",
                detail: "Telegram önbellek dosyaları.",
                icon: "paperplane",
                paths: [
                    URL.library("Caches/ru.keepcoder.Telegram")
                ],
                relatedBundleIDs: ["ru.keepcoder.Telegram"]
            ),
            AppCacheModule(
                id: "apps.vscode",
                name: "VS Code",
                detail: "VS Code önbellek, derleme verisi (CachedData), eklenti paketleri ve GPU önbelleği.",
                icon: "chevron.left.forwardslash.chevron.right",
                paths: [
                    URL.library("Application Support/Code/Cache"),
                    URL.library("Application Support/Code/CachedData"),
                    URL.library("Application Support/Code/CachedExtensionVSIXs"),
                    URL.library("Application Support/Code/Code Cache"),
                    URL.library("Application Support/Code/GPUCache")
                ],
                relatedBundleIDs: ["com.microsoft.VSCode"]
            ),
            AppCacheModule(
                id: "apps.steam",
                name: "Steam",
                detail: "Steam uygulama önbelleği (appcache) ve günlük dosyaları. Oyun dosyalarına dokunmaz.",
                icon: "gamecontroller",
                paths: [
                    URL.library("Application Support/Steam/appcache"),
                    URL.library("Application Support/Steam/logs")
                ],
                relatedBundleIDs: ["com.valvesoftware.steam"]
            ),
            AppCacheModule(
                id: "apps.figma",
                name: "Figma",
                detail: "Figma masaüstü uygulaması önbelleği.",
                icon: "pencil.and.outline",
                paths: [
                    URL.library("Caches/com.figma.Desktop")
                ],
                relatedBundleIDs: ["com.figma.Desktop"]
            ),
            AppCacheModule(
                id: "apps.docker",
                name: "Docker",
                detail: "Docker günlük (log) dosyaları. Varsayılan olarak kapalı.",
                icon: "shippingbox",
                paths: [
                    URL.library("Containers/com.docker.docker/Data/log")
                ],
                enabledByDefault: false,
                relatedBundleIDs: ["com.docker.docker"]
            ),
            AppCacheModule(
                id: "apps.music",
                name: "Apple Müzik",
                detail: "Apple Müzik uygulaması önbelleği.",
                icon: "music.note.list",
                paths: [
                    URL.library("Caches/com.apple.Music")
                ],
                relatedBundleIDs: ["com.apple.Music"]
            ),
            AppCacheModule(
                id: "apps.tv",
                name: "Apple TV",
                detail: "Apple TV uygulaması önbelleği.",
                icon: "tv",
                paths: [
                    URL.library("Caches/com.apple.TV")
                ],
                relatedBundleIDs: ["com.apple.TV"]
            ),
            AppCacheModule(
                id: "apps.cloudkit",
                name: "iCloud (CloudKit) Önbelleği",
                detail: "iCloud CloudKit önbelleği. Varsayılan olarak kapalı; senkronizasyon geçici olarak yavaşlayabilir.",
                icon: "icloud",
                paths: [
                    URL.library("Caches/CloudKit")
                ],
                enabledByDefault: false,
                risk: .caution
            )
        ]
    }
}

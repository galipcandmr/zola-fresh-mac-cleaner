import Foundation
import SwiftUI

/// Sidebar groups for the "Temizlik" (cleaner) screens.
enum CleanerGroup: String, CaseIterable, Identifiable, Codable {
    case system      // macOS system junk
    case browsers    // Safari, Chrome, Firefox...
    case creative    // Adobe Premiere / After Effects / Photoshop / Media Encoder...
    case apps        // other apps (Spotify, Slack, Discord caches...)
    case developer   // Xcode, Homebrew, npm...

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "Sistem"
        case .browsers: return "Tarayıcılar"
        case .creative: return "Kurgu & Tasarım"
        case .apps: return "Uygulamalar"
        case .developer: return "Geliştirici"
        }
    }

    var icon: String {
        switch self {
        case .system: return "desktopcomputer"
        case .browsers: return "globe"
        case .creative: return "film.stack"
        case .apps: return "square.grid.2x2"
        case .developer: return "hammer"
        }
    }
}

enum RiskLevel: String, Codable {
    case safe      // regenerated automatically, nothing lost
    case caution   // user may lose something (history, cookies, old backups, auto-saves)
}

/// One deletable thing found by a scan (a file or a folder).
struct CleanItem: Identifiable, Hashable, Sendable {
    let id = UUID()
    let url: URL
    let size: Int64          // bytes on disk (allocated)
    let modified: Date?
    var note: String? = nil  // optional extra info shown in UI (e.g. "Proje: Reklam_v3")

    var name: String { url.lastPathComponent }
}

/// A cleaner module = one checkbox row in the CCleaner-style list.
/// Implementations must be cheap to construct and do all work in `scan()`.
protocol CleanerModule: Sendable {
    /// Stable unique id, e.g. "system.userCaches", "adobe.premiere.mediaCache".
    var id: String { get }
    /// Turkish display name, e.g. "Kullanıcı Önbellekleri".
    var name: String { get }
    /// One-line Turkish description.
    var detail: String { get }
    var group: CleanerGroup { get }
    /// SF Symbol name.
    var icon: String { get }
    var enabledByDefault: Bool { get }
    var risk: RiskLevel { get }
    /// Bundle IDs of apps that should be closed before cleaning (e.g. "com.google.Chrome").
    /// The UI warns if any of them is running.
    var relatedBundleIDs: [String] { get }
    /// Find deletable items. Must never return anything outside the module's known locations.
    /// Return an empty array if the app isn't installed / folder doesn't exist.
    func scan() async -> [CleanItem]
}

extension CleanerModule {
    var enabledByDefault: Bool { true }
    var risk: RiskLevel { .safe }
    var relatedBundleIDs: [String] { [] }
}

/// Result of scanning one module.
struct ModuleResult: Identifiable {
    let moduleID: String
    var items: [CleanItem]
    var id: String { moduleID }
    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
}

extension Int64 {
    /// "12,4 GB" style, Turkish locale.
    var formattedBytes: String {
        if self == 0 { return "0 KB" }
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        return f.string(fromByteCount: self)
    }
}

extension URL {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    /// ~/Library/<sub>
    static func library(_ sub: String = "") -> URL {
        sub.isEmpty ? home.appendingPathComponent("Library")
                    : home.appendingPathComponent("Library").appendingPathComponent(sub)
    }
}

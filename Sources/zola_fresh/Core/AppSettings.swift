import Foundation
import ServiceManagement

/// User preferences, persisted in UserDefaults.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let d = UserDefaults.standard

    /// false moves items to Trash by default.
    @Published var permanentDelete: Bool { didSet { d.set(permanentDelete, forKey: "permanentDelete") } }
    /// Project preview/render folders on drives are only offered if not modified for N days (0 = all).
    @Published var creativeMinAgeDays: Int { didSet { d.set(creativeMinAgeDays, forKey: "creativeMinAgeDays") } }
    /// Show a notification / badge when junk exceeds this many GB.
    @Published var reminderThresholdGB: Int { didSet { d.set(reminderThresholdGB, forKey: "reminderThresholdGB") } }
    /// Automatically run a background scan every N hours (0 = off) to update the menu bar summary.
    @Published var autoScanHours: Int { didSet { d.set(autoScanHours, forKey: "autoScanHours") } }
    /// Show the dock icon. When false the app lives only in the menu bar.
    @Published var showInDock: Bool { didSet { d.set(showInDock, forKey: "showInDock") } }
    /// Modules the user enabled/disabled (overrides enabledByDefault).
    @Published var moduleOverrides: [String: Bool] { didSet { d.set(moduleOverrides, forKey: "moduleOverrides") } }

    private init() {
        d.register(defaults: ["permanentDelete": false, "creativeMinAgeDays": 7, "reminderThresholdGB": 20,
                              "autoScanHours": 0, "showInDock": true])
        permanentDelete = d.bool(forKey: "permanentDelete")
        creativeMinAgeDays = d.integer(forKey: "creativeMinAgeDays")
        reminderThresholdGB = d.integer(forKey: "reminderThresholdGB")
        autoScanHours = d.integer(forKey: "autoScanHours")
        showInDock = d.bool(forKey: "showInDock")
        moduleOverrides = (d.dictionary(forKey: "moduleOverrides") as? [String: Bool]) ?? [:]
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do { newValue ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { NSLog("launchAtLogin error: \(error)") }
        }
    }
}

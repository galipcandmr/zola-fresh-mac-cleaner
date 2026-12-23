import AppKit
import Combine
import SwiftUI
import UserNotifications

extension Notification.Name {
  /// Posted by the "Temizlik > Analiz Et" command (⌘R). The active screen should start a scan.
  static let ktAnalyze = Notification.Name("com.zola.fresh.command.analyze")
  /// Posted by the "Temizlik > Temizle" command (⌘⌫). The active screen should ask to clean.
  static let ktClean = Notification.Name("com.zola.fresh.command.clean")
}

@main
struct zola_freshApp: App {
  init() {
    DryRun.runIfRequested()
  }
  @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
  @StateObject private var engine = CleanEngine.shared
  @StateObject private var settings = AppSettings.shared

  var body: some Scene {
    Window("Zola Fresh", id: "main") {
      MainView()
        .environmentObject(engine)
        .environmentObject(settings)
    }
    .defaultSize(width: 1180, height: 760)
    .windowStyle(.hiddenTitleBar)
    .commands {
      CommandMenu("Temizlik") {
        Button("Analiz Et") { NotificationCenter.default.post(name: .ktAnalyze, object: nil) }
          .keyboardShortcut("r", modifiers: .command)
        Button("Temizle") { NotificationCenter.default.post(name: .ktClean, object: nil) }
          .keyboardShortcut(.delete, modifiers: .command)
      }
    }

    MenuBarExtra {
      MenuBarView()
        .environmentObject(engine)
        .environmentObject(settings)
    } label: {
      MenuBarLabel()
        .environmentObject(engine)
    }
    .menuBarExtraStyle(.window)

    Settings {
      SettingsView()
    }
  }
}

/// Monochrome template symbol that follows the engine state.
struct MenuBarLabel: View {
  @EnvironmentObject var engine: CleanEngine
  var body: some View {
    Image(systemName: engine.isBusy ? "arrow.triangle.2.circlepath" : "internaldrive")
  }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private var cancellables = Set<AnyCancellable>()
  private var timer: Timer?

  func applicationDidFinishLaunching(_ notification: Notification) {
    let settings = AppSettings.shared
    applyPolicy(settings.showInDock)
    settings.$showInDock
      .removeDuplicates()
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.applyPolicy($0) }
      .store(in: &cancellables)
    settings.$autoScanHours
      .removeDuplicates()
      .receive(on: DispatchQueue.main)
      .sink { [weak self] in self?.scheduleAutoScan(hours: $0) }
      .store(in: &cancellables)

  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if Queue.shared.busy || CleanEngine.shared.isBusy {
      let alert = NSAlert()
      alert.messageText = "İşlem devam ediyor"
      alert.informativeText = "Çıkmadan önce işlemi durdur veya bitmesini bekle."
      alert.runModal()
      return .terminateCancel
    }
    return .terminateNow
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

  private func applyPolicy(_ showInDock: Bool) {
    NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
    if showInDock { NSApp.activate(ignoringOtherApps: true) }
  }

  private func scheduleAutoScan(hours: Int) {
    timer?.invalidate()
    timer = nil
    guard hours > 0 else { return }
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    let t = Timer.scheduledTimer(withTimeInterval: Double(hours) * 3600, repeats: true) {
      [weak self] _ in
      Task { @MainActor in self?.runAutoScan() }
    }
    t.tolerance = 60
    timer = t
  }

  private func runAutoScan() {
    let engine = CleanEngine.shared
    guard !engine.isBusy, !Queue.shared.busy else { return }
    engine.scan(smartDays: UserDefaults.standard.object(forKey: "minimumAge") as? Int ?? 7)
    Task { @MainActor in
      // wait for the scan to finish
      while engine.isBusy { try? await Task.sleep(nanoseconds: 1_000_000_000) }
      self.notifyIfNeeded()
    }
  }

  private func notifyIfNeeded() {
    let total = CleanEngine.shared.selectedTotal()
    let threshold = Int64(AppSettings.shared.reminderThresholdGB) * 1_000_000_000
    guard total > threshold, Bundle.main.bundleIdentifier != nil else { return }
    let content = UNMutableNotificationContent()
    content.title = "Zola Fresh"
    content.body = "Temizlenebilir \(total.formattedBytes) var"
    content.sound = .default
    let req = UNNotificationRequest(identifier: "kt.reminder", content: content, trigger: nil)
    UNUserNotificationCenter.current().add(req)
  }
}

import AppKit
import Foundation
import SwiftUI

/// Runs cleaner modules, holds scan results and the user's selection, performs cleaning.
@MainActor
final class CleanEngine: ObservableObject {
  static let shared = CleanEngine()

  enum Phase: Equatable {
    case idle
    case scanning(current: String, fraction: Double)
    case scanned
    case cleaning(current: String, fraction: Double)
    case cleaned(freed: Int64, failures: Int)
  }

  let modules: [CleanerModule]
  @Published private(set) var phase: Phase = .idle
  /// Results keyed by module id (only modules that were scanned).
  @Published private(set) var results: [String: ModuleResult] = [:]
  /// Item ids the user un-ticked in the results list (everything else found gets cleaned).
  @Published var deselectedItems: Set<UUID> = []
  @Published private(set) var lastScanDate: Date?
  /// Total bytes freed since install (shown in the menu bar / dashboard).
  @Published private(set) var lifetimeFreed: Int64 = Int64(
    UserDefaults.standard.double(forKey: "lifetimeFreed"))

  private var task: Task<Void, Never>?
  private let settings = AppSettings.shared

  init(modules: [CleanerModule] = ModuleRegistry.all) {
    self.modules = modules
  }

  // MARK: - Enable / disable

  func isEnabled(_ m: CleanerModule) -> Bool {
    settings.moduleOverrides[m.id] ?? m.enabledByDefault
  }

  func setEnabled(_ m: CleanerModule, _ on: Bool) {
    objectWillChange.send()
    settings.moduleOverrides[m.id] = on
    if !on { results[m.id] = nil }
  }

  func modules(in group: CleanerGroup) -> [CleanerModule] { modules.filter { $0.group == group } }

  func module(id: String) -> CleanerModule? { modules.first { $0.id == id } }

  // MARK: - Derived values

  var isBusy: Bool {
    switch phase {
    case .scanning, .cleaning: return true
    default: return false
    }
  }

  func result(for m: CleanerModule) -> ModuleResult? { results[m.id] }

  /// Bytes that will be removed for one module (respecting deselection).
  func selectedSize(for moduleID: String) -> Int64 {
    results[moduleID]?.items.filter { !deselectedItems.contains($0.id) }.reduce(0) { $0 + $1.size }
      ?? 0
  }

  /// Total selected bytes, optionally limited to some groups.
  func selectedTotal(groups: Set<CleanerGroup>? = nil) -> Int64 {
    results.values.reduce(0) { acc, r in
      guard let m = module(id: r.moduleID), groups?.contains(m.group) ?? true else { return acc }
      return acc + selectedSize(for: r.moduleID)
    }
  }

  var totalFound: Int64 { results.values.reduce(0) { $0 + $1.totalSize } }

  /// Running apps that should be closed before cleaning the scanned modules.
  func runningBlockingApps() -> [String] {
    var ids = Set<String>()
    for r in results.values where selectedSize(for: r.moduleID) > 0 {
      for b in module(id: r.moduleID)?.relatedBundleIDs ?? []
      where FileUtils.isAppRunning(bundleID: b) { ids.insert(b) }
    }
    return ids.compactMap { id in
      NSRunningApplication.runningApplications(withBundleIdentifier: id).first?.localizedName ?? id
    }.sorted()
  }

  func toggleItem(_ item: CleanItem) {
    if deselectedItems.contains(item.id) {
      deselectedItems.remove(item.id)
    } else {
      deselectedItems.insert(item.id)
    }
  }

  func setAllItems(of moduleID: String, selected: Bool) {
    for it in results[moduleID]?.items ?? [] {
      if selected { deselectedItems.remove(it.id) } else { deselectedItems.insert(it.id) }
    }
  }

  // MARK: - Scan

  /// Scan enabled modules (optionally only some groups). Replaces previous results for those modules.
  func scan(
    groups: Set<CleanerGroup>? = nil, onlyModuleIDs: Set<String>? = nil, smartDays: Int? = nil
  ) {
    guard !isBusy else { return }
    let targets = modules.filter { m in
      if let onlyModuleIDs { return onlyModuleIDs.contains(m.id) }
      return isEnabled(m) && (groups?.contains(m.group) ?? true)
    }
    guard !targets.isEmpty else { return }
    if smartDays != nil || groups == nil || groups?.count == CleanerGroup.allCases.count {
      results = [:]
      deselectedItems = []
    }
    for m in targets { results[m.id] = nil }
    phase = .scanning(current: targets[0].name, fraction: 0)

    task = Task { [weak self] in
      var done = 0
      await withTaskGroup(of: (String, [CleanItem]).self) { group in
        for m in targets {
          group.addTask(priority: .userInitiated) {
            let items = await m.scan().filter { !FileUtils.protected($0.url) }.sorted {
              $0.size > $1.size
            }
            return (m.id, items)
          }
        }
        for await (id, items) in group {
          guard let self, !Task.isCancelled else { continue }
          done += 1
          self.results[id] = ModuleResult(moduleID: id, items: items)
          let next = targets.first { self.results[$0.id] == nil }?.name ?? ""
          self.phase = .scanning(current: next, fraction: Double(done) / Double(targets.count))
        }
      }
      guard let self else { return }
      self.normalize(targets: Set(targets.map(\.id)), days: smartDays)
      self.lastScanDate = Date()
      self.phase = Task.isCancelled ? .idle : .scanned
    }
  }

  // Keep specific child entries over a broader folder. Never select a parent
  // that could silently include a child excluded from the review.
  private func normalize(targets: Set<String>, days: Int?) {
    let paths = Set(results.values.flatMap { $0.items.map { $0.url.standardizedFileURL.path } })
    var parents = Set<String>()
    var seen = Set<String>()
    for path in paths {
      var part = path[...]
      while let pos = part.lastIndex(of: "/") {
        part = part[..<pos]
        if paths.contains(String(part)) { parents.insert(String(part)) }
      }
    }
    var updated = results
    var excluded = deselectedItems
    for m in modules.sorted(by: { $0.risk == .caution && $1.risk == .safe }) {
      guard let list = results[m.id]?.items else { continue }
      let blocked = m.relatedBundleIDs.contains { FileUtils.isAppRunning(bundleID: $0) }
      let age = Date().addingTimeInterval(-86400 * Double(days ?? 0))
      updated[m.id]?.items = list.filter { item in
        let path = item.url.standardizedFileURL.path
        guard !parents.contains(path), seen.insert(path).inserted else { return false }
        if targets.contains(m.id)
          && (m.risk == .caution || blocked || !isEnabled(m)
            || (days != nil && (!m.enabledByDefault || (item.modified ?? .distantFuture) > age)))
        {
          excluded.insert(item.id)
        }
        return true
      }
    }
    results = updated
    deselectedItems = excluded
  }

  func cancel() {
    task?.cancel()
    task = nil
    phase = results.isEmpty ? .idle : .scanned
  }

  func reset() {
    guard !isBusy else { return }
    results = [:]
    deselectedItems = []
    phase = .idle
  }

  // MARK: - Clean

  /// Delete all selected items (optionally only in some groups).
  func clean(groups: Set<CleanerGroup>? = nil) {
    guard !isBusy else { return }
    var work: [(CleanItem, String, [String])] = []
    for r in results.values {
      guard let m = module(id: r.moduleID), groups?.contains(m.group) ?? true else { continue }
      for it in r.items where !deselectedItems.contains(it.id) {
        work.append((it, m.name, m.relatedBundleIDs))
      }
    }
    guard !work.isEmpty else { return }
    let permanently = settings.permanentDelete
    phase = .cleaning(current: work[0].1, fraction: 0)

    task = Task { [weak self] in
      var freed: Int64 = 0
      var failures = 0
      var removed = Set<UUID>()
      for (i, (item, moduleName, blockers)) in work.enumerated() {
        if Task.isCancelled { break }
        let ok: Bool = await Task.detached(priority: .userInitiated) {
          guard !blockers.contains(where: { FileUtils.isAppRunning(bundleID: $0) }),
            let date = item.modified,
            FileUtils.modificationDate(URL(fileURLWithPath: item.url.path)) == date,
            item.url.resolvingSymlinksInPath().path == item.url.standardizedFileURL.path
          else { return false }
          do {
            try FileUtils.remove(item.url, permanently: permanently)
            return true
          } catch { return false }
        }.value
        if ok {
          freed += item.size
          removed.insert(item.id)
        } else {
          failures += 1
        }
        if i % 5 == 0 || i == work.count - 1 {
          self?.phase = .cleaning(current: moduleName, fraction: Double(i + 1) / Double(work.count))
        }
      }
      guard let self else { return }
      for key in self.results.keys {
        self.results[key]?.items.removeAll { removed.contains($0.id) }
      }
      self.results = self.results.filter { !$0.value.items.isEmpty }
      self.addFreed(freed)
      self.phase = .cleaned(freed: freed, failures: failures)
    }
  }

  /// Delete arbitrary URLs (used by Tools: uninstaller, large files, drive scanner).
  /// Returns (freedBytes, failureCount).
  func delete(urls: [URL], sizes: [URL: Int64] = [:]) async -> (Int64, Int) {
    let permanently = settings.permanentDelete
    let (freed, fails) = await Task.detached(priority: .userInitiated) { () -> (Int64, Int) in
      var freed: Int64 = 0
      var fails = 0
      for u in urls {
        let s = sizes[u] ?? FileUtils.size(of: u)
        do {
          try FileUtils.remove(u, permanently: permanently)
          freed += s
        } catch { fails += 1 }
      }
      return (freed, fails)
    }.value
    addFreed(freed)
    return (freed, fails)
  }

  private func addFreed(_ bytes: Int64) {
    lifetimeFreed += bytes
    UserDefaults.standard.set(Double(lifetimeFreed), forKey: "lifetimeFreed")
  }
}

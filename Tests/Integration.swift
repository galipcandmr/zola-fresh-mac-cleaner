import Foundation

@main struct Integration {
  @MainActor static func main() async throws {
    let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    let old = Date().addingTimeInterval(-86400 * 35)
    let a = CleanItem(url: root.appendingPathComponent("cache/a"), size: 200, modified: old)
    let b = CleanItem(url: root.appendingPathComponent("cache/b"), size: 300, modified: Date())
    let parent = CleanItem(url: root.appendingPathComponent("cache"), size: 500, modified: old)
    let mod = SystemPathModule(
      id: "fixture1", name: "Old", detail: "", icon: "", scanner: { [a, b, parent] })
    let dup = SystemPathModule(id: "fixture2", name: "Copy", detail: "", icon: "", scanner: { [a] })
    let engine = CleanEngine(modules: [mod, dup])
    engine.scan(smartDays: 7)
    while engine.isBusy { try await Task.sleep(nanoseconds: 10_000_000) }
    precondition(engine.totalFound == 500 && engine.selectedTotal() == 200)
    print("PASS smart scan, age and overlap")
    let fm = FileManager.default
    let library = root.resolvingSymlinksInPath().appendingPathComponent("Library")
    func fixture(_ name: String) throws -> URL {
      let file = library.appendingPathComponent(name)
      try fm.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data([1, 2, 3]).write(to: file)
      return file
    }
    let base = "Application Support/Claude/Cache.noindex/Cache_Data/"
    _ = try fixture(base + "index")
    _ = try fixture(base + "0000000000000001_0")
    _ = try fixture("Application Support/Claude/Local Storage/db")
    _ = try fixture("Application Support/Codex/artifact-sessions/project.mov")
    _ = try fixture("Application Support/Antigravity/User/workspaceStorage/state.vscdb")
    _ = try fixture("Logs/Antigravity/main.log")
    let stale = try fixture("Logs/com.openai.codex/2026/01/02/old.log")
    try fm.setAttributes([.modificationDate: old], ofItemAtPath: stale.path)
    let link = library.appendingPathComponent("Application Support/Claude/GPUCache")
    try fm.createSymbolicLink(at: link, withDestinationURL: library.appendingPathComponent(base))
    let first = AIItem.scan(library, days: 14)
    precondition(first.count == 2 && first[0].tool == .claude && first[1].url.standardizedFileURL.path == stale.standardizedFileURL.path)
    precondition(first.allSatisfy { $0.unchanged() })
    _ = try fixture(base + "project.prproj")
    try Data([1]).write(to: stale)
    precondition(!first[0].unchanged() && !first[1].unchanged())
    precondition(AIItem.scan(library, days: 14).isEmpty)
    print(
      "PASS AI review, old logs, links, unexpected files, changed snapshots and project exclusions")
    let q = Queue.shared
    q.add(["a.mp4", "b.mp4", "c.mov"].map { root.appendingPathComponent($0) })
    while q.busy { try await Task.sleep(nanoseconds: 10_000_000) }
    precondition(q.pending.count == 3)
    q.start()
    while q.busy { try await Task.sleep(nanoseconds: 10_000_000) }
    precondition(q.candidates.count == 3)
    print("PASS queue", q.lanes, "workers", q.candidates.count, "verified")
  }
}

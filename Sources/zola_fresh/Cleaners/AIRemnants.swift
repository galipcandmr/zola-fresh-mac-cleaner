import AppKit

enum AITool: String, CaseIterable, Sendable {
  case claude = "Claude"
  case anti = "Antigravity"
  case codex = "Codex"
  var bundle: String {
    switch self {
    case .claude: return "com.anthropic.claudefordesktop"
    case .anti: return "com.google.antigravity"
    case .codex: return "com.openai.codex"
    }
  }
  var running: Bool {
    NSWorkspace.shared.runningApplications.contains { app in
      let id = app.bundleIdentifier ?? ""
      return id == bundle || id.hasPrefix(bundle + ".") || app.localizedName == rawValue
        || (self == .codex && app.localizedName == "ChatGPT")
    }
  }
  var logName: String { self == .codex ? bundle : rawValue }
  var display: String { self == .codex ? "Codex / ChatGPT" : rawValue }
  func locations(_ library: URL) -> [(URL, String)] {
    let support = library.appendingPathComponent("Application Support/" + rawValue)
    var paths = [(URL, String)]()
    for base in [support]
      + (self == .codex ? [library.appendingPathComponent("Caches/Codex/Default")] : [])
    {
      for path in [
        "Cache.noindex/Cache_Data", "Cache/Cache_Data", "Code Cache/js", "Code Cache/wasm",
      ] {
        paths.append(
          (
            base.appendingPathComponent(path),
            path.hasPrefix("Code") ? "Kod önbelleği" : "Web önbelleği"
          ))
      }
    }
    for path in ["GPUCache", "GraphiteDawnCache", "DawnGraphiteCache", "DawnWebGPUCache"] {
      paths.append((support.appendingPathComponent(path), "Grafik önbelleği"))
    }
    return paths
  }
}

struct AIItem: Identifiable, Sendable {
  let tool: AITool, url: URL, title: String, files: [String: Stamp], log: Bool
  var id: String { url.path }
  let bytes: Int64
  private init(tool: AITool, url: URL, title: String, files: [String: Stamp], log: Bool) {
    self.tool = tool
    self.url = url
    self.title = title
    self.files = files
    self.log = log
    bytes = files.values.reduce(0) { $0 + $1.bytes }
  }
  private static let pattern = try! NSRegularExpression(
    pattern: "^(?:index|[a-f0-9]{16}_[01s]|data_[0-3]|f_[a-f0-9]{6})$")
  static func direct(_ url: URL) -> Bool {
    url.standardizedFileURL.path == url.resolvingSymlinksInPath().path && !FileUtils.protected(url)
  }
  // Only complete, recognized Chromium cache stores can be selected.
  static func cache(_ root: URL, _ tool: AITool, _ label: String) -> AIItem? {
    guard direct(root),
      let nodes = try? FileManager.default.contentsOfDirectory(
        at: root, includingPropertiesForKeys: nil)
    else { return nil }
    var files = [String: Stamp]()
    for node in nodes {
      if Task.isCancelled { return nil }
      let name = node.lastPathComponent
      if name == "index-dir" {
        guard direct(node),
          let contents = try? FileManager.default.contentsOfDirectory(atPath: node.path),
          contents == ["the-real-index"],
          let stamp = try? Stamp(node.appendingPathComponent("the-real-index"))
        else { return nil }
        files["index-dir/the-real-index"] = stamp
      } else {
        let range = NSRange(name.startIndex..., in: name)
        guard pattern.firstMatch(in: name, range: range)?.range == range,
          let stamp = try? Stamp(node)
        else { return nil }
        files[name] = stamp
      }
    }
    guard files["index"] != nil, files.count > 1 else { return nil }
    return AIItem(tool: tool, url: root, title: label, files: files, log: false)
  }
  static func scan(_ library: URL = .library(), days: Int) -> [AIItem] {
    let cutoff = Date().addingTimeInterval(-Double(max(7, days)) * 86400)
    var all = [AIItem]()
    for tool in AITool.allCases {
      for (path, label) in tool.locations(library) {
        if let item = cache(path, tool, label) { all.append(item) }
      }
      let root = library.appendingPathComponent("Logs/" + tool.logName)
      guard root.resolvingSymlinksInPath().path == root.standardizedFileURL.path else { continue }
      var logs = FileUtils.children(of: root)
      if tool == .codex {
        var dates = [root]
        for length in [4, 2, 2] {
          dates = dates.flatMap { FileUtils.children(of: $0) }.filter { dir in
            let name = dir.lastPathComponent
            return name.count == length && name.allSatisfy { $0.isNumber }
              && dir.resolvingSymlinksInPath().path == dir.standardizedFileURL.path && FileUtils.isDirectory(dir)
          }
        }
        logs += dates.flatMap { FileUtils.children(of: $0) }
      }
      for file in logs {
        if Task.isCancelled { return [] }
        guard
          file.pathExtension == "log", direct(file), let stamp = try? Stamp(file),
          stamp.modified < cutoff, stamp.bytes > 0
        else { continue }
        all.append(
          AIItem(
            tool: tool, url: file, title: "Eski günlük", files: [file.lastPathComponent: stamp],
            log: true))
      }
    }
    return all.sorted { $0.bytes > $1.bytes }
  }
  func unchanged() -> Bool {
    guard Self.direct(url) else { return false }
    if log { return (try? Stamp(url)) == files[url.lastPathComponent] }
    return Self.cache(url, tool, title)?.files == files
  }
  func moveToTrash() throws {
    guard !tool.running, unchanged(), !tool.running else {
      throw Issue("Uygulama açık veya dosyalar değişti")
    }
    try FileUtils.remove(url, permanently: false)
  }
}

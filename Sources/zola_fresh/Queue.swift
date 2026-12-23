import SwiftUI

struct Job: Identifiable {
  let clip: Clip
  var id: URL { clip.url }
  var selected = true
  var result: Exported?
  var message = ""
  var trashed = false
}
@MainActor final class Queue: ObservableObject {
  static let shared = Queue()
  @Published var jobs = [Job]()
  @Published var busy = false
  @Published var fast = true
  @Published var full = false
  @Published var status = ""
  @Published var notes = [String]()
  @Published var folder: URL?
  @Published var active = [URL: Double]()
  @Published var single = false
  @Published var pressure = false
  @Published var thermal = ProcessInfo.processInfo.thermalState
  private var workers = [URL: Runner]()
  let monitor = DispatchSource.makeMemoryPressureSource(
    eventMask: [.normal, .warning, .critical], queue: .main)
  var began = Date(), totalSeconds = 0.0, completedSeconds = 0.0
  var runner = Runner()
  var pending: [Job] { jobs.filter { $0.selected && $0.result == nil } }
  var candidates: [Job] { jobs.filter { !$0.trashed && ($0.result?.gain ?? 0) > 0 } }
  func choose(_ output: Bool = false) {
    let p = NSOpenPanel()
    p.canChooseDirectories = true
    p.canChooseFiles = !output
    p.allowsMultipleSelection = !output
    if p.runModal() == .OK { if output { folder = p.url } else { add(p.urls) } }
  }
  func add(_ urls: [URL]) {
    guard !busy else { return }
    busy = true
    status = "Videolar taranıyor…"
    runner = Runner()
    let r = runner
    let known = Set(jobs.map { $0.id })
    Task.detached(priority: .utility) {
      var seen = known
      var log = [String]()
      var batch = [Job]()
      var count = 0
      func inspect(_ u: URL) {
        guard
          ["mp4", "mov", "m4v", "mkv", "mxf", "avi", "webm", "mts", "m2ts"].contains(
            u.pathExtension.lowercased()), seen.insert(u).inserted
        else { return }
        count += 1
        do {
          let v = try Clip(u, r)
          if max(v.w, v.h) <= 1920 && min(v.w, v.h) <= 1080 {
            log.append(u.lastPathComponent + " • Zaten 1080p veya altında")
          } else if v.special {
            log.append(
              u.lastPathComponent + " • HDR, özel piksel biçimi veya ek görüntü/altyazı kanalı")
          } else {
            batch.append(Job(clip: v, selected: v.estimate < v.stamp.bytes))
          }
        } catch { log.append(u.lastPathComponent + " • " + error.localizedDescription) }
      }
      for root in urls {
        if r.stopped { break }
        if root.hasDirectoryPath
          || (try? root.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        {
          if let en = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { u, _ in
              log.append(u.lastPathComponent + " • Erişim yok")
              return true
            })
          {
            while !r.stopped, let u = en.nextObject() as? URL {
              autoreleasepool { inspect(u) }
              if batch.count >= 12 {
                let items = batch
                batch = []
                await self.append(items)
              }
            }
          }
        } else {
          inspect(root)
        }
      }
      if count == 0 {
        log.append("Yeni video bulunamadı. Klasör erişimini ve dosya biçimini kontrol et.")
      }
      await self.finishScan(batch, log)
    }
  }
  func append(_ items: [Job]) { jobs += items }
  func finishScan(_ items: [Job], _ log: [String]) {
    append(items)
    notes += log
    busy = false
    status = runner.stopped ? "Tarama durduruldu" : ""
  }
  let ram = Int(ProcessInfo.processInfo.physicalMemory >> 30)
  let cores = ProcessInfo.processInfo.activeProcessorCount
  init() {
    monitor.setEventHandler { [weak self] in
      guard let self else { return }
      self.pressure = !self.monitor.data.contains(.normal)
    }
    monitor.resume()
    NotificationCenter.default.addObserver(
      forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      Task { @MainActor in self?.thermal = ProcessInfo.processInfo.thermalState }
    }
  }
  var limited: Bool {
    pressure || thermal.rawValue >= ProcessInfo.ThermalState.serious.rawValue
      || ProcessInfo.processInfo.isLowPowerModeEnabled
  }
  var lanes: Int {
    if single || limited || ram < 16 || cores < 10 { return 1 }
    if ram >= 48 && cores >= 20 { return 3 }
    return 2
  }
  func threads(_ parallel: Int) -> Int {
    if limited { return 2 }
    if ram <= 8 { return min(4, cores) }
    return max(2, min(parallel == 1 ? 8 : 5, cores * 2 / 3 / parallel))
  }
  func cancel() {
    runner.cancel()
    for r in workers.values { r.cancel() }
    status = "Durduruluyor…"
  }
  func start() {
    guard !busy, !pending.isEmpty else { return }
    busy = true
    runner = Runner()
    let list = pending
    let r = runner
    let f = fast
    let check = full
    let dir = folder
    began = Date()
    totalSeconds = list.reduce(0) { $0 + $1.clip.seconds }
    completedSeconds = 0
    Task {
      let token = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiated, .idleSystemSleepDisabled], reason: "Video dönüşümü")
      defer {
        ProcessInfo.processInfo.endActivity(token)
        active = [:]
        busy = false
        status = r.stopped ? "Durduruldu" : "İşlem tamamlandı"
      }
      var next = 0
      var done = 0
      await withTaskGroup(of: URL.self) { group in
        while true {
          while !r.stopped && next < list.count && workers.count < lanes {
            let j = list[next]
            let worker = Runner()
            let n = threads(min(lanes, list.count))
            next += 1
            workers[j.id] = worker
            active[j.id] = 0
            group.addTask {
              await self.convert(j, dir, f, check, n, worker)
              return j.id
            }
          }
          status = "Dönüşüm   \(done) / \(list.count)   ·   \(workers.count) etkin"
          guard let id = await group.next() else { break }
          completedSeconds += jobs.first(where: { $0.id == id })?.clip.seconds ?? 0
          workers[id] = nil
          active[id] = nil
          done += 1
        }
      }
    }
  }
  private func convert(_ j: Job, _ dir: URL?, _ f: Bool, _ check: Bool, _ n: Int, _ r: Runner) async
  {
    guard let idx = jobs.firstIndex(where: { $0.id == j.id }) else { return }
    jobs[idx].message = ""
    do {
      let a = try await Task.detached(priority: .userInitiated) {
        try j.clip.export(dir, fast: f, full: check, threads: n, runner: r) { v in
          Task { @MainActor in
            if self.workers[j.id] === r { self.active[j.id] = v }
          }
        }
      }.value
      jobs[idx].result = a
    } catch { jobs[idx].message = error.localizedDescription }
  }
  func trash(_ ids: Set<URL>) {
    guard !busy else { return }
    for i in jobs.indices where ids.contains(jobs[i].id) && !jobs[i].trashed {
      guard let result = jobs[i].result else { continue }
      do {
        try result.trashSource()
        jobs[i].trashed = true
      } catch { notes.append(jobs[i].id.lastPathComponent + " • " + error.localizedDescription) }
    }
  }
}

extension Queue {
  func exportReport() {
    let panel = NSSavePanel()
    panel.nameFieldStringValue = "Zola Fresh.json"
    guard panel.runModal() == .OK, let url = panel.url else { return }
    let rows: [[String: Any]] = jobs.map { job in
      let v = job.clip
      var row: [String: Any] = [
        "source": v.url.path, "sourceBytes": v.stamp.bytes, "width": v.w, "height": v.h,
        "fps": v.fps, "seconds": v.seconds, "codec": v.codec, "estimatedBytes": v.estimate,
        "sourceTrashed": job.trashed, "message": job.message,
      ]
      if let a = job.result {
        row["verifiedOutput"] = a.output.url.path
        row["outputBytes"] = a.output.stamp.bytes
        row["differenceBytes"] = a.gain
      }
      return row
    }
    do {
      let data = try JSONSerialization.data(
        withJSONObject: ["videos": rows, "notes": notes],
        options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
      try data.write(to: url, options: .atomic)
    } catch { notes.append(error.localizedDescription) }
  }
}

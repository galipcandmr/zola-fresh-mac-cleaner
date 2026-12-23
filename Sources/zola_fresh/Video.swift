import Foundation

struct Issue: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}
struct Stamp: Equatable, Sendable {
  let bytes: Int64, modified: Date, inode: UInt64
  init(_ u: URL) throws {
    let a = try FileManager.default.attributesOfItem(atPath: u.path)
    guard a[.type] as? FileAttributeType == .typeRegular, let s = a[.size] as? NSNumber,
      let m = a[.modificationDate] as? Date, let n = a[.systemFileNumber] as? NSNumber
    else { throw Issue("Dosya okunamadı") }
    bytes = s.int64Value
    modified = m
    inode = n.uint64Value
  }
}
final class Runner: @unchecked Sendable {
  private let lock = NSLock()
  private var process: Process?
  private var stop = false
  var stopped: Bool { lock.withLock { stop } }
  func cancel() {
    lock.withLock {
      stop = true
      if process?.isRunning == true { process?.terminate() }
    }
  }
  func run(_ tool: String, _ args: [String], progress: ((Double) -> Void)? = nil) throws -> Data {
    let p = Process()
    let pipe = Pipe()
    p.executableURL = Bundle.main.resourceURL!.appendingPathComponent(tool)
    p.arguments = args
    p.standardInput = FileHandle.nullDevice
    p.standardOutput = pipe
    p.standardError = tool == "ffprobe" ? FileHandle.nullDevice : pipe
    try lock.withLock {
      if stop { throw Issue("Durduruldu") }
      try p.run()
      process = p
    }
    var data = Data()
    var buffer = ""
    while true {
      let part = pipe.fileHandleForReading.availableData
      if part.isEmpty { break }
      data.append(part)
      if data.count > 4_000_000 { data = Data(data.suffix(20000)) }
      if let progress {
        buffer += String(decoding: part, as: UTF8.self)
        while let end = buffer.firstIndex(of: "\n") {
          let line = buffer[..<end]
          if line.hasPrefix("out_time_us="), let t = Double(line.dropFirst(12)) {
            progress(t / 1e6)
          }
          buffer.removeSubrange(...end)
        }
        if buffer.count > 8192 { buffer = "" }
      }
    }
    p.waitUntilExit()
    lock.withLock { process = nil }
    if stopped { throw Issue("Durduruldu") }
    guard p.terminationStatus == 0 else {
      let msg = String(decoding: data, as: UTF8.self).split(separator: "\n").first(where: {
        $0.hasPrefix("[")
      })
      throw Issue(
        msg.map { String($0.prefix(220)) } ?? "Medya okunamadı veya kodlayıcı desteklemiyor.")
    }
    return data
  }
}
struct Clip {
  let url: URL, stamp: Stamp, w: Int, h: Int, seconds: Double, fps: Double, ten: Bool,
    codec: String, audio: [String], frames: Int, rotated: Bool, colors: [String: String],
    special: Bool
  var rate: Int { (ten ? 40 : 30) + (fps >= 49 ? 5 : 0) }
  var target: (Int, Int) {
    let scale = min(1920 / Double(max(w, h)), 1080 / Double(min(w, h)))
    func even(_ x: Int) -> Int { max(2, Int((Double(x) * scale / 2).rounded()) * 2) }
    return (even(w), even(h))
  }
  var estimate: Int64 { Int64(seconds * Double(rate) * 125000) + audioBytes }
  let audioBytes: Int64
  init(_ url: URL, _ runner: Runner) throws {
    self.url = url
    stamp = try Stamp(url)
    let data = try runner.run(
      "ffprobe", ["-v", "error", "-show_streams", "-show_format", "-of", "json", url.path])
    typealias Dict = [String: Any]
    guard let json = try JSONSerialization.jsonObject(with: data) as? Dict,
      let streams = json["streams"] as? [Dict],
      let v = streams.first(where: { $0["codec_type"] as? String == "video" }),
      let width = v["width"] as? Int, let height = v["height"] as? Int, width > 0, height > 0,
      let d = Double((json["format"] as? Dict)?["duration"] as? String ?? ""), d.isFinite, d > 0,
      d < 1e8
    else { throw Issue("Video bilgileri okunamadı") }
    let side = v["side_data_list"] as? [Dict] ?? []
    let rotation = side.compactMap { $0["rotation"] as? Int }.first ?? 0
    rotated = rotation != 0
    w = rotation % 180 == 0 ? width : height
    h = rotation % 180 == 0 ? height : width
    let frac = (v["avg_frame_rate"] as? String ?? "").split(separator: "/").compactMap {
      Double($0)
    }
    fps = frac.count == 2 && frac[1] > 0 ? frac[0] / frac[1] : 0
    seconds = d
    frames = Int(v["nb_frames"] as? String ?? "") ?? 0
    codec = v["codec_name"] as? String ?? ""
    let pix = v["pix_fmt"] as? String ?? ""
    ten = pix.contains("10")
    let tracks = streams.filter { $0["codec_type"] as? String == "audio" }
    audio = tracks.map { track in
      ["codec_name", "sample_rate", "channels"].map({ key in String(describing: track[key] ?? "") })
        .joined(separator: "/")
    }
    audioBytes = tracks.reduce(Int64(0)) {
      $0 + Int64(min(1e9, Double($1["bit_rate"] as? String ?? "") ?? 320000) * d / 8)
    }
    var c = [String: String]()
    for k in ["color_primaries", "color_transfer", "color_space", "color_range"] {
      if let value = v[k] as? String { c[k] = value }
    }
    colors = c
    let sar = v["sample_aspect_ratio"] as? String ?? "1:1"
    guard ["1:1", "0:1"].contains(sar), rotation % 90 == 0, fps > 0 else {
      throw Issue("Özel kare oranı veya dönüş açısı")
    }
    special =
      !["yuv420p", "yuv420p10le", "yuvj420p"].contains(pix)
      || streams.filter { $0["codec_type"] as? String == "video" }.count > 1
      || streams.contains {
        ["attachment", "subtitle"].contains($0["codec_type"] as? String ?? "")
      } || side.contains { String(describing: $0).contains("DOVI") }
      || ["smpte2084", "arib-std-b67"].contains(c["color_transfer"] ?? "")
  }
}

struct Exported {
  let input: Clip, output: Clip
  var gain: Int64 { input.stamp.bytes - output.stamp.bytes }
  func trashSource() throws {
    guard !FileUtils.protected(input.url) else { throw Issue("Korumalı konum") }
    guard gain > 0, try Stamp(output.url) == output.stamp, try Stamp(input.url) == input.stamp
    else { throw Issue("Dosya değişti veya tasarruf yok. Orijinal korundu.") }
    try FileManager.default.trashItem(at: input.url, resultingItemURL: nil)
  }
}
extension Clip {
  func export(
    _ folder: URL?, fast: Bool, full: Bool, threads: Int = 4, runner: Runner,
    progress: @escaping (Double) -> Void
  ) throws -> Exported {
    guard max(w, h) > 1920 || min(w, h) > 1080, !special else {
      throw Issue("Bu kaynak güvenli dönüşüm kapsamı dışında.")
    }
    let dir = folder ?? url.deletingLastPathComponent()
    let fm = FileManager.default
    let temp = dir.appendingPathComponent(".zola-\(UUID()).mov")
    defer { try? fm.removeItem(at: temp) }
    guard try Stamp(url) == stamp else { throw Issue("Kaynak değişti. Yeniden ekle.") }
    if let free = try dir.resourceValues(forKeys: [.volumeAvailableCapacityKey])
      .volumeAvailableCapacity, Int64(free) < estimate + 200_000_000
    {
      throw Issue("Hedef diskte yeterli alan yok.")
    }
    let (x, y) = target
    let filter = "scale=\(x):\(y):flags=lanczos,setsar=1,format=" + (ten ? "p010le" : "nv12")
    var args = [
      "-v", "error", "-nostdin", "-xerror", "-n", "-progress", "pipe:1", "-threads",
      String(threads), "-filter_threads", String(threads), "-i", url.path, "-map", "0:v:0", "-map",
      "0:a?", "-map_metadata", "0", "-map_chapters", "0", "-vf", filter, "-c:v",
      "hevc_videotoolbox", "-allow_sw", "1", "-profile:v", ten ? "main10" : "main", "-b:v",
      "\(rate)M", "-maxrate", ten ? "65M" : "50M", "-bufsize", ten ? "130M" : "100M", "-tag:v",
      "hvc1", "-fps_mode", "passthrough", "-c:a", "copy", "-movflags", "use_metadata_tags",
    ]
    if fast { args += ["-prio_speed", "1"] }
    for (k, value) in colors {
      args += [
        "-" + (["color_space": "colorspace", "color_transfer": "color_trc"][k] ?? k), value,
      ]
    }
    _ = try runner.run("ffmpeg", args + [temp.path]) {
      progress(min(0.94, max(0, $0 / self.seconds * 0.94)))
    }
    progress(0.95)
    let out = try Clip(temp, runner)
    guard out.codec == "hevc", out.w == x, out.h == y, !out.rotated, out.ten == ten,
      out.audio == audio, abs(seconds - out.seconds) <= max(0.3, seconds * 0.002),
      abs(out.fps - fps) < max(0.03, fps * 0.01), frames == 0 || out.frames == frames,
      colors.allSatisfy({ out.colors[$0.key] == $0.value })
    else { throw Issue("Kare, süre, ses veya renk kontrolü başarısız. Orijinal korundu.") }
    for t in full || seconds < 8 ? [0.0] : [0, seconds / 2, max(0, seconds - 1)] {
      var check = ["-v", "error", "-xerror", "-threads", "3", "-ss", String(t), "-i", temp.path]
      if !full && seconds >= 8 { check += ["-t", "0.6"] }
      _ = try runner.run("ffmpeg", check + ["-map", "0:v", "-map", "0:a?", "-f", "null", "-"])
    }
    guard !runner.stopped, try Stamp(url) == stamp else {
      throw Issue("İşlem kesildi veya kaynak değişti.")
    }
    let base = url.deletingPathExtension().lastPathComponent + " · 1080p"
    var dest = dir.appendingPathComponent(base + ".mov")
    var i = 2
    while fm.fileExists(atPath: dest.path) {
      dest = dir.appendingPathComponent(base + " \(i).mov")
      i += 1
    }
    try fm.moveItem(at: temp, to: dest)
    return Exported(input: self, output: try Clip(dest, runner))
  }
}

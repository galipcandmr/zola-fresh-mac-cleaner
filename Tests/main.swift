import Foundation

for file in ["a.mp4", "b.mp4", "c.mov", "a.mp4"] {
  let r = Runner()
  let v = try Clip(URL(fileURLWithPath: file), r)
  let a = try v.export(nil, fast: file != "c.mov", full: true, runner: r) { _ in }
  let after = try Stamp(v.url)
  precondition(after == v.stamp && a.gain > 0 && a.output.frames == v.frames)
  precondition(a.output.w == (file == "a.mp4" ? 1920 : 1080))
  print("PASS", file, a.output.url.lastPathComponent, a.output.frames)
}

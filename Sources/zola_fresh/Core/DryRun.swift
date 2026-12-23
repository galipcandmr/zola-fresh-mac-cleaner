import Foundation

/// `zola_fresh --dry-scan` : scans every module and prints sizes without deleting anything (for testing).
enum DryRun {
    static func runIfRequested() {
        guard CommandLine.arguments.contains("--dry-scan") else { return }
        setvbuf(stdout, nil, _IONBF, 0)
        let skip = Set((ProcessInfo.processInfo.environment["KT_SKIP"] ?? "").split(separator: ",").map(String.init))
        var finished = false
        Task.detached {
            var total: Int64 = 0
            for m in ModuleRegistry.all where !skip.contains(m.id) {
                let t0 = Date()
                FileHandle.standardError.write(("> "+m.id+"\n").data(using: .utf8)!)
                let items = await m.scan()
                let s = items.reduce(0) { $0 + $1.size }
                total += s
                print(String(format: "%-34@ %-10@ %4d öğe  %5.2fs", m.id as NSString, s.formattedBytes as NSString, items.count, Date().timeIntervalSince(t0)))
            }
            print("TOPLAM: \(total.formattedBytes)")
            finished = true
        }
        while !finished { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        exit(0)
    }
}

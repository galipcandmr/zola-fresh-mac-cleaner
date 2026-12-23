import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var engine: CleanEngine
    @EnvironmentObject var settings: AppSettings
    @ObservedObject private var nav = NavigationModel.shared
    @State private var boot: VolumeInfo? = VolumeInfo.boot
    @State private var volumes: [VolumeInfo] = VolumeInfo.mounted().filter { !$0.isBoot }
    @State private var pending: Set<CleanerGroup> = []
    @State private var blockingApps: [String] = []
    @State private var showConfirm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                KTPageHeader("Genel Bakış", subtitle: "\(boot?.name ?? "Mac") • \(osName)")
                storagePanel
                recommendationsSection
                disksSection
            }
            .padding(KTTheme.pagePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { analyze() } label: { Label("Analiz Et", systemImage: "magnifyingglass").labelStyle(.titleAndIcon) }
                    .disabled(engine.isBusy)
                    .help("Analiz Et (⌘R)")
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .ktAnalyze)) { _ in analyze() }
        .onReceive(NotificationCenter.default.publisher(for: .ktClean)) { _ in requestClean(Set(CleanerGroup.allCases)) }
        .onReceive(Timer.publish(every: 20, on: .main, in: .common).autoconnect()) { _ in refreshVolumes() }
        .onAppear { refreshVolumes() }
        .onChange(of: engine.phase) { _, p in
            if case .cleaned = p { refreshVolumes() }
        }
        .confirmationDialog(confirmTitle, isPresented: $showConfirm, titleVisibility: .visible) {
            Button("Temizle", role: .destructive) { engine.clean(groups: pending) }
            Button("İptal", role: .cancel) {}
        } message: {
            Text(confirmMessage)
        }
    }

    // MARK: Helpers

    private var osName: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion > 0 ? ".\(v.patchVersion)" : "")
    }

    private func analyze() { if !engine.isBusy { engine.scan() } }

    private func refreshVolumes() {
        boot = VolumeInfo.boot
        volumes = VolumeInfo.mounted().filter { !$0.isBoot }
    }

    private func item(for g: CleanerGroup) -> SidebarItem {
        SidebarItem.allCases.first { $0.groups == [g] } ?? .smart
    }

    private func label(for g: CleanerGroup) -> String {
        switch g {
        case .creative: return "Kurgu Önbellekleri"
        default: return g.title
        }
    }

    private func itemCount(_ groups: Set<CleanerGroup>) -> Int {
        engine.results.values.reduce(0) { acc, r in
            guard let m = engine.module(id: r.moduleID), groups.contains(m.group) else { return acc }
            return acc + r.items.filter { !engine.deselectedItems.contains($0.id) }.count
        }
    }

    private func requestClean(_ groups: Set<CleanerGroup>) {
        guard !engine.isBusy, engine.selectedTotal(groups: groups) > 0 else { return }
        pending = groups
        blockingApps = engine.runningBlockingApps()
        showConfirm = true
    }

    private var confirmTitle: String {
        pending.count == 1 && pending.first != nil ? "\(label(for: pending.first!)) temizlensin mi?" : "Seçili öğeler temizlensin mi?"
    }

    private var confirmMessage: String {
        var s = "\(itemCount(pending)) öğe · \(engine.selectedTotal(groups: pending).formattedBytes). "
        s += settings.permanentDelete ? "Kalıcı olarak silinir; geri alınamaz." : "Çöp Kutusu'na taşınır."
        if !blockingApps.isEmpty { s += " Açık uygulamalar: \(blockingApps.joined(separator: ", ")). Kapatmadan temizlemek bazı dosyaların atlanmasına neden olabilir." }
        return s
    }

    // MARK: Storage

    private var segments: [KTStorageSegment] {
        guard let boot else { return [] }
        let junk: [KTStorageSegment] = CleanerGroup.allCases.compactMap { g in
            let b = engine.selectedTotal(groups: [g])
            return b > 0 ? KTStorageSegment(id: g.rawValue, label: label(for: g), bytes: b, color: KTTheme.color(for: g)) : nil
        }
        let junkSum = junk.reduce(Int64(0)) { $0 + $1.bytes }
        let other = max(0, boot.used - junkSum)
        let neutral = Color.secondary.opacity(0.5)
        if junk.isEmpty {
            return [KTStorageSegment(id: "used", label: "Kullanılan", bytes: boot.used, color: neutral)]
        }
        return junk + [KTStorageSegment(id: "other", label: "Diğer Kullanılan", bytes: other, color: neutral)]
    }

    private var storagePanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let boot {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(boot.available.formattedBytes)
                        .font(.ktDisplay(52, weight: .light))
                        .contentTransition(.numericText())
                    Text("boş · \(boot.total.formattedBytes)'ın")
                        .font(.title3).foregroundStyle(.secondary)
                    Spacer()
                }
                KTStorageBar(segments: segments, total: boot.total)
            } else {
                Text("Disk bilgisi alınamadı").foregroundStyle(.secondary)
            }

            HStack(alignment: .top, spacing: 40) {
                KTMetric(label: "Geri kazanılabilir", value: engine.selectedTotal().formattedBytes)
                KTMetric(label: "Son analiz", value: engine.lastScanDate.map { ktRelativeDate($0) } ?? "—")
                KTMetric(label: "Toplam işlenen", value: engine.lifetimeFreed.formattedBytes)
                Spacer(minLength: 0)
                if !engine.isBusy {
                    Button { analyze() } label: { Label("Analiz Et", systemImage: "magnifyingglass") }
                        .buttonStyle(KTPrimaryButtonStyle(large: true))
                        .padding(.top, 14)
                }
            }

            status
        }
        .ktPanel(padding: 24)
        .animation(KTTheme.motion, value: engine.phase)
    }

    @ViewBuilder
    private var status: some View {
        switch engine.phase {
        case .scanning(let cur, let f), .cleaning(let cur, let f):
            let scanning: Bool = { if case .scanning = engine.phase { return true } else { return false } }()
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(scanning ? "Analiz ediliyor…" : "Temizleniyor…").font(.callout.weight(.medium))
                    Spacer()
                    Text("%\(Int(f * 100))").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                }
                ProgressView(value: f)
                HStack {
                    Text(cur).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Button("İptal") { engine.cancel() }.controlSize(.small)
                }
            }
        case .cleaned(let freed, let failures):
            Divider()
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(KTTheme.success)
                Text("\(freed.formattedBytes) işlendi").font(.callout.weight(.medium))
                if failures > 0 {
                    Text("· \(failures) öğe silinemedi").font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }
        default:
            EmptyView()
        }
    }

    // MARK: Recommendations

    private var findings: [(group: CleanerGroup, bytes: Int64)] {
        CleanerGroup.allCases
            .map { (group: $0, bytes: engine.selectedTotal(groups: [$0])) }
            .filter { $0.bytes > 0 }
            .sorted { $0.bytes > $1.bytes }
    }

    private func explanation(for g: CleanerGroup) -> String {
        let top = engine.modules(in: g)
            .map { (m: $0, s: engine.selectedSize(for: $0.id)) }
            .max { $0.s < $1.s }
        let base: String
        switch g {
        case .creative: base = "Premiere, After Effects ve Photoshop önbellekleri"
        case .browsers: base = "Tarayıcı önbellekleri ve geçici veriler"
        case .system: base = "Sistem önbellekleri, günlükler ve geçici dosyalar"
        case .apps: base = "Uygulama önbellekleri"
        case .developer: base = "Xcode, paket yöneticisi ve derleme artıkları"
        }
        if let top, top.s >= 500_000_000 { return "\(top.m.name) · \(top.s.formattedBytes) dahil" }
        return base
    }

    private var recommendationsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            KTSectionHeader("Öneriler") {
                if engine.selectedTotal() > 0 {
                    Button("Tümünü Temizle…") { requestClean(Set(CleanerGroup.allCases)) }
                        .controlSize(.small).disabled(engine.isBusy)
                }
            }
            VStack(spacing: 0) {
                if findings.isEmpty {
                    HStack {
                        Text(engine.lastScanDate == nil
                             ? "Geri kazanılabilir alanı bulmak için Analiz Et'i kullan."
                             : "Temizlenecek bir şey bulunamadı.")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(16)
                } else {
                    ForEach(Array(findings.enumerated()), id: \.element.group) { i, f in
                        if i > 0 { Divider().padding(.leading, 58) }
                        recommendationRow(f.group, f.bytes)
                    }
                }
            }
            .ktPanel(padding: 0)
        }
    }

    private func recommendationRow(_ g: CleanerGroup, _ bytes: Int64) -> some View {
        HStack(spacing: 12) {
            KTSymbolTile(systemName: g.icon, color: KTTheme.color(for: g), size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(label(for: g)).font(.body.weight(.medium))
                Text(explanation(for: g)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            Text(bytes.formattedBytes).font(.ktMono).foregroundStyle(.secondary)
                .frame(minWidth: 70, alignment: .trailing)
            Button("İncele") { nav.selection = item(for: g) }.controlSize(.small)
            Button("Temizle…") { requestClean([g]) }.controlSize(.small).disabled(engine.isBusy)
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
    }

    // MARK: Disks

    private var disksSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            KTSectionHeader("Diskler")
            VStack(spacing: 0) {
                if volumes.isEmpty {
                    HStack {
                        Text("Takılı harici disk yok.").font(.callout).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(16)
                } else {
                    ForEach(Array(volumes.enumerated()), id: \.element.id) { i, v in
                        if i > 0 { Divider().padding(.leading, 58) }
                        HStack(spacing: 12) {
                            KTSymbolTile(systemName: "externaldrive.fill", color: Color.secondary, size: 30)
                            VStack(alignment: .leading, spacing: 5) {
                                Text(v.name).font(.body.weight(.medium)).lineLimit(1)
                                KTUsageBar(fraction: v.usedFraction, height: 5)
                            }
                            Text("\(v.available.formattedBytes) boş")
                                .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                                .frame(minWidth: 90, alignment: .trailing)
                            Button("Kurgu Taraması") { nav.selection = .drives }.controlSize(.small)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 11)
                    }
                }
            }
            .ktPanel(padding: 0)
        }
    }
}
